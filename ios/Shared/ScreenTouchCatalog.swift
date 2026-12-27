import Foundation

/// Shared catalog for partner screen-takeover interactions (app + WidgetKit).
public struct ScreenTouchDescriptor: Equatable, Sendable, Identifiable {
    public let kind: String
    public let title: String
    public let widgetTitle: String
    public let incomingHeadline: String
    public let replyKind: String
    public let replyLabel: String
    public let symbolName: String
    public let accentHex: String

    public var id: String { kind }

    public static let all: [ScreenTouchDescriptor] = [
        ScreenTouchDescriptor(
            kind: "miss",
            title: "Nhịp tim nhớ bạn",
            widgetTitle: "Đang nhớ bạn",
            incomingHeadline: "vừa gửi nhịp tim nhớ bạn",
            replyKind: "miss",
            replyLabel: "Gửi lại nhịp tim",
            symbolName: "heart.fill",
            accentHex: "#952236"
        ),
        ScreenTouchDescriptor(
            kind: "hug",
            title: "Ôm ấm",
            widgetTitle: "Gửi một cái ôm",
            incomingHeadline: "vừa gửi cho bạn một cái ôm ấm",
            replyKind: "hug",
            replyLabel: "Ôm lại",
            symbolName: "figure.2.arms.open",
            accentHex: "#B56A36"
        ),
        ScreenTouchDescriptor(
            kind: "kiss",
            title: "Hôn gió",
            widgetTitle: "Gửi nụ hôn gió",
            incomingHeadline: "vừa gửi một nụ hôn gió lên màn hình",
            replyKind: "kiss",
            replyLabel: "Hôn lại",
            symbolName: "sparkles",
            accentHex: "#C04868"
        ),
        ScreenTouchDescriptor(
            kind: "poke",
            title: "Chọc nhẹ",
            widgetTitle: "Chọc nhẹ bạn",
            incomingHeadline: "vừa chọc nhẹ màn hình gọi bạn",
            replyKind: "poke",
            replyLabel: "Chọc lại",
            symbolName: "hand.point.up.left.fill",
            accentHex: "#3C6E71"
        ),
        ScreenTouchDescriptor(
            kind: "pat",
            title: "Xoa đầu",
            widgetTitle: "Xoa đầu bạn",
            incomingHeadline: "vừa xoa đầu bạn thật nhẹ",
            replyKind: "heart",
            replyLabel: "Thả tim lại",
            symbolName: "hand.raised.fill",
            accentHex: "#5C7A56"
        ),
        ScreenTouchDescriptor(
            kind: "goodnight",
            title: "Chúc ngủ ngon",
            widgetTitle: "Chúc ngủ ngon",
            incomingHeadline: "chúc bạn ngủ thật ngon",
            replyKind: "goodnight",
            replyLabel: "Chúc ngủ ngon lại",
            symbolName: "moon.stars.fill",
            accentHex: "#3A4E7A"
        ),
        ScreenTouchDescriptor(
            kind: "goodmorning",
            title: "Chào buổi sáng",
            widgetTitle: "Chào buổi sáng",
            incomingHeadline: "gửi lời chào buổi sáng tới bạn",
            replyKind: "goodmorning",
            replyLabel: "Chào lại",
            symbolName: "sun.max.fill",
            accentHex: "#C78328"
        ),
        ScreenTouchDescriptor(
            kind: "date_invite",
            title: "Rủ đi chơi",
            widgetTitle: "Rủ bạn đi chơi",
            incomingHeadline: "vừa rủ bạn đi chơi nè",
            replyKind: "heart",
            replyLabel: "Đồng ý liền",
            symbolName: "calendar.badge.clock",
            accentHex: "#8B1125"
        ),
        ScreenTouchDescriptor(
            kind: "heart",
            title: "Thả tim",
            widgetTitle: "Thả tim cho bạn",
            incomingHeadline: "vừa thả tim lên màn hình bạn",
            replyKind: "heart",
            replyLabel: "Thả tim lại",
            symbolName: "heart.circle.fill",
            accentHex: "#A82443"
        ),
        ScreenTouchDescriptor(
            kind: "note",
            title: "Giấy nhớ nổi",
            widgetTitle: "Giấy nhớ mới",
            incomingHeadline: "vừa dán tờ giấy nhớ lên màn hình",
            replyKind: "heart",
            replyLabel: "Thả tim lại",
            symbolName: "note.text",
            accentHex: "#9A6228"
        ),
        ScreenTouchDescriptor(
            kind: "makeup",
            title: "Làm hòa",
            widgetTitle: "Gửi lời làm hòa",
            incomingHeadline: "vừa gửi lời làm hòa với bạn",
            replyKind: "hug",
            replyLabel: "Ôm làm hòa",
            symbolName: "leaf.fill",
            accentHex: "#4E7D5E"
        ),
        ScreenTouchDescriptor(
            kind: "cheer",
            title: "Động viên",
            widgetTitle: "Động viên bạn",
            incomingHeadline: "vừa gửi lời động viên đến bạn",
            replyKind: "heart",
            replyLabel: "Cảm ơn bạn",
            symbolName: "star.fill",
            accentHex: "#B87A24"
        )
    ]

    /// Primary quick-effect grid shown in the Screen Touch composer sheet.
    public static var composerEffects: [ScreenTouchDescriptor] {
        let ordered = ["miss", "hug", "kiss", "poke", "pat", "goodnight", "goodmorning", "date_invite"]
        return ordered.compactMap { descriptor(for: $0) }
    }

    public static let quickNotePresets: [String] = [
        "Ăn cơm chưa đó?",
        "Đang nhớ bạn lắm",
        "Đi đường cẩn thận nhé",
        "Cố lên nha, có mình ở đây",
        "Tối nay rảnh đi chơi không?",
        "Chúc bạn ngủ ngon nhé"
    ]

    public static func descriptor(for kind: String) -> ScreenTouchDescriptor {
        all.first(where: { $0.kind == kind }) ?? all[0]
    }
}
