import SwiftUI
import UIKit

/// UsTwo V6 Official Editorial Design System (UsTwo-V6 Specification)
/// - Light: Warm Paper #FFFCFA, Espresso Ink #241A19, Secondary #716764, Wine Burgundy #800F2F (white onAccent), Incoming Bubble #F3EAE3.
/// - Dark:  Obsidian #1A1718, Elevated #292324, Ink #F8F3EF, Secondary #B2A8A3, Rose Accent #F1A7B2 (#231417 onAccent).
/// - Camera: Pure #000000 with warm peach active tab #F3A683 and crisp silver-gray inactive tabs.
/// - Restraint first: flat paper surfaces, hairline dividers, New York serif for titles/captions, SF Pro for chat/controls.
public enum UsTwoTheme {
    // MARK: - Core Semantic Colors (Adaptive Light & Dark, >= 4.5:1 Contrast)

    public static let background = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.102, green: 0.090, blue: 0.094, alpha: 1.0) // #1A1718
            : UIColor(red: 1.000, green: 0.988, blue: 0.980, alpha: 1.0) // #FFFCFA
    })

    public static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.161, green: 0.137, blue: 0.141, alpha: 1.0) // #292324
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0) // #FFFFFF
    })

    public static let surfaceElevated = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.196, green: 0.169, blue: 0.173, alpha: 1.0) // #322B2C
            : UIColor(red: 0.957, green: 0.933, blue: 0.922, alpha: 1.0) // #F4EEEB
    })

    public static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.655, blue: 0.698, alpha: 1.0) // #F1A7B2
            : UIColor(red: 0.502, green: 0.059, blue: 0.184, alpha: 1.0) // #800F2F
    })

    public static let accentPressed = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.875, green: 0.565, blue: 0.616, alpha: 1.0)
            : UIColor(red: 0.396, green: 0.043, blue: 0.141, alpha: 1.0) // #650B24
    })

    public static let onAccent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.078, blue: 0.090, alpha: 1.0) // #231417
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0) // #FFFFFF
    })

    public static let accentSoft = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.655, blue: 0.698, alpha: 0.16)
            : UIColor(red: 0.969, green: 0.914, blue: 0.925, alpha: 1.0) // #F7E9EC
    })

    public static let textPrimary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.973, green: 0.953, blue: 0.937, alpha: 1.0) // #F8F3EF
            : UIColor(red: 0.141, green: 0.102, blue: 0.098, alpha: 1.0) // #241A19
    })

    public static let textSecondary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.698, green: 0.659, blue: 0.639, alpha: 1.0) // #B2A8A3
            : UIColor(red: 0.443, green: 0.404, blue: 0.392, alpha: 1.0) // #716764
    })

    public static let divider = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.12)
            : UIColor(red: 0.918, green: 0.890, blue: 0.886, alpha: 1.0) // #EAE3E2
    })

    public static let inputBorder = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.18)
            : UIColor(red: 0.871, green: 0.839, blue: 0.835, alpha: 1.0) // #DED6D5
    })

    public static let bubbleIncoming = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.188, green: 0.165, blue: 0.169, alpha: 1.0) // #302A2B
            : UIColor(red: 0.953, green: 0.918, blue: 0.890, alpha: 1.0) // #F3EAE3
    })

    public static let quoteSurface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.247, green: 0.184, blue: 0.196, alpha: 1.0)
            : UIColor(red: 0.969, green: 0.914, blue: 0.925, alpha: 1.0) // #F7E9EC
    })

    public static let cameraActiveTint = Color(red: 0.953, green: 0.651, blue: 0.514) // #F3A683 warm peach
    public static let accentDeep = accent
    public static let peach = Color(red: 0.78, green: 0.44, blue: 0.31)
    public static let sage = Color(red: 0.204, green: 0.467, blue: 0.333)
    public static let honey = Color(red: 0.720, green: 0.430, blue: 0.080)
    public static let plum = Color(red: 0.45, green: 0.34, blue: 0.55)
    public static let cardShadow = Color.black.opacity(0.05)

    public static let statusOnline = sage
    public static let statusWarning = honey
    public static let statusDanger = Color(red: 0.706, green: 0.137, blue: 0.196)

    // MARK: - Typography (New York serif for titles/captions/letters, SF Pro for chat/controls)

    public static func editorialTitle(_ size: CGFloat = 22) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    public static func editorialDisplay(_ size: CGFloat = 32) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    public static func editorialBody(_ size: CGFloat = 17) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    public static let sectionEyebrow: Font = .caption.weight(.semibold)

    // MARK: - Spacing & Radius Rhythm (4 / 8 / 12 / 16 / 24 pt, 44x44pt min touch)

    public static let spacingXXS: CGFloat = 4
    public static let spacingXS: CGFloat = 8
    public static let spacingSM: CGFloat = 12
    public static let spacingMD: CGFloat = 16
    public static let spacingLG: CGFloat = 24
    public static let spacingXL: CGFloat = 32

    public static let cornerSM: CGFloat = 12
    public static let cornerMD: CGFloat = 16
    public static let cornerLG: CGFloat = 20
    public static let gridGap: CGFloat = 2
    public static let minTouchSize: CGFloat = 44

    public static let quickAnimation = Animation.easeOut(duration: 0.18)
}

