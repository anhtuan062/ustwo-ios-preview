import AppIntents
import Foundation
import Security
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Editorial Palette Constants (Light/Dark harmonized with UsTwoTheme)

private enum WidgetPalette {
    static let canvas = Color(red: 0.988, green: 0.973, blue: 0.953)       // #FCF8F3 (V6 paper)
    static let ink = Color(red: 0.188, green: 0.102, blue: 0.086)          // #301A16 (V6 espresso ink)
    static let muted = Color(red: 0.408, green: 0.373, blue: 0.357)        // #685F5B (V6 taupe)
    static let accent = Color(red: 0.545, green: 0.067, blue: 0.145)       // #8B1125 (V6 burgundy)
    static let surfaceMuted = Color(red: 0.949, green: 0.906, blue: 0.863) // #F2E7DC (V6 sand)
}

// MARK: - Extension-Local Keychain (works WITHOUT App Groups on SideStore/iloader Full builds)

private enum ExtensionKeychain {
    private static let service = "com.ustwo.widget.extension.keychain"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var res: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &res) == errSecSuccess,
              let data = res as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        delete(key)
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func clearPairing() {
        delete("grant_token")
        delete("pairing_id")
        delete("client_secret")
        delete("short_code")
        delete("last_etag")
    }
}

// MARK: - iOS 17/18 Widget Configuration Intent (Long-press Widget -> Sửa tiện ích -> paste Supabase URL!)

struct UsTwoWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Cấu hình máy chủ UsTwo"
    static var description = IntentDescription("Dán địa chỉ máy chủ Supabase để Widget lấy mã ghép và đồng bộ ảnh + trạng thái.")

    @Parameter(title: "Địa chỉ máy chủ (URL)", description: "VD: https://xxx.supabase.co")
    var serverURL: String?

    init() {}

    init(serverURL: String?) {
        self.serverURL = serverURL
    }
}

// MARK: - App Intents for Interactive Widget Pairing & Manual Refresh (iOS 17+/18)

