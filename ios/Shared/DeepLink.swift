import Foundation

/// Safe deep link routes from Widgets and Notifications.
/// All routes MUST pass authentication + AppLock + server/local permission re-validation before displaying content (AC08).
public enum UsTwoDeepLink: Equatable, Sendable {
    case home
    case moment(id: UUID)
    case notificationMoment(id: UUID)
    case chat(messageId: UUID?)
    case map
    case capture
    case touch(kind: String)
    case letter(id: UUID)
    case dailyQuestion
    case pet
    case widgetSettings
    case notifySettings
    case fun
    case calendar(eventId: UUID?)
    case pair(purpose: String, code: String)

    public var url: URL {
        switch self {
        case .home:
            return URL(string: "ustwo://home")!
        case .moment(let id):
            return URL(string: "ustwo://moment/\(id.uuidString.lowercased())")!
        case .notificationMoment(let id):
            return URL(string: "ustwo://moment/\(id.uuidString.lowercased())?source=notification")!
        case .chat(let messageId):
            if let messageId {
                return URL(string: "ustwo://chat?messageId=\(messageId.uuidString.lowercased())")!
            }
            return URL(string: "ustwo://chat")!
        case .map:
            return URL(string: "ustwo://map")!
        case .capture:
            return URL(string: "ustwo://capture")!
        case .touch(let kind):
            return URL(string: "ustwo://touch/\(kind)")!
        case .letter(let id):
            return URL(string: "ustwo://letter/\(id.uuidString.lowercased())")!
        case .dailyQuestion:
            return URL(string: "ustwo://daily-question")!
        case .pet:
            return URL(string: "ustwo://pet")!
        case .widgetSettings:
            return URL(string: "ustwo://widget-settings")!
        case .notifySettings:
            return URL(string: "ustwo://notify-settings")!
        case .fun:
            return URL(string: "ustwo://fun")!
        case .calendar(let id):
            if let id { return URL(string: "ustwo://calendar/\(id.uuidString.lowercased())")! }
            return URL(string: "ustwo://calendar")!
        case .pair(let purpose, let code):
            var components = URLComponents()
            components.scheme = "ustwo"
            components.host = "pair"
            components.queryItems = [.init(name: "purpose", value: purpose), .init(name: "code", value: code.uppercased())]
            return components.url ?? UsTwoDeepLink.widgetSettings.url
        }
    }

    /// Strict parser: rejects unknown schemes, unknown hosts, or malformed UUIDs by returning nil (caller routes safely to Home).
    public static func parse(_ url: URL) -> UsTwoDeepLink? {
        guard url.scheme?.lowercased() == "ustwo", url.user == nil, url.password == nil, url.port == nil, url.fragment == nil,
              let host = url.host?.lowercased() else {
            return nil
        }
        let pathParts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "home":
            return pathParts.isEmpty && url.query == nil ? .home : nil
        case "moment":
            guard pathParts.count == 1, let raw = pathParts.first, let id = UUID(uuidString: raw) else { return nil }
            if url.query == nil { return .moment(id: id) }
            guard URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [.init(name: "source", value: "notification")] else { return nil }
            return .notificationMoment(id: id)
        case "chat":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let items = comps?.queryItems ?? []
            if items.isEmpty { return .chat(messageId: nil) }
            guard items.count == 1, items[0].name == "messageId",
                  let raw = items[0].value, let id = UUID(uuidString: raw) else { return nil }
            return .chat(messageId: id)
        case "map":
            return pathParts.isEmpty && url.query == nil ? .map : nil
        case "capture":
            return pathParts.isEmpty && url.query == nil ? .capture : nil
        case "touch":
            guard pathParts.count == 1, url.query == nil, let kind = pathParts.first, !kind.isEmpty else { return nil }
            return .touch(kind: kind)
        case "letter":
            guard url.query == nil, pathParts.count == 1, let raw = pathParts.first,
                  let id = UUID(uuidString: raw) else { return nil }
            return .letter(id: id)
        case "daily-question":
            return pathParts.isEmpty && url.query == nil ? .dailyQuestion : nil
        case "pet":
            return pathParts.isEmpty && url.query == nil ? .pet : nil
        case "widget-settings":
            return pathParts.isEmpty && url.query == nil ? .widgetSettings : nil
        case "notify-settings":
            return pathParts.isEmpty && url.query == nil ? .notifySettings : nil
        case "fun":
            return pathParts.isEmpty && url.query == nil ? .fun : nil
        case "calendar":
            if pathParts.isEmpty && url.query == nil { return .calendar(eventId: nil) }
            guard url.query == nil, pathParts.count == 1, let part = pathParts.first, let id = UUID(uuidString: part) else { return nil }
            return .calendar(eventId: id)
        case "pair":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            guard pathParts.isEmpty, let items = comps?.queryItems, items.count == 2,
                  let purpose = items.first(where: { $0.name == "purpose" })?.value?.lowercased(),
                  let rawCode = items.first(where: { $0.name == "code" })?.value,
                  rawCode.utf8.count == 6, rawCode.utf8.allSatisfy({ $0 < 128 }),
                  ["widgetkit", "scriptable", "notify"].contains(purpose), WidgetContract.isPairingCode(rawCode.uppercased()) else { return nil }
            return .pair(purpose: purpose, code: rawCode.uppercased())
        default:
            return nil
        }
    }
}
