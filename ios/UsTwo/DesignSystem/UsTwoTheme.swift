import SwiftUI
import UIKit

/// UsTwo Official Editorial Design System (UsTwo-Redesign Specification)
/// - Light: Canvas #FCFAF7, Ink #22211F, Secondary #686360, Accent #953747 (white text on accent).
/// - Dark:  Canvas #1A1718, Ink #F5F2EE, Secondary #AEA8A4, Accent #F1A7B2 (#231417 text on accent).
/// - Restraint first: flat surfaces, hairline dividers, SF Pro for actions/chat, New York serif for titles/letters/journal.
/// - Zero decorative gradients, zero heavy drop shadows, zero fake online indicators.
public enum UsTwoTheme {
    // MARK: - Core Semantic Colors (Adaptive Light & Dark, >= 4.5:1 Contrast)

    public static let background = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.102, green: 0.090, blue: 0.094, alpha: 1.0) // #1A1718
            : UIColor(red: 0.988, green: 0.980, blue: 0.969, alpha: 1.0) // #FCFAF7
    })

    public static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.129, blue: 0.133, alpha: 1.0) // #252122
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0) // #FFFFFF
    })

    public static let surfaceElevated = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.188, green: 0.169, blue: 0.173, alpha: 1.0) // #302B2C
            : UIColor(red: 0.949, green: 0.933, blue: 0.914, alpha: 1.0) // #F2EEE9
    })

    public static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.655, blue: 0.698, alpha: 1.0) // #F1A7B2
            : UIColor(red: 0.584, green: 0.216, blue: 0.278, alpha: 1.0) // #953747
    })

    public static let onAccent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.078, blue: 0.090, alpha: 1.0) // #231417
            : UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0) // #FFFFFF
    })

    public static let textPrimary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.961, green: 0.949, blue: 0.933, alpha: 1.0) // #F5F2EE
            : UIColor(red: 0.133, green: 0.129, blue: 0.122, alpha: 1.0) // #22211F
    })

    public static let textSecondary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.682, green: 0.659, blue: 0.643, alpha: 1.0) // #AEA8A4
            : UIColor(red: 0.408, green: 0.388, blue: 0.376, alpha: 1.0) // #686360
    })

    public static let divider = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.12)
            : UIColor(red: 0.133, green: 0.129, blue: 0.122, alpha: 0.10)
    })

    public static let bubbleIncoming = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.188, green: 0.169, blue: 0.173, alpha: 1.0)
            : UIColor(red: 0.937, green: 0.922, blue: 0.902, alpha: 1.0) // #EFEBE6
    })

    public static let accentSoft = accent.opacity(0.11)
    public static let accentDeep = accent
    public static let peach = Color(red: 0.72, green: 0.42, blue: 0.30)
    public static let sage = Color(red: 0.25, green: 0.49, blue: 0.36)
    public static let honey = Color(red: 0.71, green: 0.49, blue: 0.16)
    public static let plum = Color(red: 0.44, green: 0.35, blue: 0.56)
    public static let cardShadow = Color.black.opacity(0.04)

    public static let statusOnline = sage
    public static let statusWarning = honey
    public static let statusDanger = Color(red: 0.75, green: 0.19, blue: 0.24)

    // MARK: - Typography (SF Pro default + New York serif for titles/letters/journal)

    public static func editorialTitle(_ size: CGFloat = 24) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }

    public static func editorialDisplay(_ size: CGFloat = 30) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    public static func editorialBody(_ size: CGFloat = 17) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    public static let sectionEyebrow: Font = .caption.weight(.semibold)

    // MARK: - Spacing & Radius Rhythm (8 / 12 / 16 / 24 pt, 44x44pt min touch)

    public static let spacingXS: CGFloat = 8
    public static let spacingSM: CGFloat = 12
    public static let spacingMD: CGFloat = 16
    public static let spacingLG: CGFloat = 24
    public static let spacingXL: CGFloat = 32

    public static let cornerSM: CGFloat = 12
    public static let cornerMD: CGFloat = 14
    public static let cornerLG: CGFloat = 18
    public static let gridGap: CGFloat = 2
    public static let minTouchSize: CGFloat = 44

    public static let quickAnimation = Animation.easeOut(duration: 0.18)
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

public extension View {
    func usTwoCard(cornerRadius: CGFloat = UsTwoTheme.cornerMD, padding: CGFloat = UsTwoTheme.spacingMD) -> some View {
        modifier(UsTwoCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