struct RefreshUsTwoWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Làm mới Widget UsTwo"
    static var description = IntentDescription("Kiểm tra ghép đôi hoặc tải lại khoảnh khắc mới nhất.")

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct StartWidgetPairingIntent: AppIntent {
    static var title: LocalizedStringResource = "Tạo mã ghép Widget UsTwo"
    static var description = IntentDescription("Tạo mã xác nhận 6 ký tự dùng một lần để duyệt trong ứng dụng UsTwo.")

    func perform() async throws -> some IntentResult {
        _ = await WidgetHTTPSClient.startPairingIfNeeded(forceNew: true, overrideServerURL: nil)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Direct HTTPS Client for WidgetKit (NO App Groups or APNs required)

private struct WidgetLatestResponse: Decodable {
    let moment_id: UUID?
    let version: String
    let sender_name: String?
    let caption: String?
    let partner_status_text: String?
    let love_days_count: Int?
    let created_at: Date?
    let expires_at: Date
    let thumbnail_path: String?
    let deep_link: String?
    let couple_name: String?
}

private enum WidgetFetchOutcome {
    case needsServerURL
    case unpaired(shortCode: String?, errorHint: String?)
    case noPhoto(coupleName: String?, loveDaysCount: Int?, partnerStatusText: String?)
    case moment(WidgetLatestResponse, UIImage?)
    case discreetFallback(message: String)
}

private enum WidgetHTTPSClient {
    static func normalizeServerURL(_ raw: String?) -> URL? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.contains("YOUR-"),
              let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              !host.isEmpty,
              host != "127.0.0.1",
              host != "localhost" else {
            return nil
        }
        return url
    }

    static func syncConfiguredServerURL(_ overrideURL: String?) -> URL? {
        if let valid = normalizeServerURL(overrideURL) {
            let prev = ExtensionKeychain.get("custom_server_url")
            if prev != valid.absoluteString {
                ExtensionKeychain.set(valid.absoluteString, for: "custom_server_url")
                ExtensionKeychain.delete("last_error")
            }
            return valid
        }
        if let saved = normalizeServerURL(ExtensionKeychain.get("custom_server_url")) {
            return saved
        }
        if let bundled = normalizeServerURL(Bundle.main.infoDictionary?["USTWO_SUPABASE_URL"] as? String) {
            return bundled
        }
        return nil
    }

    static func baseWidgetAPIURL(overrideServerURL: String? = nil) -> URL? {
        guard let root = syncConfiguredServerURL(overrideServerURL) else { return nil }
        return root.appendingPathComponent("functions/v1/widget-api")
    }

    static func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }

    static func startPairingIfNeeded(forceNew: Bool = false, overrideServerURL: String?) async -> String? {
        if !forceNew, let existingCode = ExtensionKeychain.get("short_code"),
           ExtensionKeychain.get("pairing_id") != nil,
           ExtensionKeychain.get("client_secret") != nil {
            return existingCode
        }
        guard let base = baseWidgetAPIURL(overrideServerURL: overrideServerURL) else {
            ExtensionKeychain.set("Nhấn giữ Widget → Sửa tiện ích → dán URL máy chủ", for: "last_error")
            return nil
        }
        var req = URLRequest(url: base.appendingPathComponent("pair/start"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = ["purpose": "widgetkit", "device_label": "iPhone WidgetKit"]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        struct StartRes: Decodable { let pairing_id: String; let short_code: String; let client_secret: String }
        do {
            let (data, resp) = try await makeSession().data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                ExtensionKeychain.set("Không nhận được phản hồi từ máy chủ", for: "last_error")
                return nil
            }
            guard http.statusCode == 200 else {
                if http.statusCode == 401 || http.statusCode == 404 {
                    ExtensionKeychain.set("Chưa deploy widget-api (--no-verify-jwt)", for: "last_error")
                } else {
                    ExtensionKeychain.set("Lỗi máy chủ (HTTP \(http.statusCode))", for: "last_error")
                }
                return nil
            }
            guard let parsed = try? JSONDecoder().decode(StartRes.self, from: data) else {
                ExtensionKeychain.set("Phản hồi không hợp lệ từ widget-api", for: "last_error")
                return nil
            }
            ExtensionKeychain.delete("last_error")
            ExtensionKeychain.set(parsed.pairing_id, for: "pairing_id")
            ExtensionKeychain.set(parsed.client_secret, for: "client_secret")
            ExtensionKeychain.set(parsed.short_code, for: "short_code")
            return parsed.short_code
        } catch {
            ExtensionKeychain.set("Không kết nối được máy chủ", for: "last_error")
            return nil
        }
    }

    static func tryClaimIfPending(overrideServerURL: String?) async -> String? {
        guard let base = baseWidgetAPIURL(overrideServerURL: overrideServerURL),
              let pairingId = ExtensionKeychain.get("pairing_id"),
              let secret = ExtensionKeychain.get("client_secret") else { return nil }
        var req = URLRequest(url: base.appendingPathComponent("pair/claim"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["pairing_id": pairingId, "client_secret": secret])

        struct ClaimRes: Decodable { let access_token: String }
        guard let (data, resp) = try? await makeSession().data(for: req),
              let http = resp as? HTTPURLResponse else { return nil }
        if http.statusCode == 200, let parsed = try? JSONDecoder().decode(ClaimRes.self, from: data) {
            ExtensionKeychain.set(parsed.access_token, for: "grant_token")
            ExtensionKeychain.delete("short_code")
            ExtensionKeychain.delete("pairing_id")
            ExtensionKeychain.delete("client_secret")
            ExtensionKeychain.delete("last_error")
            return parsed.access_token
        }
        if http.statusCode == 410 || http.statusCode == 403 {
            ExtensionKeychain.delete("short_code")
            ExtensionKeychain.delete("pairing_id")
            ExtensionKeychain.delete("client_secret")
            ExtensionKeychain.set("Mã đã hết hạn — chạm Lấy mã lại", for: "last_error")
        }
        return nil
    }

    static func fetchLatest(overrideServerURL: String?) async -> WidgetFetchOutcome {
        guard let base = baseWidgetAPIURL(overrideServerURL: overrideServerURL) else {
            return .needsServerURL
        }

        var token = ExtensionKeychain.get("grant_token")
        if token == nil {
            token = await tryClaimIfPending(overrideServerURL: overrideServerURL)
        }
        guard let accessToken = token else {
            let code = ExtensionKeychain.get("short_code")
            let err = ExtensionKeychain.get("last_error")
            return .unpaired(shortCode: code, errorHint: err)
        }

        var req = URLRequest(url: base.appendingPathComponent("latest"))
        req.httpMethod = "GET"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        guard let (data, resp) = try? await makeSession().data(for: req),
              let http = resp as? HTTPURLResponse else {
            return .discreetFallback(message: "Chạm để mở")
        }

        switch http.statusCode {
        case 200:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let parsed = try? decoder.decode(WidgetLatestResponse.self, from: data) else {
                return .discreetFallback(message: "Chạm để mở")
            }
            ExtensionKeychain.set(parsed.version, for: "last_etag")
            if let thumbPath = parsed.thumbnail_path, parsed.moment_id != nil {
                let img = await fetchThumbnail(base: base, path: thumbPath, token: accessToken)
                return .moment(parsed, img)
            }
            return .noPhoto(
                coupleName: parsed.couple_name,
                loveDaysCount: parsed.love_days_count,
                partnerStatusText: parsed.partner_status_text
            )
        case 204:
            return .noPhoto(coupleName: "UsTwo", loveDaysCount: nil, partnerStatusText: nil)
        case 401, 403:
            ExtensionKeychain.clearPairing()
            return .unpaired(shortCode: nil, errorHint: nil)
        case 429:
            return .discreetFallback(message: "Đang chờ làm mới")
        default:
            return .discreetFallback(message: "Chạm để mở")
        }
    }

    private static func fetchThumbnail(base: URL, path: String, token: String) async -> UIImage? {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var req = URLRequest(url: base.appendingPathComponent(trimmed))
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await makeSession().data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 2_500_000 else { return nil }
        return UIImage(data: data)
    }
}

// MARK: - Timeline Entry & AppIntentTimelineProvider

struct UsTwoWidgetEntry: TimelineEntry {
    let date: Date
    let needsServerURL: Bool
    let isPaired: Bool
    let pairingCode: String?
    let errorHint: String?
    let momentId: UUID?
    let senderName: String?
    let caption: String?
    let partnerStatusText: String?
    let loveDaysCount: Int?
    let momentDate: Date?
    let coupleName: String?
    let fallbackNote: String?
    let thumbnailImage: UIImage?
    let localSnapshot: WidgetSnapshot?
}

struct UsTwoAppIntentProvider: AppIntentTimelineProvider {
    typealias Entry = UsTwoWidgetEntry
    typealias Intent = UsTwoWidgetConfigIntent

    func placeholder(in context: Context) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(
            date: Date(), needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
            momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, momentDate: nil,
            coupleName: "UsTwo", fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: nil
        )
    }

    func snapshot(for configuration: UsTwoWidgetConfigIntent, in context: Context) async -> UsTwoWidgetEntry {
        placeholder(in: context)
    }

    func timeline(for configuration: UsTwoWidgetConfigIntent, in context: Context) async -> Timeline<UsTwoWidgetEntry> {
        let now = Date()
        let outcome = await WidgetHTTPSClient.fetchLatest(overrideServerURL: configuration.serverURL)
        let optionalGroupStore = (Bundle.main.infoDictionary?["USTWO_APP_GROUP_ID"] as? String)
            .map { WidgetSnapshotStore(appGroupIdentifier: $0) }
        let localSnap = optionalGroupStore?.load(now: now)

        var entries: [UsTwoWidgetEntry] = []
        switch outcome {
        case .needsServerURL:
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: true, isPaired: false, pairingCode: nil,
                errorHint: "Nhấn giữ Widget → Sửa tiện ích → dán URL máy chủ",
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Chưa nhập URL", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .moment(let meta, let image):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: meta.moment_id, senderName: meta.sender_name, caption: meta.caption,
                partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount,
                momentDate: meta.created_at, coupleName: meta.couple_name,
                fallbackNote: nil, thumbnailImage: image, localSnapshot: localSnap
            ))
            entries.append(UsTwoWidgetEntry(
                date: meta.expires_at, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount, momentDate: nil,
                coupleName: meta.couple_name ?? "UsTwo", fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: nil
            ))
        case .unpaired(let code, let err):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: false, pairingCode: code, errorHint: err,
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Kết nối UsTwo", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .noPhoto(let coupleName, let loveDays, let statusText):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil,
                partnerStatusText: statusText ?? localSnap?.partnerStatusText,
                loveDaysCount: loveDays ?? localSnap?.loveDaysCount,
                momentDate: nil, coupleName: coupleName ?? "UsTwo", fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .discreetFallback(let msg):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: localSnap?.partnerStatusText,
                loveDaysCount: localSnap?.loveDaysCount,
                momentDate: nil, coupleName: "UsTwo", fallbackNote: msg, thumbnailImage: nil, localSnapshot: localSnap
            ))
        }

        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}

