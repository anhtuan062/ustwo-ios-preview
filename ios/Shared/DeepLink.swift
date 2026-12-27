import Foundation

/// Safe deep link routes from Widgets and Notifications.
/// All routes MUST pass authentication + AppLock + server/local permission re-validation before displaying content (AC08).
public enum UsTwoDeepLink: Equatable, Sendable {
    case home
    case moment(id: UUID)
    case chat(messageId: UUID?)
    case map
    case capture
    case touch(kind: String)
    case letter(id: UUID)
    case dailyQuestion
    case pet
    case widgetSettings
    case pair(purpose: String, code: String)

    public var url: URL {
        switch self {
        case .home:
            return URL(string: "ustwo://home")!
        case .moment(let id):
            return URL(string: "ustwo://moment/\(id.uuidString.lowercased())")!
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
        case .pair(let purpose, let code):
            return URL(string: "ustwo://pair?purpose=\(purpose)&code=\(code.uppercased())")!
        }
    }

    /// Strict parser: rejects unknown schemes, unknown hosts, or malformed UUIDs by returning nil (caller routes safely to Home).
    public static func parse(_ url: URL) -> UsTwoDeepLink? {
        guard url.scheme?.lowercased() == "ustwo",
              let host = url.host?.lowercased() else {
            return nil
        }
        let pathParts = url.pathComponents.filter { $0 != "/" }
        switch host {
        case "home":
            return .home
        case "moment":
            guard let raw = pathParts.first, let id = UUID(uuidString: raw) else { return nil }
            return .moment(id: id)
        case "chat":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let raw = comps?.queryItems?.first(where: { $0.name == "messageId" })?.value {
                guard let id = UUID(uuidString: raw) else { return nil }
                return .chat(messageId: id)
            }
            return .chat(messageId: nil)
        case "map":
            return .map
        case "capture":
            return .capture
        case "touch":
            guard let kind = pathParts.first, !kind.isEmpty else { return nil }
            return .touch(kind: kind)
        case "letter":
            guard let raw = pathParts.first, let id = UUID(uuidString: raw) else { return nil }
            return .letter(id: id)
        case "daily-question":
            return .dailyQuestion
        case "pet":
            return .pet
        case "widget-settings":
            return .widgetSettings
        case "pair":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let purpose = (comps?.queryItems?.first(where: { $0.name == "purpose" })?.value ?? "widgetkit").lowercased()
            let code = (comps?.queryItems?.first(where: { $0.name == "code" })?.value ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            guard ["widgetkit", "scriptable", "notify"].contains(purpose),
                  code.count == 6,
                  code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
                return nil
            }
            return .pair(purpose: purpose, code: code)
        default:
            return nil
        }
    }
}
