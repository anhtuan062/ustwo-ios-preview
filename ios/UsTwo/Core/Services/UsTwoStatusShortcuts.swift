import AppIntents
import Foundation

public extension Notification.Name {
    static let usTwoShortcutStatusRequested = Notification.Name("ustwo.shortcut.status.requested")
}

@MainActor
public final class UsTwoShortcutBridge {
    public static let shared = UsTwoShortcutBridge()
    public var onApplyStatus: ((StatusPreset, String?) async -> Void)?
    private init() {}
}

/// iOS 18 Shortcuts / Automation enum for 1-tap or Focus-driven UsTwo status updates.
public enum UsTwoShortcutStatusOption: String, AppEnum, Sendable {
    case free
    case sleeping
    case studying
    case working
    case busy
    case headingHome
    case commuting

    public static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Trạng thái UsTwo")

    public static var caseDisplayRepresentations: [UsTwoShortcutStatusOption: DisplayRepresentation] = [
        .free: DisplayRepresentation(title: "Đang rảnh"),
        .sleeping: DisplayRepresentation(title: "Đang ngủ"),
        .studying: DisplayRepresentation(title: "Đang học"),
        .working: DisplayRepresentation(title: "Đang làm"),
        .busy: DisplayRepresentation(title: "Đang bận"),
        .headingHome: DisplayRepresentation(title: "Đang về"),
        .commuting: DisplayRepresentation(title: "Đang đi")
    ]

    public var mappedStatus: (preset: StatusPreset, customText: String?) {
        switch self {
        case .free: return (.free, nil)
        case .sleeping: return (.sleeping, nil)
        case .studying: return (.studying, nil)
        case .working: return (.custom, "Đang làm")
        case .busy: return (.busy, nil)
        case .headingHome: return (.headingHome, nil)
        case .commuting: return (.custom, "Đang đi")
        }
    }

    public var displayLabelVi: String {
        switch self {
        case .free: return "Đang rảnh"
        case .sleeping: return "Đang ngủ"
        case .studying: return "Đang học"
        case .working: return "Đang làm"
        case .busy: return "Đang bận"
        case .headingHome: return "Đang về"
        case .commuting: return "Đang đi"
        }
    }
}

/// Exposed to Apple Shortcuts & iOS Personal Automations (e.g. Sleep Focus ON -> Đang ngủ, Alarm Stopped -> Đang rảnh).
/// Runs completely free on any iPhone without paid Apple Developer entitlements.
public struct SetUsTwoStatusIntent: AppIntent {
    public static var title: LocalizedStringResource = "Đặt trạng thái UsTwo"
    public static var description = IntentDescription("Tự động đổi trạng thái trên UsTwo khi bật Chế độ Ngủ, tắt báo thức hoặc đổi Chế độ Tập trung.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Trạng thái")
    public var status: UsTwoShortcutStatusOption

    public init() {
        self.status = .free
    }

    public init(status: UsTwoShortcutStatusOption) {
        self.status = status
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let mapped = status.mappedStatus
        let payload: [String: String] = [
            "preset": mapped.preset.rawValue,
            "customText": mapped.customText ?? "",
            "requestedAt": String(Date().timeIntervalSince1970)
        ]
        UserDefaults.standard.set(payload, forKey: "ustwo.pending_shortcut_status")
        if let apply = UsTwoShortcutBridge.shared.onApplyStatus {
            await apply(mapped.preset, mapped.customText)
            UserDefaults.standard.removeObject(forKey: "ustwo.pending_shortcut_status")
        } else {
            NotificationCenter.default.post(name: .usTwoShortcutStatusRequested, object: nil, userInfo: payload)
        }
        return .result(dialog: "Đã đặt trạng thái UsTwo thành \(status.displayLabelVi).")
    }
}

@available(iOS 17.0, *)
public struct UsTwoAppShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetUsTwoStatusIntent(),
            phrases: [
                "Đặt trạng thái \(.applicationName)",
                "Cập nhật trạng thái \(.applicationName)"
            ],
            shortTitle: "Đặt trạng thái UsTwo",
            systemImageName: "sparkles"
        )
    }
}