// MARK: - 1. Main Moment Photo & Partner Status Widget

struct MomentPhotoWidget: Widget {
    let kind: String = "UsTwoMomentWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: UsTwoWidgetConfigIntent.self, provider: UsTwoAppIntentProvider()) { entry in
            MomentWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPalette.canvas
                }
        }
        .configurationDisplayName("Ảnh & Trạng thái UsTwo")
        .description("Hiển thị ảnh khoảnh khắc mới nhất và trạng thái hiện tại của người ấy.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MomentWidgetView: View {
    let entry: UsTwoWidgetEntry

    var body: some View {
        if entry.needsServerURL {
            VStack(spacing: 6) {
                Text("UsTwo")
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                Text("Nhấn giữ Widget → Sửa tiện ích → dán URL máy chủ Supabase.")
                    .font(.system(size: 11))
                    .foregroundStyle(WidgetPalette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            .padding(4)
            .widgetURL(UsTwoDeepLink.home.url)
        } else if !entry.isPaired {
            VStack(spacing: 5) {
                Text("UsTwo")
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                if let code = entry.pairingCode {
                    Text(code)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetPalette.ink)
                        .tracking(2)
                    Text("Nhập mã trong app · 5p")
                        .font(.system(size: 9.5))
                        .foregroundStyle(WidgetPalette.muted)
                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Text("Đã duyệt")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WidgetPalette.accent)
                } else {
                    Text(entry.errorHint ?? "Ghép widget với UsTwo")
                        .font(.system(size: 10.5))
                        .foregroundStyle(entry.errorHint != nil ? WidgetPalette.accent : WidgetPalette.muted)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Button(intent: StartWidgetPairingIntent()) {
                        Text("Lấy mã")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WidgetPalette.accent)
                }
            }
            .widgetURL(UsTwoDeepLink.home.url)
        } else if let momentId = entry.momentId {
            ZStack {
                if let img = entry.thumbnailImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    WidgetPalette.surfaceMuted
                }

                VStack(spacing: 0) {
                    if let status = entry.partnerStatusText, !status.isEmpty {
                        HStack {
                            Text(status)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.black.opacity(0.54))
                                .clipShape(Capsule())
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 8)
                    }

                    Spacer()

                    if entry.senderName != nil || (entry.caption?.isEmpty == false) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                if let sender = entry.senderName {
                                    Text(sender)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                }
                                Spacer()
                                Button(intent: RefreshUsTwoWidgetIntent()) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                                .buttonStyle(.plain)
                            }
                            if let caption = entry.caption, !caption.isEmpty {
                                Text(caption)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.95))
                                    .lineLimit(1)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.42))
                    }
                }
            }
            .widgetURL(UsTwoDeepLink.moment(id: momentId).url)
        } else {
            VStack(spacing: 6) {
                Text("UsTwo")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                if let status = entry.partnerStatusText, !status.isEmpty {
                    Text(status)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(WidgetPalette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                } else {
                    Text(entry.fallbackNote ?? "Chạm để mở")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.muted)
                        .multilineTextAlignment(.center)
                }
                Button(intent: RefreshUsTwoWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.muted)
                }
                .buttonStyle(.plain)
            }
            .widgetURL(UsTwoDeepLink.home.url)
        }
    }
}