/// Editorial light-paper palette harmonized 1:1 with `UsTwoTheme` Light mode across all tabs and modals.
public enum UsTwoPaperPalette {
    public static let background = Color(red: 1.000, green: 0.988, blue: 0.980)     // #FFFCFA
    public static let wine = Color(red: 0.502, green: 0.059, blue: 0.184)           // #800F2F
    public static let winePressed = Color(red: 0.396, green: 0.043, blue: 0.141)    // #650B24
    public static let ink = Color(red: 0.141, green: 0.102, blue: 0.098)            // #241A19
    public static let secondary = Color(red: 0.443, green: 0.404, blue: 0.392)      // #716764
    public static let controlSurface = Color(red: 0.957, green: 0.933, blue: 0.922) // #F4EEEB
    public static let divider = Color(red: 0.918, green: 0.890, blue: 0.886)        // #EAE3E2
    public static let inputBorder = Color(red: 0.871, green: 0.839, blue: 0.835)    // #DED6D5
    public static let wineSoft = Color(red: 0.969, green: 0.914, blue: 0.925)       // #F7E9EC

    // Semantic aliases matching UsTwoTheme naming conventions
    public static let surface = Color.white
    public static let textPrimary = ink
    public static let textSecondary = secondary
    public static let controlFill = controlSurface
}

public enum UsTwoHaptics {
    @MainActor public static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor public static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    @MainActor public static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// Clean flat surface container with subtle 1pt hairline border (zero heavy drop shadow or AI glow).
public struct UsTwoCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    let padding: CGFloat

    public init(cornerRadius: CGFloat = UsTwoTheme.cornerMD, padding: CGFloat = UsTwoTheme.spacingMD) {
        self.cornerRadius = cornerRadius
        self.padding = padding
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(UsTwoTheme.divider, lineWidth: 1)
            )
    }
}

/// Clean flat editorial canvas (preserves symbol compatibility without decorative radial blobs).
public struct UsTwoAmbientBackground: View {
    public init() {}
    public var body: some View {
        UsTwoTheme.background.ignoresSafeArea()
    }
}

/// Subtle opacity press state without layout shift (respects accessibilityReduceMotion).
public struct UsTwoTactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(reduceMotion ? .none : UsTwoTheme.quickAnimation, value: configuration.isPressed)
    }
}

