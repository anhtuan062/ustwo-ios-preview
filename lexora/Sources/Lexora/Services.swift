import AVFoundation
import CryptoKit
import Foundation
import Security

struct EnrichRequest: Encodable, Sendable {
    var requestId: String
    var revision: Int
    var operation: String
    var input: Input
    var fields: [String]
    var locale: String = "vi"

    struct Input: Encodable, Sendable {
        var raw: String
        var kind: String
        var term: String?
        var meaningVi: String?
        var context: String? = nil
    }
}

struct EnrichResponse: Decodable, Sendable {
    var requestId: String
    var revision: Int
    var kind: String
    var status: String
    var validation: String
    var data: EnrichmentData?
    var sources: [SourceAttribution]
    var warnings: [String]
    var errors: [String: String]
    var missingFields: [String]
    var notApplicableFields: [String]
}

struct EnrichmentData: Codable, Sendable {
    var lemma: String?
    var suggestedLemma: String?
    var partOfSpeech: String?
    var candidateSenses: [String]?
    var dictionaryDefinitions: [String]?
    var suggestedMeaningVi: String?
    var definitionEn: String?
    var ipa: String?
    var pronunciationAudioURL: String?
    var examples: [ExampleItem]?
    var forms: [String]?
    var collocations: [String]?
    var english: String?
    var vietnamese: String?
    var correctionSuggestion: String?
    var explanation: String?
    var chunks: [ChunkItem]?
    var wordFamily: [String]?
    var synonyms: [String]?
    var antonyms: [String]?
    var structures: [String]?
    var registerNotes: [String]?
    var confusableWords: [String]?
    var commonMistakes: [String]?
    var stress: String?
    var syllables: Int?
    var usageExplanation: String?
    var memoryTip: String?
    var themedExamples: [ExampleItem]?
}

struct SourceAttribution: Codable, Sendable {
    var id: String
    var provider: String
    var label: String
    var url: String
    var kind: String
    var license: String?
    var author: String?
}

struct HealthResponse: Decodable { var status: String; var version: String }

struct ImageSearchResponse: Decodable, Sendable {
    var requestId: String
    var candidates: [ImageCandidate]
    var warnings: [String]
}

struct ImageCandidate: Decodable, Identifiable, Sendable {
    var id: String
    var title: String
    var thumbnailURL: String
    var sourceURL: String
    var author: String
    var license: String
    var licenseURL: String?
}

struct ServiceFailure: Error, Sendable {
    var message: String
    var statusCode: Int?
    var retryAfter: TimeInterval?
    var retryable: Bool
}

enum NetworkSettings {
    static let baseURLKey = "lexora.backend.baseURL"
    static let consentKey = "lexora.network.consent"
    static let accentKey = "lexora.speech.accent"
    static let rateKey = "lexora.speech.rate"
    static let imageSearchKey = "lexora.images.autoSearch"

    static var baseURL: URL? {
        guard let raw = UserDefaults.standard.string(forKey: baseURLKey),
              let url = URL(string: raw), let host = url.host, !host.isEmpty,
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, url.path.isEmpty || url.path == "/" else { return nil }
        return url
    }

    static var canCallService: Bool {
        UserDefaults.standard.bool(forKey: consentKey) && baseURL != nil && KeychainTokenStore.read() != nil
    }
}

enum KeychainTokenStore {
    private static let account = "device-token"
    private static var service: String { Bundle.main.bundleIdentifier ?? "vn.lexora.ios" }

    static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult static func write(_ token: String) -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        let data = Data(token.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
}

enum EnrichmentClient {
    static func health(baseURL: URL) async throws -> HealthResponse {
        var request = URLRequest(url: baseURL.appending(path: "health"), timeoutInterval: 8)
        request.httpMethod = "GET"
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data: data)
        return try JSONDecoder().decode(HealthResponse.self, from: data)
    }

    static func enrich(baseURL: URL, token: String, requestBody: EnrichRequest) async -> Result<EnrichResponse, ServiceFailure> {
        do {
            let url = endpoint(baseURL, path: "v1/enrich")
            var request = URLRequest(url: url, timeoutInterval: 38)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(requestBody.requestId, forHTTPHeaderField: "Idempotency-Key")
            request.httpBody = try JSONEncoder().encode(requestBody)
            let (data, response) = try await URLSession.shared.data(for: request)
            try check(response, data: data)
            return .success(try JSONDecoder().decode(EnrichResponse.self, from: data))
        } catch let failure as ServiceFailure { return .failure(failure) }
        catch {
            return .failure(ServiceFailure(message: "Không kết nối được dịch vụ. Kiểm tra mạng và URL HTTPS.",
                                           statusCode: nil, retryAfter: nil, retryable: true))
        }
    }

