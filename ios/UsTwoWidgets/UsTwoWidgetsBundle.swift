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
    let media_kind: String?
    let version: String
    let sender_name: String?
    let partner_name: String?
    let caption: String?
    let partner_status_text: String?
    let partner_battery_percent: Int?
    let partner_is_charging: Bool?
    let partner_location_label: String?
    let approximate_distance_text: String?
    let partner_location_updated_at: Date?
    let latest_touch_kind: String?
    let latest_touch_note: String?
    let latest_touch_at: Date?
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
    case noPhoto(WidgetLatestResponse?)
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

    private static let defaultPublicServerURL = "https://bzlqntkqrvtbqvudzpmd.supabase.co"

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
        return URL(string: defaultPublicServerURL)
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
            var code = ExtensionKeychain.get("short_code")
            if code == nil {
                code = await startPairingIfNeeded(forceNew: false, overrideServerURL: overrideServerURL)
            }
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
            return .noPhoto(parsed)
        case 204:
            return .noPhoto(nil)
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
    let mediaKind: String?
    let senderName: String?
    let partnerName: String?
    let caption: String?
    let partnerStatusText: String?
    let partnerBatteryPercent: Int?
    let partnerIsCharging: Bool?
    let partnerLocationLabel: String?
    let approximateDistanceText: String?
    let partnerLocationUpdatedAt: Date?
    let latestTouchKind: String?
    let latestTouchNote: String?
    let latestTouchAt: Date?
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
            momentId: nil, mediaKind: nil, senderName: nil, partnerName: "Người ấy", caption: nil,
            partnerStatusText: "Đang rảnh", partnerBatteryPercent: 86, partnerIsCharging: false,
            partnerLocationLabel: "Đang chia sẻ vị trí", approximateDistanceText: "Cách ~1,2 km",
            partnerLocationUpdatedAt: Date(), latestTouchKind: nil, latestTouchNote: nil, latestTouchAt: nil,
            loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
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
                momentId: nil, mediaKind: nil, senderName: nil, partnerName: nil, caption: nil,
                partnerStatusText: nil, partnerBatteryPercent: nil, partnerIsCharging: nil,
                partnerLocationLabel: nil, approximateDistanceText: nil, partnerLocationUpdatedAt: nil,
                latestTouchKind: nil, latestTouchNote: nil, latestTouchAt: nil,
                loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Chưa nhập URL", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .moment(let meta, let image):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: meta.moment_id, mediaKind: meta.media_kind, senderName: meta.sender_name,
                partnerName: meta.partner_name ?? meta.sender_name ?? localSnap?.partnerNickname,
                caption: meta.caption,
                partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                partnerBatteryPercent: meta.partner_battery_percent ?? localSnap?.partnerBatteryPercent,
                partnerIsCharging: meta.partner_is_charging ?? localSnap?.partnerIsCharging,
                partnerLocationLabel: meta.partner_location_label ?? localSnap?.partnerLocationLabel,
                approximateDistanceText: meta.approximate_distance_text ?? localSnap?.approximateDistanceText,
                partnerLocationUpdatedAt: meta.partner_location_updated_at,
                latestTouchKind: meta.latest_touch_kind ?? localSnap?.latestTouchKind,
                latestTouchNote: meta.latest_touch_note ?? localSnap?.latestTouchNote,
                latestTouchAt: meta.latest_touch_at ?? localSnap?.latestTouchAt,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount,
                dayCounterLabel: meta.day_counter_label ?? localSnap?.dayCounterLabel,
                momentDate: meta.created_at, coupleName: meta.couple_name,
                fallbackNote: nil, thumbnailImage: image, localSnapshot: localSnap
            ))
            let expiryDate = meta.expires_at ?? now.addingTimeInterval(6 * 3600)
            entries.append(UsTwoWidgetEntry(
                date: expiryDate, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, mediaKind: nil, senderName: nil,
                partnerName: meta.partner_name ?? localSnap?.partnerNickname,
                caption: nil,
                partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                partnerBatteryPercent: meta.partner_battery_percent ?? localSnap?.partnerBatteryPercent,
                partnerIsCharging: meta.partner_is_charging ?? localSnap?.partnerIsCharging,
                partnerLocationLabel: meta.partner_location_label ?? localSnap?.partnerLocationLabel,
                approximateDistanceText: meta.approximate_distance_text ?? localSnap?.approximateDistanceText,
                partnerLocationUpdatedAt: meta.partner_location_updated_at,
                latestTouchKind: nil, latestTouchNote: nil, latestTouchAt: nil,
                loveDaysCount: meta.love_days_count ?? localSnap?.loveDaysCount,
                dayCounterLabel: meta.day_counter_label ?? localSnap?.dayCounterLabel, momentDate: nil,
                coupleName: meta.couple_name ?? "UsTwo", fallbackNote: "Chạm để làm mới", thumbnailImage: nil, localSnapshot: nil
            ))
        case .unpaired(let code, let err):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: false, pairingCode: code, errorHint: err,
                momentId: nil, mediaKind: nil, senderName: nil, partnerName: nil, caption: nil,
                partnerStatusText: nil, partnerBatteryPercent: nil, partnerIsCharging: nil,
                partnerLocationLabel: nil, approximateDistanceText: nil, partnerLocationUpdatedAt: nil,
                latestTouchKind: nil, latestTouchNote: nil, latestTouchAt: nil,
                loveDaysCount: nil, dayCounterLabel: nil, momentDate: nil,
                coupleName: "UsTwo", fallbackNote: "Kết nối UsTwo", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .noPhoto(let meta):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, mediaKind: nil, senderName: nil,
                partnerName: meta?.partner_name ?? localSnap?.partnerNickname,
                caption: nil,
                partnerStatusText: meta?.partner_status_text ?? localSnap?.partnerStatusText,
                partnerBatteryPercent: meta?.partner_battery_percent ?? localSnap?.partnerBatteryPercent,
                partnerIsCharging: meta?.partner_is_charging ?? localSnap?.partnerIsCharging,
                partnerLocationLabel: meta?.partner_location_label ?? localSnap?.partnerLocationLabel,
                approximateDistanceText: meta?.approximate_distance_text ?? localSnap?.approximateDistanceText,
                partnerLocationUpdatedAt: meta?.partner_location_updated_at,
                latestTouchKind: meta?.latest_touch_kind ?? localSnap?.latestTouchKind,
                latestTouchNote: meta?.latest_touch_note ?? localSnap?.latestTouchNote,
                latestTouchAt: meta?.latest_touch_at ?? localSnap?.latestTouchAt,
                loveDaysCount: meta?.love_days_count ?? localSnap?.loveDaysCount,
                dayCounterLabel: meta?.day_counter_label ?? localSnap?.dayCounterLabel,
                momentDate: nil, coupleName: meta?.couple_name ?? localSnap?.coupleName ?? "UsTwo",
                fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: localSnap
            ))
        case .discreetFallback(let msg):
            entries.append(UsTwoWidgetEntry(
                date: now, needsServerURL: false, isPaired: true, pairingCode: nil, errorHint: nil,
                momentId: nil, mediaKind: nil, senderName: nil,
                partnerName: localSnap?.partnerNickname,
                caption: nil, partnerStatusText: localSnap?.partnerStatusText,
                partnerBatteryPercent: localSnap?.partnerBatteryPercent,
                partnerIsCharging: localSnap?.partnerIsCharging,
                partnerLocationLabel: localSnap?.partnerLocationLabel,
                approximateDistanceText: localSnap?.approximateDistanceText,
                partnerLocationUpdatedAt: nil,
                latestTouchKind: localSnap?.latestTouchKind,
                latestTouchNote: localSnap?.latestTouchNote,
                latestTouchAt: localSnap?.latestTouchAt,
                loveDaysCount: localSnap?.loveDaysCount,
                dayCounterLabel: localSnap?.dayCounterLabel,
                momentDate: nil, coupleName: localSnap?.coupleName ?? "UsTwo",
                fallbackNote: msg, thumbnailImage: nil, localSnapshot: localSnap
            ))
        }

        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}

