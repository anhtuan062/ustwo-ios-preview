import Foundation

struct NotifyPreferences: Codable, Equatable, Sendable {
    var preferredChannel = "web_push"
    var webPushEnabled = true
    var notifyMessages = true
    var notifyMoments = true
    var notifyLetters = true
    var notifyPlaces = true
    var notifyMilestones = true
    var notifyFun = true
    var notifyPreview = false
    var quietEnabled = false
    var quietStart = "22:00"
    var quietEnd = "07:00"
    var timezone = "Asia/Ho_Chi_Minh"
}

enum NotifySetting: Encodable, Sendable {
    case enabled(Bool)
    case text(String)

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .enabled(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        }
    }
}

struct NotifyDeviceStatus: Decodable, Sendable {
    let id: UUID
    let registered: Bool
}

protocol NotifySettingsGateway: Sendable {
    func notifyPreferences(update: [String: NotifySetting]?) async throws -> NotifyPreferences
    func notifyDeviceStatus() async throws -> [NotifyDeviceStatus]
}