// MARK: - 2. Counter & Status Widget

struct CoupleCounterAndStatusWidget: Widget {
    let kind: String = "UsTwoStatusCounterWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: UsTwoWidgetConfigIntent.self, provider: UsTwoAppIntentProvider()) { entry in
            let isDiscreet = entry.localSnapshot?.isDiscreetMode ?? false
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.coupleName ?? entry.localSnapshot?.coupleName ?? "UsTwo")
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                    .lineLimit(1)

                if let days = (entry.loveDaysCount ?? entry.localSnapshot?.loveDaysCount), !isDiscreet {
                    Text("\(days) ngày")
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                } else {
                    Text("Bên nhau")
                        .font(.system(size: 18, weight: .semibold, design: .serif))
                        .foregroundStyle(WidgetPalette.ink)
                }

                let liveStatus = entry.partnerStatusText ?? (isDiscreet ? nil : entry.localSnapshot?.partnerStatusText)
                if let status = liveStatus, !status.isEmpty {
                    Text(status)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(UsTwoDeepLink.home.url)
            .containerBackground(for: .widget) {
                WidgetPalette.canvas
            }
        }
        .configurationDisplayName("Đếm ngày & Trạng thái")
        .description("Hiển thị số ngày bên nhau và trạng thái hiện tại của người ấy.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - 3. Virtual Pet Widget

struct VirtualPetWidget: Widget {
    let kind: String = "UsTwoPetWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: UsTwoWidgetConfigIntent.self, provider: UsTwoAppIntentProvider()) { entry in
            VStack(spacing: 6) {
                Image(systemName: "pawprint")
                    .font(.title2)
                    .foregroundStyle(WidgetPalette.accent)
                Text(entry.localSnapshot?.petName ?? "Mơ")
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.ink)
                if let stage = entry.localSnapshot?.petStage {
                    Text("Giai đoạn \(stage)")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.muted)
                }
            }
            .widgetURL(UsTwoDeepLink.pet.url)
            .containerBackground(for: .widget) {
                WidgetPalette.canvas
            }
        }
        .configurationDisplayName("Thú cưng UsTwo")
        .description("Mở nhanh phòng chung và chăm sóc thú cưng.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct UsTwoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MomentPhotoWidget()
        CoupleCounterAndStatusWidget()
        VirtualPetWidget()
    }
}