/// Encodes/decodes Locket-style photo caption font & color metadata without breaking plain text captions.
public enum CaptionFontStyle: String, CaseIterable, Identifiable {
    case serif
    case sans
    case rounded
    case mono
    public var id: String { rawValue }
    public var labelVi: String {
        switch self {
        case .serif: return "Cổ điển"
        case .sans: return "Hiện đại"
        case .rounded: return "Mềm mại"
        case .mono: return "Đánh máy"
        }
    }
    public func swiftUIFont(size: CGFloat) -> Font {
        switch self {
        case .serif: return .system(size: size, weight: .semibold, design: .serif)
        case .sans: return .system(size: size, weight: .semibold, design: .default)
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .mono: return .system(size: size - 1, weight: .semibold, design: .monospaced)
        }
    }
}

public struct StyledCaption {
    public let text: String
    public let fontStyle: CaptionFontStyle
    public let colorHex: String

    public static let paletteHexes: [String] = [
        "#FFFFFF", "#FCEBD5", "#FFE066", "#FFB3C6", "#B8F2E6", "#1A1718"
    ]

    public var color: Color {
        Self.colorFromHex(colorHex)
    }

    public static func encode(text: String, fontStyle: CaptionFontStyle, colorHex: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if fontStyle == .sans && colorHex.uppercased() == "#FFFFFF" {
            return trimmed
        }
        return "[style:\(fontStyle.rawValue):\(colorHex.uppercased())]\(trimmed)"
    }

    public static func parse(_ raw: String?) -> StyledCaption? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("[style:"), let closeIdx = raw.firstIndex(of: "]") {
            let meta = String(raw[raw.index(raw.startIndex, offsetBy: 7)..<closeIdx])
            let body = String(raw[raw.index(after: closeIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            let parts = meta.split(separator: ":")
            let font = parts.first.flatMap { CaptionFontStyle(rawValue: String($0)) } ?? .sans
            let hex = parts.count > 1 ? String(parts[1]) : "#FFFFFF"
            return StyledCaption(text: body, fontStyle: font, colorHex: hex)
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return StyledCaption(text: trimmed, fontStyle: .sans, colorHex: "#FFFFFF")
    }

    public static func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&rgb), cleaned.count == 6 else { return .white }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

/// Lossless, zero-migration structured payload for replying to a Moment in Chat
/// (Messenger story-reply style: carries Moment ID, media ID, media kind, and Moment owner ID).
public struct MomentReplyPayload: Equatable, Sendable {
    public let momentId: UUID
    public let mediaId: UUID
    public let isVideo: Bool
    public let momentSenderId: UUID?
    public let replyText: String

    private static let prefix = "[moment_reply:"

    public init(
        momentId: UUID,
        mediaId: UUID,
        isVideo: Bool,
        momentSenderId: UUID?,
        replyText: String
    ) {
        self.momentId = momentId
        self.mediaId = mediaId
        self.isVideo = isVideo
        self.momentSenderId = momentSenderId
        self.replyText = replyText
    }

    public static func encode(
        momentId: UUID,
        mediaId: UUID,
        isVideo: Bool,
        momentSenderId: UUID?,
        replyText: String
    ) -> String {
        let kindToken = isVideo ? "video" : "photo"
        let senderToken = momentSenderId?.uuidString.lowercased() ?? "-"
        return "[moment_reply:v1:\(momentId.uuidString.lowercased()):\(mediaId.uuidString.lowercased()):\(kindToken):\(senderToken)]\(replyText)"
    }

    public static func parse(_ raw: String?) -> MomentReplyPayload? {
        guard let raw, raw.hasPrefix(prefix), let closeIdx = raw.firstIndex(of: "]") else {
            return nil
        }
        let metaStart = raw.index(raw.startIndex, offsetBy: prefix.count)
        let meta = String(raw[metaStart..<closeIdx])
        let parts = meta.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 4,
              parts[0] == "v1",
              let momentId = UUID(uuidString: parts[1]),
              let mediaId = UUID(uuidString: parts[2]) else {
            return nil
        }
        let isVideo = parts[3].lowercased() == "video"
        let senderId: UUID? = (parts.count >= 5 && parts[4] != "-") ? UUID(uuidString: parts[4]) : nil
        let text = String(raw[raw.index(after: closeIdx)...])
        return MomentReplyPayload(
            momentId: momentId,
            mediaId: mediaId,
            isVideo: isVideo,
            momentSenderId: senderId,
            replyText: text
        )
    }

    /// Returns clean user-visible text with the structured header stripped when present.
    public static func displayText(from raw: String?) -> String? {
        guard let raw else { return nil }
        if let parsed = parse(raw) {
            return parsed.replyText
        }
        return raw
    }
}

/// Reliable global keyboard dismissal helper for real iPhone devices (multiline TextFields, TabViews).
@MainActor
public enum UsTwoKeyboard {
    public static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    /// Native UIKit inputAccessoryView matching `usTwoKeyboardDismissToolbar` for wrapped `UITextView` / `UITextField`.
    public static func makeDismissAccessoryToolbar(label: String = "Ẩn") -> UIToolbar {
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
        toolbar.sizeToFit()
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let button = UIButton(type: .system)
        var config = UIButton.Configuration.plain()
        config.title = label
        config.image = UIImage(systemName: "keyboard.chevron.compact.down")
        config.imagePadding = 4
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .subheadline)
        config.baseForegroundColor = UIColor(UsTwoTheme.accent)
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        button.configuration = config
        button.accessibilityLabel = "Ẩn bàn phím"
        button.addAction(UIAction { _ in
            UsTwoKeyboard.dismiss()
        }, for: .touchUpInside)
        let dismissItem = UIBarButtonItem(customView: button)
        toolbar.items = [flex, dismissItem]
        return toolbar
    }
}

/// Unified editorial input container modifier (white paper surface + hairline border + focus/error state).
public struct UsTwoInputFieldModifier: ViewModifier {
    let isFocused: Bool
    let isError: Bool
    let minHeight: CGFloat
    let cornerRadius: CGFloat

    public init(isFocused: Bool = false, isError: Bool = false, minHeight: CGFloat = 48, cornerRadius: CGFloat = UsTwoTheme.cornerSM) {
        self.isFocused = isFocused
        self.isError = isError
        self.minHeight = minHeight
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: minHeight, alignment: .leading)
            .background(UsTwoTheme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        isError
                            ? UsTwoTheme.statusDanger
                            : (isFocused ? UsTwoTheme.accent : UsTwoTheme.inputBorder),
                        lineWidth: isFocused || isError ? 1.2 : 1
                    )
            }
    }
}

