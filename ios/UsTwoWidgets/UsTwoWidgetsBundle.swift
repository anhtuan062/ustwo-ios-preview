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

// MARK: - Extension-Local Keychain (works WITHOUT App Groups on SideStore Full builds)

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
    let partner_status_text: String?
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
            return .discreetFallback(message: "Chạm để mở")
        }

        var req = URLRequest(url: base.appendingPathComponent("latest"))
        req.httpMethod = "GET"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let etag = ExtensionKeychain.get("last_etag") {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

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

// MARK: - Timeline Provider

struct UsTwoWidgetEntry: TimelineEntry {
    let date: Date
    let isPaired: Bool
    let pairingCode: String?
    let momentId: UUID?
    let senderName: String?
    let caption: String?
    let partnerStatusText: String?
    let momentDate: Date?
    let coupleName: String?
    let fallbackNote: String?
    let thumbnailImage: UIImage?
    let localSnapshot: WidgetSnapshot?
}

struct UsTwoSnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(
            date: Date(), isPaired: true, pairingCode: nil, momentId: nil, senderName: nil,
            caption: nil, partnerStatusText: nil, momentDate: nil, coupleName: "UsTwo",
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
                    senderName: meta.sender_name, caption: meta.caption,
                    partnerStatusText: meta.partner_status_text ?? localSnap?.partnerStatusText,
                    momentDate: meta.created_at, coupleName: meta.couple_name,
                    fallbackNote: nil, thumbnailImage: image, localSnapshot: localSnap
                ))
                // Schedule discreet expiry entry automatically when cache expires
                entries.append(UsTwoWidgetEntry(
                    date: meta.expires_at, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, partnerStatusText: nil, momentDate: nil, coupleName: "UsTwo",
                    fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: nil
                ))
            case .unpaired(let code):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: false, pairingCode: code, momentId: nil,
                    senderName: nil, caption: nil, partnerStatusText: nil, momentDate: nil, coupleName: "UsTwo",
                    fallbackNote: "Kết nối UsTwo", thumbnailImage: nil, localSnapshot: localSnap
                ))
            case .noPhoto:
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, partnerStatusText: localSnap?.partnerStatusText,
                    momentDate: nil, coupleName: "UsTwo",
                    fallbackNote: "Chạm để mở", thumbnailImage: nil, localSnapshot: localSnap
                ))
            case .discreetFallback(let msg):
                entries.append(UsTwoWidgetEntry(
                    date: now, isPaired: true, pairingCode: nil, momentId: nil,
                    senderName: nil, caption: nil, partnerStatusText: localSnap?.partnerStatusText,
                    momentDate: nil, coupleName: "UsTwo",
                    fallbackNote: msg, thumbnailImage: nil, localSnapshot: localSnap
                ))
            }

            let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
            completion(Timeline(entries: entries, policy: .after(nextRefresh)))
        }
    }
}

// MARK: - 1. Main Moment Photo Widget (U53 — Photo-first, Clean Pairing Card, Discreet Privacy State)

struct MomentPhotoWidget: Widget {
    let kind: String = "UsTwoMomentWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
            MomentWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPalette.canvas
                }
        }
        .configurationDisplayName("Ảnh UsTwo")
        .description("Hiển thị ảnh khoảnh khắc mới nhất khi cả hai cho phép.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MomentWidgetView: View {
    let entry: UsTwoWidgetEntry

    var body: some View {
        if !entry.isPaired {
            VStack(spacing: 6) {
                Text("UsTwo")
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                if let code = entry.pairingCode {
                    Text(code)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetPalette.ink)
                        .tracking(2)
                    Text("Hết hạn sau 5 phút")
                        .font(.system(size: 10))
                        .foregroundStyle(WidgetPalette.muted)
                    Button(intent: RefreshUsTwoWidgetIntent()) {
                        Text("Đã duyệt")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WidgetPalette.accent)
                } else {
                    Text("Ghép widget với UsTwo")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.muted)
                        .multilineTextAlignment(.center)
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
                    // Partner live status badge at top-left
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
            // Strictly discreet fallback — zero personal names or captions leaked
            VStack(spacing: 6) {
                Text("UsTwo")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                Text(entry.fallbackNote ?? "Chạm để mở")
                    .font(.caption2)
                    .foregroundStyle(WidgetPalette.muted)
                    .multilineTextAlignment(.center)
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

// MARK: - 2. Counter & Status Widget (Single-Line Editorial)

struct CoupleCounterAndStatusWidget: Widget {
    let kind: String = "UsTwoStatusCounterWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
            let isDiscreet = entry.localSnapshot?.isDiscreetMode ?? true
            VStack(alignment: .leading, spacing: 6) {
                Text(isDiscreet ? "UsTwo" : (entry.localSnapshot?.coupleName ?? "UsTwo"))
                    .font(.system(size: 13, weight: .semibold, design: .serif))
                    .foregroundStyle(WidgetPalette.accent)
                    .lineLimit(1)

                if let days = entry.localSnapshot?.loveDaysCount, !isDiscreet {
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
        .configurationDisplayName("Đếm ngày UsTwo")
        .description("Hiển thị số ngày bên nhau và trạng thái nếu được chia sẻ.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - 3. Virtual Pet Widget

struct VirtualPetWidget: Widget {
    let kind: String = "UsTwoPetWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsTwoSnapshotProvider()) { entry in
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
