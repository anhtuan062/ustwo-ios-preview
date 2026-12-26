import AppIntents
import Foundation
import Security
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Extension-Local Keychain (works WITHOUT App Groups on SideStore Full builds! Section 5.5.2)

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

// MARK: - App Intents for Interactive Widget Pairing & Manual Refresh (iOS 17+/18)

struct RefreshUsTwoWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Làm mới Widget UsTwo"
    static var description = IntentDescription("Kiểm tra ghép đôi hoặc tải lại khoảnh khắc mới nhất.")

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: "UsTwoMomentWidget")
        return .result()
    }
}

struct StartWidgetPairingIntent: AppIntent {
    static var title: LocalizedStringResource = "Tạo mã ghép Widget UsTwo"
    static var description = IntentDescription("Tạo mã xác nhận 6 ký tự dùng một lần để duyệt trong ứng dụng UsTwo.")

    func perform() async throws -> some IntentResult {
        await WidgetHTTPSClient.startPairingIfNeeded(forceNew: true)
        WidgetCenter.shared.reloadTimelines(ofKind: "UsTwoMomentWidget")
        return .result()
    }
}

// MARK: - Direct HTTPS Client for WidgetKit (NO App Groups or APNs required)

private struct WidgetLatestResponse: Decodable {
    let moment_id: UUID
    let version: String
    let sender_name: String
    let caption: String?
    let created_at: Date
    let expires_at: Date
    let thumbnail_path: String
    let deep_link: String
    let couple_name: String?
}

private enum WidgetFetchOutcome {
    case unpaired(shortCode: String?)
    case noPhoto(coupleName: String?)
    case moment(WidgetLatestResponse, UIImage?)
    case discreetFallback(message: String)
}

private enum WidgetHTTPSClient {
    static var baseWidgetAPIURL: URL? {
        guard let raw = Bundle.main.infoDictionary?["USTWO_SUPABASE_URL"] as? String,
              !raw.isEmpty, !raw.contains("YOUR-"),
              let base = URL(string: raw) else { return nil }
        return base.appendingPathComponent("functions/v1/widget-api")
    }

