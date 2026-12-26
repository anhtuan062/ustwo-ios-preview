import AppIntents
import Foundation
import ImageIO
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
    let day_counter_label: String?
    let created_at: Date?
    let expires_at: Date?
    let thumbnail_path: String?
    let deep_link: String?
    let couple_name: String?
}

private enum WidgetFetchOutcome {
    case needsServerURL
    case unpaired(shortCode: String?, errorHint: String?)
    case noPhoto(coupleName: String?, loveDaysCount: Int?, dayCounterLabel: String?, partnerStatusText: String?)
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

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        decoder.dateDecodingStrategy = .custom { dec in
            let container = try dec.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = fractional.date(from: raw) ?? standard.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported ISO8601 date: \(raw)")
        }
        return decoder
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
            guard let parsed = try? makeDecoder().decode(WidgetLatestResponse.self, from: data) else {
                return .discreetFallback(message: "Chưa đọc được dữ liệu")
            }
            ExtensionKeychain.set(parsed.version, for: "last_etag")
            if let thumbPath = parsed.thumbnail_path, parsed.moment_id != nil {
                let img = await fetchThumbnail(base: base, path: thumbPath, token: accessToken)
                return .moment(parsed, img)
            }
            return .noPhoto(
                coupleName: parsed.couple_name,
                loveDaysCount: parsed.love_days_count,
                dayCounterLabel: parsed.day_counter_label,
                partnerStatusText: parsed.partner_status_text
            )
        case 204:
            return .noPhoto(coupleName: "UsTwo", loveDaysCount: nil, dayCounterLabel: nil, partnerStatusText: nil)
        case 401, 403:
            ExtensionKeychain.clearPairing()
            return .unpaired(shortCode: nil, errorHint: nil)
        case 429:
            return .discreetFallback(message: "Đang chờ làm mới")
        default:
            return .discreetFallback(message: "Lỗi HTTP \(http.statusCode)")
        }
    }

    private static func fetchThumbnail(base: URL, path: String, token: String) async -> UIImage? {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var req = URLRequest(url: base.appendingPathComponent(trimmed))
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await makeSession().data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 6_000_000 else { return nil }
        // Downsample safely to max 720px so WidgetKit never hits its bitmap memory limit and drops the image
        if let src = CGImageSourceCreateWithData(data as CFData, nil) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 720
            ]
            if let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                return UIImage(cgImage: cgImg)
            }
        }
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
    let dayCounterLabel: String?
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
            momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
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
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Chưa nhập URL", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .moment(let meta, let image):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: meta.moment_id, senderName: meta.sender_name, caption: meta.caption,
                partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount,
                dayCounterLabel: meta.day_counter_label ?? localSnap?.dayCounterLabel,
                momentDate: meta.created_at, coupleName: meta.couple_name,
                fallbackNote: nil, thumbnailImage: image, localSnapshot: localSnap
            ))
            let expiryDate = meta.expires_at ?? now.addingTimeInterval(6 * 3600)
            entries.append(UsTwoWidgetEntry(
                date: expiryDate, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil,
                partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount,
                dayCounterLabel: meta.day_counter_label ?? localSnap?.dayCounterLabel, momentDate: nil,
                coupleName: meta.couple_name ?? "UsTwo", fallbackNote: "Chạm để làm mới", thumbnailImage: nil, localSnapshot: nil
            ))
        case .unpaired(let code, let err):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: false, pairingCode: code, errorHint: err,
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: nil, loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Kết nối UsTwo", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .noPhoto(let coupleName, let loveDays, let counterLabel, let statusText):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil,
                partnerStatusText: statusText ?? localSnap?.partnerStatusText,
                loveDaysCount: loveDays ?? localSnap?.loveDaysCount,
                dayCounterLabel: counterLabel ?? localSnap?.dayCounterLabel,
                momentDate: nil, coupleName: coupleName ?? "UsTwo", fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .discreetFallback(let msg):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, senderName: nil, caption: nil, partnerStatusText: localSnap?.partnerStatusText,
                loveDaysCount: localSnap?.loveDaysCount,
                dayCounterLabel: localSnap?.dayCounterLabel,
                momentDate: nil, coupleName: "UsTwo", fallbackNote: msg, thumbnailImage: nil, localSnapshot: localSnap
            ))
        }

        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}

// MARK: - Single Unified UsTwo Widget (Photo + Love Days + Partner Status in Small & Medium)