// MARK: - Single Unified UsTwo Widget (Partner Status & Location + Latest Moment)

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
        .description("Trạng thái, vị trí người ấy, bộ đếm ngày và khoảnh khắc mới nhất.")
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

    private var resolvedLocationLabel: String? {
        let l = entry.partnerLocationLabel ?? entry.localSnapshot?.partnerLocationLabel
        return (l?.isEmpty == false) ? l : nil
    }

    private var resolvedDistance: String? {
        let d = entry.approximateDistanceText ?? entry.localSnapshot?.approximateDistanceText
        return (d?.isEmpty == false) ? d : nil
    }

    private var resolvedBattery: Int? {
        entry.partnerBatteryPercent ?? entry.localSnapshot?.partnerBatteryPercent
    }

    private var resolvedIsCharging: Bool {
        entry.partnerIsCharging ?? entry.localSnapshot?.partnerIsCharging ?? false
    }

    private var resolvedPartnerName: String {
        let name = entry.partnerName ?? entry.senderName ?? entry.localSnapshot?.partnerNickname ?? entry.coupleName ?? "UsTwo"
        return name.isEmpty ? "UsTwo" : name
    }

    private var resolvedCoupleName: String {
        let name = entry.coupleName ?? entry.localSnapshot?.coupleName ?? "UsTwo"
        return name.isEmpty ? "UsTwo" : name
    }

    private var isVideoMoment: Bool {
        entry.mediaKind == "video"
    }

    private var activeRecentTouch: (kind: String, text: String, symbol: String)? {
        let kind = entry.latestTouchKind ?? entry.localSnapshot?.latestTouchKind
        let at = entry.latestTouchAt ?? entry.localSnapshot?.latestTouchAt
        guard let kind, !kind.isEmpty else { return nil }
        if let at, entry.date.timeIntervalSince(at) > 2 * 3600 {
            return nil
        }
        let desc = ScreenTouchDescriptor.descriptor(for: kind)
        let note = (entry.latestTouchNote ?? entry.localSnapshot?.latestTouchNote)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let text = (note?.isEmpty == false) ? note! : desc.widgetTitle
        return (kind, text, desc.symbolName)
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
                .widgetURL(
                    entry.pairingCode.map { UsTwoDeepLink.pair(purpose: "widgetkit", code: $0).url }
                        ?? UsTwoDeepLink.home.url
                )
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
        VStack(spacing: 7) {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(WidgetPalette.accent)
                Text("UsTwo")
                    .font(.system(size: 13.5, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
            }
            if let code = entry.pairingCode {
                Text("Chạm vào đây để kích hoạt")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WidgetPalette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text("Tự kết nối · Mã \(code)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(WidgetPalette.muted)
                    .lineLimit(1)
                Button(intent: RefreshUsTwoWidgetIntent()) {
                    Text("Cập nhật")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(WidgetPalette.accent)
            } else {
                Text(entry.errorHint ?? "Chạm để kết nối Widget")
                    .font(.system(size: 11))
                    .foregroundStyle(entry.errorHint != nil ? WidgetPalette.accent : WidgetPalette.muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Button(intent: StartWidgetPairingIntent()) {
                    Text("Kích hoạt")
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
                        if isVideoMoment {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("Video")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.56))
                            .clipShape(Capsule())
                        } else if let status = resolvedStatus {
                            Text(status)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.52))
                                .clipShape(Capsule())
                        } else if let loc = resolvedLocationLabel {
                            HStack(spacing: 3) {
                                Image(systemName: "mappin")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text(loc)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .lineLimit(1)
                            }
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
                            Text(resolvedPartnerName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            if let dist = resolvedDistance {
                                Text("· \(dist)")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.86))
                                    .lineLimit(1)
                            } else if let days = resolvedDays {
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
            // No photo yet: warm editorial card with Partner Status, Location & Love Days
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(resolvedPartnerName)
                        .font(.system(size: 13, weight: .semibold, design: .serif))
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

                if let touch = activeRecentTouch {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: touch.symbol)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(WidgetPalette.accent)
                            .padding(.top, 1.5)
                        Text(touch.text)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.99, green: 0.95, blue: 0.87))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(WidgetPalette.accent.opacity(0.28), lineWidth: 0.8)
                    )
                } else if let status = resolvedStatus {
                    Text(status)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WidgetPalette.surfaceMuted)
                        .clipShape(Capsule())
                }

                if let loc = resolvedLocationLabel ?? resolvedDistance {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WidgetPalette.accent)
                        Text(loc)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 0)

                if let days = resolvedDays {
                    Text("\(days) \(resolvedCounterLabel)")
                        .font(.system(size: 11.5, weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                } else {
                    Text(entry.fallbackNote ?? "Chạm để mở")
                        .font(.system(size: 10.5))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(UsTwoDeepLink.home.url)
        }
    }

    // MARK: - Medium (4x2): Partner Status, Location & Days on LEFT + Latest Moment Photo/Video Cover on RIGHT

    private var mediumUnifiedLayout: some View {
        HStack(spacing: 12) {
            // LEFT PANEL: Partner Status, Location, Distance, Battery & Day Counter
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text(resolvedPartnerName)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(1)

                    if let bat = resolvedBattery, bat >= 0 && bat <= 100 {
                        Text("\(bat)%\(resolvedIsCharging ? "⚡" : "")")
                            .font(.system(size: 9.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.muted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(WidgetPalette.surfaceMuted)
                            .clipShape(Capsule())
                    }

                    Spacer(minLength: 2)

                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WidgetPalette.muted)
                    }
                    .buttonStyle(.plain)
                }

                // Recent Partner Screen Touch / NoteIt Sticky Card (takes spotlight for 2h when fresh!)
                if let touch = activeRecentTouch {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: touch.symbol)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WidgetPalette.accent)
                            .padding(.top, 1.5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(touch.text)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(WidgetPalette.ink)
                                .lineLimit(2)
                            if let status = resolvedStatus {
                                Text(status)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(WidgetPalette.muted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.99, green: 0.95, blue: 0.87))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(WidgetPalette.accent.opacity(0.28), lineWidth: 0.8)
                    )
                } else {
                    // Live Partner Status Pill
                    HStack(spacing: 5) {
                        Circle()
                            .fill(resolvedStatus != nil ? WidgetPalette.accent : WidgetPalette.muted.opacity(0.5))
                            .frame(width: 6, height: 6)
                        Text(resolvedStatus ?? "Chưa đặt trạng thái")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(resolvedStatus != nil ? WidgetPalette.ink : WidgetPalette.muted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(WidgetPalette.surfaceMuted)
                    .clipShape(Capsule())
                }

                // Live Partner Location & Distance
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WidgetPalette.accent)
                            .padding(.top, 1)
                        Text(resolvedLocationLabel ?? "Chưa chia sẻ vị trí")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(resolvedLocationLabel != nil ? WidgetPalette.ink : WidgetPalette.muted)
                            .lineLimit(2)
                    }
                    if let dist = resolvedDistance {
                        Text(dist)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WidgetPalette.muted)
                            .padding(.leading, 15)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)

                // Footer: Day Counter
                if let days = resolvedDays {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(WidgetPalette.accent)
                        Text("\(days) \(resolvedCounterLabel)")
                            .font(.system(size: 11.5, weight: .semibold, design: .serif))
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                } else {
                    Text(resolvedCoupleName)
                        .font(.system(size: 11, weight: .medium, design: .serif))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // RIGHT PANEL: Latest Moment Photo or Video Poster (Tap to open & play inside app)
            ZStack {
                if let img = entry.thumbnailImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 132, height: 132)
                        .clipped()

                    LinearGradient(
                        colors: [Color.black.opacity(isVideoMoment ? 0.25 : 0.0), Color.clear, Color.black.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        if isVideoMoment {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("Video")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.58))
                            .clipShape(Capsule())
                            .padding(8)
                        }

                        Spacer()

                        if let caption = entry.caption, !caption.isEmpty {
                            Text(caption)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 7)
                        } else if isVideoMoment {
                            Text("Chạm để phát")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 8)
                                .padding(.bottom, 7)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    WidgetPalette.surfaceMuted
                    VStack(spacing: 5) {
                        Image(systemName: isVideoMoment ? "play.circle.fill" : "heart.fill")
                            .font(.title3)
                            .foregroundStyle(WidgetPalette.accent.opacity(0.85))
                        Text(isVideoMoment ? "Chạm để phát video" : "Chưa có ảnh mới")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WidgetPalette.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                }
            }
            .frame(width: 132, height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(
            activeRecentTouch.map { UsTwoDeepLink.touch(kind: $0.kind).url }
                ?? entry.momentId.map { UsTwoDeepLink.moment(id: $0).url }
                ?? UsTwoDeepLink.home.url
        )
    }
}

@main
struct UsTwoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        MomentPhotoWidget()
    }
}
