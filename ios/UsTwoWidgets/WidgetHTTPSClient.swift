import CryptoKit
import Foundation
import ImageIO
import Security
import UIKit

private enum ExtensionKeychain {
    private static let service = "com.ustwo.widget.extension.keychain"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    static func read(_ key: String) -> Data? {
        var request = query(key)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func write(_ data: Data, key: String) -> Bool {
        let lookup = query(key)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(lookup as CFDictionary, update as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var item = lookup.merging(update) { _, new in new }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func clearUnscopedLegacyKeys() {
        for key in ["custom_server_url", "grant_token", "short_code", "pairing_id", "client_secret", "last_etag", "last_error"] {
            SecItemDelete(query(key) as CFDictionary)
        }
    }
}

// The only non-value payload is an immutable, decoded UIImage shared with the timeline.
enum WidgetFetchOutcome: @unchecked Sendable {
    case needsServer
    case unpaired(expired: Bool)
    case pending(code: String, until: Date)
    case empty
    case content(WidgetLatestResponse, UIImage?)
    case unavailable
    case waiting(until: Date)
}

private struct PendingPair: Codable {
    let pairing_id: UUID
    let short_code: String
    let client_secret: String
    let expires_at: Date
}

private struct WidgetGrant: Codable {
    let grant_id: UUID
    let companion_type: String
    let access_token: String
    let expires_at: Date
}

private struct WidgetCredential: Codable {
    var pending: PendingPair?
    var grant: WidgetGrant?
    var backoff: Date?
    var lastPairingStart: Date?
    var failures = 0
    var expired = false
}

private final class WidgetNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor WidgetHTTPSClient {
    static let shared = WidgetHTTPSClient()
    private var inflight: [URL: Task<WidgetFetchOutcome, Never>] = [:]
    private var starting: Set<URL> = []
    private var lastManualReload: [URL: Date] = [:]
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 7
        configuration.timeoutIntervalForResource = 9
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: WidgetNoRedirect(), delegateQueue: nil)
        ExtensionKeychain.clearUnscopedLegacyKeys()
    }

    private func key(_ endpoint: URL) -> String {
        let digest = SHA256.hash(data: Data(endpoint.absoluteString.utf8))
        return "widgetkit.v2.\(digest.map { String(format: "%02x", $0) }.joined())"
    }

    private func credential(_ endpoint: URL) -> WidgetCredential {
        guard let data = ExtensionKeychain.read(key(endpoint)),
              let value = try? JSONDecoder().decode(WidgetCredential.self, from: data) else { return WidgetCredential() }
        return value
    }

    @discardableResult
    private func save(_ value: WidgetCredential, endpoint: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        return ExtensionKeychain.write(data, key: key(endpoint))
    }

    private func request(_ endpoint: URL, route: String, body: [String: String]? = nil, token: String? = nil,
                         limit: Int = 16_384) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: endpoint.appendingPathComponent(route))
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode), http.statusCode != 204 else { return (Data(), http) }
        guard http.expectedContentLength <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        data.reserveCapacity(max(0, Int(http.expectedContentLength)))
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, http)
    }

    private func decode<T: Decodable>(_ type: T.Type, data: Data, response: HTTPURLResponse) throws -> T {
        guard response.mimeType == "application/json" else { throw URLError(.cannotDecodeContentData) }
        return try WidgetContract.decoder().decode(type, from: data)
    }

    private func throttle(_ response: HTTPURLResponse, state: inout WidgetCredential, endpoint: URL) -> WidgetFetchOutcome {
        state.failures = min(state.failures + 1, 5)
        let header = response.value(forHTTPHeaderField: "Retry-After")
        let retryDate: Date? = header.flatMap { value in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
            return formatter.date(from: value)
        }
        let seconds = header.flatMap(Double.init) ?? retryDate?.timeIntervalSinceNow ?? 0
        let until = Date().addingTimeInterval(max(Double(30 << state.failures), seconds))
        state.backoff = until
        save(state, endpoint: endpoint)
        return .waiting(until: until)
    }

    func requestReload(_ endpoint: URL?) -> Bool {
        guard let endpoint, inflight[endpoint] == nil, !starting.contains(endpoint) else { return false }
        let now = Date()
        if credential(endpoint).backoff.map({ $0 > now }) == true { return false }
        if let previous = lastManualReload[endpoint], now.timeIntervalSince(previous) < 15 { return false }
        lastManualReload[endpoint] = now
        return true
    }

    func start(_ endpoint: URL?, replace: Bool) async -> Bool {
        guard let endpoint, inflight[endpoint] == nil, starting.insert(endpoint).inserted else { return false }
        defer { starting.remove(endpoint) }
        var state = credential(endpoint)
        let now = Date()
        if state.grant.map({ $0.expires_at > now }) == true { return false }
        if state.backoff.map({ $0 > now }) == true { return false }
        if state.lastPairingStart.map({ now.timeIntervalSince($0) < 10 }) == true { return false }
        do {
            if let pending = state.pending, pending.expires_at > now {
                guard replace else { return false }
                let (_, response) = try await request(endpoint, route: "pair/cancel", body: [
                    "pairing_id": pending.pairing_id.uuidString.lowercased(), "client_secret": pending.client_secret
                ])
                if response.statusCode == 429 { _ = throttle(response, state: &state, endpoint: endpoint); return true }
                guard [200, 403, 404, 410].contains(response.statusCode) else { return false }
                state.pending = nil
                state.expired = true
                guard save(state, endpoint: endpoint) else { return true }
            }
            let (data, response) = try await request(endpoint, route: "pair/start", body: ["purpose": "widgetkit", "device_label": "iPhone WidgetKit"])
            if response.statusCode == 429 { _ = throttle(response, state: &state, endpoint: endpoint); return true }
            guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
            let pairing = try decode(PendingPair.self, data: data, response: response)
            guard WidgetContract.isPairingCode(pairing.short_code), pairing.expires_at > Date(), !pairing.client_secret.isEmpty,
                  save(WidgetCredential(pending: pairing, lastPairingStart: Date()), endpoint: endpoint) else { throw URLError(.cannotDecodeContentData) }
            return true
        } catch {
            // Short cooldown after an ambiguous start response, including a double tap.
            state.backoff = now.addingTimeInterval(20)
            save(state, endpoint: endpoint)
            return true
        }
    }

    func load(_ endpoint: URL?) async -> WidgetFetchOutcome {
        guard let endpoint else { return .needsServer }
        if let active = inflight[endpoint] { return await active.value }
        if starting.contains(endpoint) { return .unavailable }
        let task = Task { await fetch(endpoint) }
        inflight[endpoint] = task
        let outcome = await task.value
        inflight[endpoint] = nil
        return outcome
    }

    private func fetch(_ endpoint: URL) async -> WidgetFetchOutcome {
        var state = credential(endpoint)
        let now = Date()
        if state.pending.map({ $0.expires_at <= now }) == true {
            state.pending = nil
            state.expired = true
            save(state, endpoint: endpoint)
        }
        if state.grant.map({ $0.expires_at <= now }) == true {
            state = WidgetCredential(expired: true)
            save(state, endpoint: endpoint)
            return .unpaired(expired: true)
        }
        if let backoff = state.backoff, now < backoff { return .waiting(until: backoff) }
        if state.grant == nil, let pairing = state.pending {
            do {
                let (data, response) = try await request(endpoint, route: "pair/claim", body: [
                    "pairing_id": pairing.pairing_id.uuidString.lowercased(), "client_secret": pairing.client_secret
                ])
                if response.statusCode == 202 { return .pending(code: pairing.short_code, until: pairing.expires_at) }
                if response.statusCode == 429 { return throttle(response, state: &state, endpoint: endpoint) }
                if [403, 404, 410].contains(response.statusCode) {
                    save(WidgetCredential(expired: true), endpoint: endpoint)
                    return .unpaired(expired: true)
                }
                guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
                let grant = try decode(WidgetGrant.self, data: data, response: response)
                guard grant.companion_type == "widgetkit", grant.expires_at > Date(), grant.access_token.hasPrefix("ustw_") else { return .unavailable }
                state = WidgetCredential(grant: grant)
                guard save(state, endpoint: endpoint) else { return .unavailable }
            } catch {
                return Date() < pairing.expires_at ? .pending(code: pairing.short_code, until: pairing.expires_at) : .unpaired(expired: true)
            }
        }
        guard let grant = state.grant else { return .unpaired(expired: state.expired) }
        do {
            let (data, response) = try await request(endpoint, route: "latest", token: grant.access_token)
            if response.statusCode == 429 { return throttle(response, state: &state, endpoint: endpoint) }
            if [401, 403].contains(response.statusCode) {
                save(WidgetCredential(expired: true), endpoint: endpoint)
                return .unpaired(expired: true)
            }
            if response.statusCode == 204 {
                clearBackoff(state, endpoint: endpoint)
                return .empty
            }
            guard response.statusCode == 200 else { return .unavailable }
            let metadata = try decode(WidgetLatestResponse.self, data: data, response: response)
            guard let deadline = metadata.privacyDeadline else { return .unavailable }
            guard Date() < deadline, Date() < grant.expires_at else { return .empty }
            guard let route = metadata.safeThumbnailRoute else {
                clearBackoff(state, endpoint: endpoint)
                return .content(metadata, nil)
            }
            do {
                let (bytes, imageResponse) = try await request(endpoint, route: route, token: grant.access_token, limit: 512 * 1024)
                if imageResponse.statusCode != 429 { clearBackoff(state, endpoint: endpoint) }
                switch imageResponse.statusCode {
                case 401:
                    save(WidgetCredential(expired: true), endpoint: endpoint)
                    return .unpaired(expired: true)
                case 403: return .empty
                case 429: return throttle(imageResponse, state: &state, endpoint: endpoint)
                case 200 where imageResponse.mimeType == "image/jpeg": return .content(metadata, Self.thumbnail(bytes))
                default: return .content(metadata, nil)
                }
            } catch {
                return .content(metadata, nil)
            }
        } catch {
            return .unavailable
        }
    }

    private func clearBackoff(_ state: WidgetCredential, endpoint: URL) {
        guard state.backoff != nil || state.failures != 0 else { return }
        var cleared = state
        cleared.backoff = nil
        cleared.failures = 0
        save(cleared, endpoint: endpoint)
    }

    private static func thumbnail(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              (1...1200).contains(width), (1...1200).contains(height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 600
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