    static func searchImages(baseURL: URL, token: String, requestId: String,
                             term: String, meaning: String?) async throws -> ImageSearchResponse {
        let url = endpoint(baseURL, path: "v1/images/search")
        var request = URLRequest(url: url, timeoutInterval: 22)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = ["requestId": requestId, "term": term,
                                   "meaningVi": meaning as Any? ?? NSNull(), "limit": 8]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data: data)
        return try JSONDecoder().decode(ImageSearchResponse.self, from: data)
    }

    private static func endpoint(_ baseURL: URL, path: String) -> URL {
        baseURL.appending(path: path)
    }

    private static func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ServiceFailure(message: "Phản hồi dịch vụ không hợp lệ.", statusCode: nil, retryAfter: nil, retryable: true)
        }
        guard (200..<300).contains(http.statusCode) else {
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            let retryable = http.statusCode == 408 || http.statusCode == 425 || http.statusCode == 429 || http.statusCode >= 500
            let message: String
            switch http.statusCode {
            case 401, 403: message = "Token thiết bị không hợp lệ. Cập nhật token trong Cài đặt."
            case 413: message = "Nội dung quá dài. Hãy rút gọn rồi thử lại."
            case 429: message = "Dịch vụ đang giới hạn yêu cầu. Lexora sẽ thử lại sau."
            case 400...499: message = "Dịch vụ không chấp nhận yêu cầu (\(http.statusCode))."
            default: message = "Dịch vụ đang gặp lỗi tạm thời (\(http.statusCode))."
            }
            throw ServiceFailure(message: message, statusCode: http.statusCode,
                                 retryAfter: retry, retryable: retryable)
        }
        _ = data
    }
}

@MainActor enum SpeechService {
    static let shared = SpeechController()
}

@MainActor final class SpeechController: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var currentUtterance: AVSpeechUtterance?
    private var playbackGeneration = 0
    override init() { super.init(); synthesizer.delegate = self }

    func speak(_ text: String) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        let accent = UserDefaults.standard.string(forKey: NetworkSettings.accentKey) ?? "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: accent) ?? AVSpeechSynthesisVoice(language: "en-US")
        let rate = UserDefaults.standard.object(forKey: NetworkSettings.rateKey) as? Double ?? 0.48
        utterance.rate = Float(max(0.35, min(0.58, rate)))
        currentUtterance = utterance
        synthesizer.speak(utterance)
    }

    func play(_ text: String, recordedURL: String?) async {
        stop()
        let generation = playbackGeneration
        guard let recordedURL, let url = URL(string: recordedURL), url.scheme == "https",
              let host = url.host, host == "dictionaryapi.dev" || host.hasSuffix(".dictionaryapi.dev") else {
            speak(text); return
        }
        if let localURL = AudioCache.cachedURL(for: url) {
            playLocal(localURL, fallbackText: text)
            return
        }
        guard NetworkSettings.canCallService else { speak(text); return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard generation == playbackGeneration else { return }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  http.url?.scheme == "https", http.url?.host == host, data.count <= 8_000_000,
                  let mime = http.value(forHTTPHeaderField: "Content-Type"), mime.hasPrefix("audio/") else {
                speak(text); return
            }
            let localURL = try AudioCache.store(data, for: url)
            playLocal(localURL, fallbackText: text)
        } catch {
            guard generation == playbackGeneration else { return }
            speak(text)
        }
    }

    private func playLocal(_ url: URL, fallbackText: String) {
        do {
            audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer?.prepareToPlay()
            if audioPlayer?.play() != true { speak(fallbackText) }
        } catch { speak(fallbackText) }
    }

    func voiceStatus(for language: String) -> String {
        if AVSpeechSynthesisVoice(language: language) != nil { return "Giọng \(language) đã có trên thiết bị." }
        if AVSpeechSynthesisVoice(language: "en-US") != nil {
            return "Chưa có giọng \(language); giọng máy sẽ dùng en-US. Có thể tải thêm giọng trong Cài đặt iOS."
        }
        return "Máy chưa có giọng tiếng Anh đã chọn. Tải giọng tiếng Anh trong Cài đặt iOS rồi thử lại."
    }

    func stop() {
        playbackGeneration += 1
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking(at: .immediate)
        currentUtterance = nil
    }
}

private enum AudioCache {
    private static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lexora/Audio", isDirectory: true)
    }

    private static func fileURL(for remoteURL: URL) -> URL {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest).audio")
    }

    static func cachedURL(for remoteURL: URL) -> URL? {
        let file = fileURL(for: remoteURL)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static func store(_ data: Data, for remoteURL: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = fileURL(for: remoteURL)
        try data.write(to: file, options: .atomic)
        return file
    }
}

enum ImageStorage {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lexora/Media", isDirectory: true)
    }
    static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lexora", isDirectory: true)
    }

    static func save(_ data: Data, suggestedName: String) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeName = suggestedName.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }
            .map(String.init).joined()
        let name = (safeName.isEmpty ? UUID().uuidString : safeName)
        let path = "Lexora/Media/\(name)"
        try data.write(to: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(path), options: .atomic)
        return path
    }

    static func clearReloadableCache() throws {
        if FileManager.default.fileExists(atPath: cacheDirectory.path) {
            try FileManager.default.removeItem(at: cacheDirectory)
        }
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    static func deleteStoredMedia(relativePath: String) throws {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let mediaRoot = support.appendingPathComponent("Lexora/Media", isDirectory: true).standardizedFileURL
        let candidate = support.appendingPathComponent(relativePath).standardizedFileURL
        let prefix = mediaRoot.path + "/"
        guard candidate.path.hasPrefix(prefix) else { return }
        if FileManager.default.fileExists(atPath: candidate.path) { try FileManager.default.removeItem(at: candidate) }
    }
}