struct MomentPhotoWidget: Widget {
    let kind: String = "UsTwoMomentWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: UsTwoWidgetConfigIntent.self, provider: UsTwoAppIntentProvider()) { entry in
            UnifiedUsTwoWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPalette.canvas
                }
        }
        .configurationDisplayName("UsTwo")
        .description("Ảnh khoảnh khắc mới nhất, bộ đếm ngày và trạng thái của người ấy.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct UnifiedUsTwoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsTwoWidgetEntry

    private var resolvedDays: Int? {
        entry.loveDaysCount ?? entry.localSnapshot?.loveDaysCount
    }

    private var resolvedCounterLabel: String {
        CoupleCalendarMath.normalizedCounterLabel(entry.dayCounterLabel ?? entry.localSnapshot?.dayCounterLabel)
    }

    private var resolvedStatus: String? {
        let s = entry.partnerStatusText ?? entry.localSnapshot?.partnerStatusText
        return (s?.isEmpty == false) ? s : nil
    }

    private var resolvedCoupleName: String {
        let name = entry.coupleName ?? entry.localSnapshot?.coupleName ?? "UsTwo"
        return name.isEmpty ? "UsTwo" : name
    }

    var body: some View {
        if entry.needsServerURL {
            setupPromptCard(
                title: "UsTwo",
                message: "Nhấn giữ Widget → Sửa tiện ích → dán URL máy chủ Supabase.",
                actionTitle: nil
            )
            .widgetURL(UsTwoDeepLink.home.url)
        } else if !entry.isPaired {
            unpairedCard
                .widgetURL(UsTwoDeepLink.home.url)
        } else if family == .systemMedium {
            mediumUnifiedLayout
        } else {
            smallUnifiedLayout
        }
    }

    // MARK: - Unpaired / Setup States

    private func setupPromptCard(title: String, message: String, actionTitle: String?) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .serif))
                .foregroundStyle(WidgetPalette.accent)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(WidgetPalette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unpairedCard: some View {
        VStack(spacing: 6) {
            Text("UsTwo")
                .font(.system(size: 13.5, weight: .semibold, design: .serif))
                .foregroundStyle(WidgetPalette.accent)
            if let code = entry.pairingCode {
                Text(code)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetPalette.ink)
                    .tracking(2)
                Text("Nhập mã trong app · 5 phút")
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
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Small (2x2): Full-bleed Photo + Status/Days Pill + Caption (or Editorial Days/Status Card)

    @ViewBuilder
    private var smallUnifiedLayout: some View {
        if let momentId = entry.momentId, let img = entry.thumbnailImage {
            ZStack {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.28), Color.clear, Color.black.opacity(0.56)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        if let status = resolvedStatus {
                            Text(status)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.52))
                                .clipShape(Capsule())
                        } else if let days = resolvedDays {
                            Text("\(days) ngày")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.52))
                                .clipShape(Capsule())
                        }
                        Spacer(minLength: 2)
                        Button(intent: RefreshUsTwoWidgetIntent()) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(5)
                                .background(Color.black.opacity(0.35))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 10)

                    Spacer()

                    VStack(alignment: .leading, spacing: 2) {
                        if let caption = entry.caption, !caption.isEmpty {
                            Text(caption)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                        }
                        HStack(spacing: 4) {
                            if let sender = entry.senderName {
                                Text(sender)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(1)
                            }
                            if let days = resolvedDays, resolvedStatus != nil {
                                Text("· \(days) ngày")
                                    .font(.system(size: 10, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.bottom, 10)
                }
            }
            .widgetURL(UsTwoDeepLink.moment(id: momentId).url)
        } else {
            // No photo yet: warm editorial card with Love Days + Partner Status
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(resolvedCoupleName)
                        .font(.system(size: 12.5, weight: .semibold, design: .serif))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(1)
                    Spacer()
                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WidgetPalette.muted)
                    }
                    .buttonStyle(.plain)
                }

                if let days = resolvedDays {
                    Text("\(days)")
                        .font(.system(size: 26, weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(resolvedCounterLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                } else {
                    Text("UsTwo")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(WidgetPalette.ink)
                }

                Spacer(minLength: 0)

                if let status = resolvedStatus {
                    Text(status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(WidgetPalette.surfaceMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Text(entry.fallbackNote ?? "Chưa có ảnh mới")
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(UsTwoDeepLink.home.url)
        }
    }

    // MARK: - Medium (4x2): Photo on Left + Love Days, Live Partner Status & Caption on Right

    private var mediumUnifiedLayout: some View {
        HStack(spacing: 12) {
            ZStack {
                if let img = entry.thumbnailImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    WidgetPalette.surfaceMuted
                    VStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.title3)
                            .foregroundStyle(WidgetPalette.accent.opacity(0.8))
                        Text("Chưa có ảnh")
                            .font(.system(size: 10))
                            .foregroundStyle(WidgetPalette.muted)
                    }
                }
            }
            .frame(width: 132, height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(resolvedCoupleName)
                        .font(.system(size: 12.5, weight: .semibold, design: .serif))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(1)
                    Spacer()
                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WidgetPalette.muted)
                    }
                    .buttonStyle(.plain)
                }

                if let days = resolvedDays {
                    Text("\(days) \(resolvedCounterLabel)")
                        .font(.system(size: 17, weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                if let status = resolvedStatus {
                    Text(status)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(WidgetPalette.surfaceMuted)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 0)

                if let caption = entry.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 11.5))
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(2)
                } else if let sender = entry.senderName {
                    Text("Ảnh mới từ \(sender)")
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                } else {
                    Text(entry.fallbackNote ?? "Chạm để mở UsTwo")
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(entry.momentId.map { UsTwoDeepLink.moment(id: $0).url } ?? UsTwoDeepLink.home.url)
    }
}

@main
struct UsTwoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MomentPhotoWidget()
    }
}