    static func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }

    static func startPairingIfNeeded(forceNew: Bool = false) async -> String? {
        if !forceNew, let existingCode = ExtensionKeychain.get("short_code"),
           ExtensionKeychain.get("pairing_id") != nil,
           ExtensionKeychain.get("client_secret") != nil {
            return existingCode
        }
        guard let base = baseWidgetAPIURL else { return nil }
        var req = URLRequest(url: base.appendingPathComponent("pair/start"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = ["purpose": "widgetkit", "device_label": "iPhone WidgetKit"]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        struct StartRes: Decodable { let pairing_id: String; let short_code: String; let client_secret: String }
        guard let (data, resp) = try? await makeSession().data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let parsed = try? JSONDecoder().decode(StartRes.self, from: data) else {
            return nil
        }
        ExtensionKeychain.set(parsed.pairing_id, for: "pairing_id")
        ExtensionKeychain.set(parsed.client_secret, for: "client_secret")
        ExtensionKeychain.set(parsed.short_code, for: "short_code")
        return parsed.short_code
    }

    static func tryClaimIfPending() async -> String? {
        guard let base = baseWidgetAPIURL,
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
            return parsed.access_token
        }
        if http.statusCode == 410 || http.statusCode == 403 {
            ExtensionKeychain.delete("short_code")
            ExtensionKeychain.delete("pairing_id")
            ExtensionKeychain.delete("client_secret")
        }
        return nil
    }

    static func fetchLatest() async -> WidgetFetchOutcome {
        var token = ExtensionKeychain.get("grant_token")
        if token == nil {
            token = await tryClaimIfPending()
        }
        guard let accessToken = token else {
            let code = ExtensionKeychain.get("short_code")
            return .unpaired(shortCode: code)
        }
        guard let base = baseWidgetAPIURL else {
            return .discreetFallback(message: "Chưa cấu hình máy chủ")
        }

        var req = URLRequest(url: base.appendingPathComponent("latest"))
        req.httpMethod = "GET"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let etag = ExtensionKeychain.get("last_etag") {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        guard let (data, resp) = try? await makeSession().data(for: req),
              let http = resp as? HTTPURLResponse else {
            return .discreetFallback(message: "Ngoại tuyến")
        }

        switch http.statusCode {
        case 200:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let parsed = try? decoder.decode(WidgetLatestResponse.self, from: data) else {
                return .discreetFallback(message: "Dữ liệu không hợp lệ")
            }
            ExtensionKeychain.set(parsed.version, for: "last_etag")
            let img = await fetchThumbnail(base: base, path: parsed.thumbnail_path, token: accessToken)
            return .moment(parsed, img)
        case 204:
            return .noPhoto(coupleName: "UsTwo")
        case 401, 403:
            ExtensionKeychain.clearPairing()
            return .unpaired(shortCode: nil)
        case 429:
            return .discreetFallback(message: "Đang chờ làm mới")
        default:
            return .discreetFallback(message: "Chạm để mở UsTwo")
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

// MARK: - Timeline Provider

struct UsTwoWidgetEntry: TimelineEntry {
    let date: Date
    let isPaired: Bool
    let pairingCode: String?
    let momentId: UUID?
    let senderName: String?
    let caption: String?
    let momentDate: Date?
    let coupleName: String?
    let fallbackNote: String?
    let thumbnailImage: UIImage?
    let localSnapshot: WidgetSnapshot?
}

struct UsTwoSnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(
            date: Date(), isPaired: true, pairingCode: nil, momentId: nil, senderName: "UsTwo",
            caption: "Khoảnh khắc của hai bạn", momentDate: nil, coupleName: "UsTwo",
            fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (UsTwoWidgetEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsTwoWidgetEntry>) -> Void) {
        Task {
            let now = Date()
            let outcome = await WidgetHTTPSClient.fetchLatest()
            let optionalGroupStore = (Bundle.main.infoDictionary?["USTWO_APP_GROUP_ID"] as? String)
                .map { WidgetSnapshotStore(appGroupIdentifier: $0) }
            let localSnap = optionalGroupStore?.load(now: now)

            var entries: [UsTwoWidgetEntry] = []
            switch outcome {
            case .moment(let meta, let image):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: true, pairingCode: nil, momentId: meta.moment_id,
                    senderName: meta.sender_name, caption: meta.caption, momentDate: meta.created_at,
                    coupleName: meta.couple_name, fallbackNote: nil, thumbnailImage: image, localSnapshot: localSnap
                ))
                // Schedule discreet expiry entry automatically when cache expires (Section 5.5.2)
                entries.append(UsTwoWidgetEntry(
                    date: meta.expires_at, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, momentDate: nil, coupleName: meta.couple_name,
                    fallbackNote: "Chạm để làm mới", thumbnailImage: nil, localSnapshot: nil
                ))
            case .unpaired(let code):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: false, pairingCode: code, momentId: nil,
                    senderName: nil, caption: nil, momentDate: nil, coupleName: localSnap?.coupleName ?? "UsTwo",
                    fallbackNote: "Cần kết nối với UsTwo", thumbnailImage: nil, localSnapshot: localSnap
                ))
            case .noPhoto(let name):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, momentDate: nil, coupleName: name,
                    fallbackNote: "Chưa có khoảnh khắc được chia sẻ", thumbnailImage: nil, localSnapshot: localSnap
                ))
            case .discreetFallback(let msg):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, momentDate: nil, coupleName: localSnap?.coupleName ?? "UsTwo",
                    fallbackNote: msg, thumbnailImage: nil, localSnapshot: localSnap
                ))
            }

            let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
            completion(Timeline(entries: entries, policy: .after(nextRefresh)))
        }
    }
}

// MARK: - 1. Main Moment Photo Widget (Small / Medium, Direct HTTPS + SideStore-ready)

