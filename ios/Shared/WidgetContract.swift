import Foundation

public enum WidgetContract {
    public static let kind = "UsTwoMomentWidget"
    public static let apiPath = "/functions/v1/widget-api"

    public static func endpoint(_ input: String?) -> URL? {
        guard let raw = input?.trimmingCharacters(in: .whitespacesAndNewlines),
              let parts = URLComponents(string: raw), parts.scheme?.lowercased() == "https",
              let host = parts.host?.lowercased(), host.contains("."), !host.hasSuffix("."),
              !host.hasPrefix("127."), host != "0.0.0.0",
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-" &&
                      label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              !raw.contains("%"), !raw.contains("\\"), !raw.uppercased().contains("YOUR-"),
              (1...65535).contains(parts.port ?? 443) else { return nil }
        let path = parts.percentEncodedPath.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        guard path.isEmpty || path == apiPath else { return nil }
        var normalized = URLComponents()
        normalized.scheme = "https"
        normalized.host = host
        normalized.port = parts.port == 443 ? nil : parts.port
        normalized.path = apiPath
        return normalized.url
    }

    public static func isPairingCode(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (65...90).contains($0) || (48...57).contains($0) }
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid widget timestamp"))
        }
        return decoder
    }
}

public struct WidgetVisibility: Codable, Equatable, Sendable {
    public var photos: Bool = true
    public var caption: Bool = true
    public var location: Bool = true
    public var distance: Bool = true

    public init(photos: Bool = true, caption: Bool = true, location: Bool = true, distance: Bool = true) {
        self.photos = photos
        self.caption = caption
        self.location = location
        self.distance = distance
    }
}

struct WidgetLatestResponse: Decodable, Sendable {
    let moment_id: UUID?
    let media_kind: String?
    let sender_name: String?
    let partner_name: String?
    let caption: String?
    let additional_unseen_count: Int?
    let partner_location_label: String?
    let partner_location_updated_at: Date?
    let location_state: String?
    let location_stale_at: Date?
    let location_expires_at: Date?
    let approximate_distance_text: String?
    let distance_expires_at: Date?
    let love_days_count: Int?
    let day_counter_label: String?
    let day_counter_rollover_at: Date?
    let couple_name: String?
    let timezone: String?
    let expires_at: Date?
    let grant_expires_at: Date?
    let thumbnail_path: String?

    var safeThumbnailRoute: String? {
        guard let id = moment_id?.uuidString.lowercased(), thumbnail_path?.lowercased() == "/thumb/\(id)" else { return nil }
        return "thumb/\(id)"
    }

    var privacyDeadline: Date? {
        guard let expires_at else { return nil }
        return min(expires_at, grant_expires_at ?? expires_at)
    }

    var transitions: [Date] {
        [privacyDeadline, location_stale_at, location_expires_at, distance_expires_at, day_counter_rollover_at, grant_expires_at].compactMap { $0 }
    }

    func presentation(at date: Date, visibility: WidgetVisibility) -> WidgetPresentation? {
        guard let deadline = privacyDeadline, date < deadline else { return nil }
        let locationActive = visibility.location && location_expires_at.map { date < $0 } == true
        let stale = location_state == "stale" || location_stale_at.map { date >= $0 } == true
        let locating = visibility.location && location_state == "waiting"
        let distanceActive = locationActive && !stale && visibility.distance && distance_expires_at.map { date < $0 } == true
        var updateText: String?
        if locationActive, stale, let updated = partner_location_updated_at {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "vi_VN")
            formatter.timeZone = timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh")
            formatter.dateFormat = "HH:mm"
            updateText = "Cập nhật \(formatter.string(from: updated))"
        }
        var counter = couple_name
        if let days = love_days_count, days >= 1, let label = day_counter_label, !label.isEmpty {
            let rollsOver = day_counter_rollover_at.map { date >= $0 } == true
            counter = "\(days + (rollsOver ? 1 : 0)) \(label)"
        }
        let count = additional_unseen_count ?? 0
        return WidgetPresentation(
            momentID: moment_id, isVideo: media_kind == "video", name: sender_name ?? partner_name,
            caption: visibility.caption ? caption : nil, badge: moment_id != nil && count > 0 ? (count > 99 ? "99+" : "+\(count)") : nil,
            location: locationActive ? (partner_location_label ?? "Vị trí của người ấy") : (locating ? "Chưa cập nhật vị trí" : nil),
            locationDetail: updateText ?? (distanceActive ? approximate_distance_text : nil), hasMapLink: locationActive,
            counter: counter
        )
    }
}

struct WidgetPresentation: Equatable, Sendable {
    var momentID: UUID? = nil
    var isVideo = false
    var name: String? = nil
    var caption: String? = nil
    var badge: String? = nil
    var location: String? = nil
    var locationDetail: String? = nil
    var hasMapLink = false
    var counter: String? = nil
}