public extension View {
    func usTwoCard(cornerRadius: CGFloat = UsTwoTheme.cornerMD, padding: CGFloat = UsTwoTheme.spacingMD) -> some View {
        modifier(UsTwoCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    /// Unified input field styling across all forms and modals (white surface, hairline border, 48pt min height).
    func usTwoInputField(
        isFocused: Bool = false,
        isError: Bool = false,
        minHeight: CGFloat = 48,
        cornerRadius: CGFloat = UsTwoTheme.cornerSM
    ) -> some View {
        modifier(UsTwoInputFieldModifier(isFocused: isFocused, isError: isError, minHeight: minHeight, cornerRadius: cornerRadius))
    }

    /// Unified light-paper modal chrome (background, visible paper navigation bar, wine tint, rounded sheet corners).
    func usTwoModalChrome(cornerRadius: CGFloat = 24) -> some View {
        self
            .background(UsTwoTheme.background.ignoresSafeArea())
            .toolbarBackground(UsTwoTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .tint(UsTwoTheme.accent)
            .presentationBackground(UsTwoTheme.background)
            .presentationCornerRadius(cornerRadius)
            .preferredColorScheme(.light)
    }

    /// Adds a clean native iOS accessory button above the software keyboard to dismiss it reliably.
    func usTwoKeyboardDismissToolbar(label: String = "Ẩn") -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    UsTwoKeyboard.dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.subheadline)
                        Text(label)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .accessibilityLabel("Ẩn bàn phím")
            }
        }
    }
}