struct MomentPhotoWidget: Widget {
    let kind: String = "UsTwoMomentWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
            MomentWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(red: 0.98, green: 0.965, blue: 0.945)
                }
        }
        .configurationDisplayName("Khoảnh khắc UsTwo")
        .description("Tự tải ảnh khoảnh khắc mới nhất qua HTTPS khi cả hai cho phép (hỗ trợ SideStore không cần App Groups).")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MomentWidgetView: View {
    let entry: UsTwoWidgetEntry

    var body: some View {
        if !entry.isPaired {
            VStack(spacing: 6) {
                Image(systemName: "link.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color(red: 0.788, green: 0.478, blue: 0.494))
                if let code = entry.pairingCode {
                    Text("Mã: \(code)")
                        .font(.headline.monospaced())
                    Text("Nhập mã trong UsTwo → Widget")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Text("Đã duyệt • Tải ảnh")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.788, green: 0.478, blue: 0.494))
                } else {
                    Text("Kết nối UsTwo")
                        .font(.caption.weight(.semibold))
                    Button(intent: StartWidgetPairingIntent()) {
                        Text("Lấy mã kết nối")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.788, green: 0.478, blue: 0.494))
                }
            }
            .widgetURL(UsTwoDeepLink.home.url)
        } else if let momentId = entry.momentId {
            ZStack(alignment: .bottomLeading) {
                if let img = entry.thumbnailImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(red: 0.94, green: 0.90, blue: 0.88)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        if let sender = entry.senderName {
                            Text(sender).font(.caption2.weight(.bold)).foregroundStyle(.white)
                        }
                        Spacer()
                        Button(intent: RefreshUsTwoWidgetIntent()) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2)
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    if let caption = entry.caption, !caption.isEmpty {
                        Text(caption).font(.caption2).foregroundStyle(.white.opacity(0.95)).lineLimit(1)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0.0), .black.opacity(0.68)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .widgetURL(UsTwoDeepLink.moment(id: momentId).url)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "heart.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color(red: 0.788, green: 0.478, blue: 0.494))
                Text(entry.coupleName ?? "UsTwo")
                    .font(.caption.weight(.semibold))
                Text(entry.fallbackNote ?? "Chạm để mở")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(intent: RefreshUsTwoWidgetIntent()) {
                    Label("Làm mới", systemImage: "arrow.clockwise")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
            }
            .widgetURL(UsTwoDeepLink.home.url)
        }
    }
}

// MARK: - 2. V1.3 Supplementary Widgets (Counter/Status & Virtual Pet)

struct CoupleCounterAndStatusWidget: Widget {
    let kind: String = "UsTwoStatusCounterWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Color(red: 0.788, green: 0.478, blue: 0.494))
                    Text(entry.coupleName ?? "UsTwo")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                if let days = entry.localSnapshot?.loveDaysCount {
                    Text("\(days) ngày").font(.title2.weight(.bold))
                } else {
                    Text("Bên nhau").font(.headline)
                }
                if let status = entry.localSnapshot?.partnerStatusText {
                    Text("\(entry.localSnapshot?.partnerMoodEmoji ?? "") \(status)")
                        .font(.caption2).lineLimit(1)
                }
                HStack(spacing: 8) {
                    if let dist = entry.localSnapshot?.approximateDistanceText {
                        Label(dist, systemImage: "location").font(.caption2)
                    }
                    if let bat = entry.localSnapshot?.partnerBatteryPercent {
                        Label("\(bat)%", systemImage: "battery.75").font(.caption2)
                    }
                }
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(UsTwoDeepLink.home.url)
            .containerBackground(for: .widget) {
                Color(red: 0.98, green: 0.965, blue: 0.945)
            }
        }
        .configurationDisplayName("Đếm ngày & Trạng thái")
        .description("Đếm số ngày yêu, trạng thái, khoảng cách gần đúng và pin nếu được chia sẻ.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct VirtualPetWidget: Widget {
    let kind: String = "UsTwoPetWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
            VStack(spacing: 6) {
                Image(systemName: "pawprint.circle.fill")
                    .font(.title)
                    .foregroundStyle(Color(red: 0.788, green: 0.478, blue: 0.494))
                Text(entry.localSnapshot?.petName ?? "Thú cưng UsTwo")
                    .font(.caption.weight(.semibold))
                if let stage = entry.localSnapshot?.petStage {
                    Text("Giai đoạn \(stage)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .widgetURL(UsTwoDeepLink.pet.url)
            .containerBackground(for: .widget) {
                Color(red: 0.98, green: 0.965, blue: 0.945)
            }
        }
        .configurationDisplayName("Thú cưng UsTwo")
        .description("Xem nhanh bé thú cưng chung và mở ứng dụng để chăm sóc.")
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
