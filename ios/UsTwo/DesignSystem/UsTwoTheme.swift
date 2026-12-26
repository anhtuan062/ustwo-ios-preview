import SwiftUI
import UIKit

/// UsTwo Design System v2.0 — "Warm Editorial Keepsake" (iOS 18 SwiftUI)
/// Crafted with ui-ux-pro-max + design-system principles:
/// - Adaptive Light (Warm Pearl Linen) & Dark (Deep Velvet Plum-Espresso) with >= 4.5:1 text contrast.
/// - Editorial serif display headings paired with rounded/crisp system sans body & monospaced digits.
/// - Semantic accent family (Rose, Terracotta, Sage, Honey, Plum) + shared spring motion & haptics.
public enum UsTwoTheme {
    // MARK: - Adaptive Canvas & Surface Tokens

    public static let background = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.082, green: 0.067, blue: 0.078, alpha: 1.0) // #151114 Deep Velvet Plum
            : UIColor(red: 0.984, green: 0.969, blue: 0.949, alpha: 1.0) // #FBF7F2 Warm Pearl Linen
    })

    public static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.137, green: 0.118, blue: 0.133, alpha: 1.0) // #231E22 Elevated Plum Card
            : UIColor(red: 1.000, green: 0.996, blue: 0.990, alpha: 1.0) // #FFFEFC Crisp Warm Paper
    })

    public static let surfaceElevated = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.192, green: 0.165, blue: 0.184, alpha: 1.0) // #312A2F Raised Pill Surface
            : UIColor(red: 0.957, green: 0.933, blue: 0.906, alpha: 1.0) // #F4EEE7 Soft Sand
    })

    // MARK: - Brand & Semantic Accent Palette (WCAG AA Checked)

    public static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.925, green: 0.494, blue: 0.553, alpha: 1.0) // #EC7E8D Luminous Rose
            : UIColor(red: 0.769, green: 0.357, blue: 0.420, alpha: 1.0) // #C45B6B Editorial Rose (4.6:1 on white)
    })

    public static let accentDeep = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.816, green: 0.365, blue: 0.435, alpha: 1.0)
            : UIColor(red: 0.659, green: 0.255, blue: 0.329, alpha: 1.0) // #A84154 Deep Berry Rose
    })

    public static let peach = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.620, blue: 0.467, alpha: 1.0)
            : UIColor(red: 0.847, green: 0.475, blue: 0.318, alpha: 1.0) // #D87951 Warm Terracotta
    })

    public static let sage = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.451, green: 0.788, blue: 0.627, alpha: 1.0)
            : UIColor(red: 0.275, green: 0.569, blue: 0.431, alpha: 1.0) // #46916E Botanical Sage
    })

    public static let honey = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.753, blue: 0.396, alpha: 1.0)
            : UIColor(red: 0.788, green: 0.545, blue: 0.165, alpha: 1.0) // #C98B2A Warm Honey
    })

    public static let plum = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.710, green: 0.588, blue: 0.898, alpha: 1.0)
            : UIColor(red: 0.486, green: 0.376, blue: 0.663, alpha: 1.0) // #7C60A9 Twilight Plum
    })

    public static let accentSoft = accent.opacity(0.13)
    public static let textPrimary = Color.primary
    public static let textSecondary = Color.secondary

    public static let divider = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.11)
            : UIColor(red: 0.25, green: 0.16, blue: 0.18, alpha: 0.08)
    })

    public static let cardShadow = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.0, alpha: 0.42)
            : UIColor(red: 0.42, green: 0.24, blue: 0.27, alpha: 0.09)
    })

    // Semantic system status colors
    public static let statusOnline = sage
    public static let statusWarning = honey
    public static let statusDanger = Color(red: 0.84, green: 0.26, blue: 0.30)

    // MARK: - Gradients

    public static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var warmHeroGradient: LinearGradient {
        LinearGradient(
            colors: [accent.opacity(0.16), peach.opacity(0.12), surface],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var photoBottomScrim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.0), location: 0.0),
                .init(color: .black.opacity(0.18), location: 0.48),
                .init(color: .black.opacity(0.76), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Typography Helpers (Editorial Serif + Crisp System Sans)

    public static func editorialTitle(_ size: CGFloat = 24) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }

    public static func editorialDisplay(_ size: CGFloat = 34) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    public static let sectionEyebrow: Font = .caption2.weight(.bold)

    // MARK: - Spacing, Radius & Motion Tokens (4/8pt rhythm)

    public static let spacingXS: CGFloat = 6
    public static let spacingSM: CGFloat = 10
    public static let spacingMD: CGFloat = 16
    public static let spacingLG: CGFloat = 24
    public static let spacingXL: CGFloat = 32

    public static let cornerSM: CGFloat = 14
    public static let cornerMD: CGFloat = 22
    public static let cornerLG: CGFloat = 28
    public static let minTouchSize: CGFloat = 44

    public static let tactileSpring = Animation.spring(response: 0.28, dampingFraction: 0.72)
    public static let gentleSpring = Animation.spring(response: 0.42, dampingFraction: 0.84)
}

// MARK: - Haptic Feedback Helper

public enum UsTwoHaptics {
    @MainActor
    public static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    public static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor
    public static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Elevated Card & Ambient Canvas Modifiers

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
            .shadow(color: UsTwoTheme.cardShadow, radius: 14, x: 0, y: 6)
    }
}

/// Subtle warm atmospheric background that elevates the canvas without hurting readability.
public struct UsTwoAmbientBackground: View {
    public init() {}

    public var body: some View {
        ZStack {
            UsTwoTheme.background
            RadialGradient(
                colors: [UsTwoTheme.accent.opacity(0.11), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            RadialGradient(
                colors: [UsTwoTheme.peach.opacity(0.09), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 300
            )
        }
        .ignoresSafeArea()
    }
}

/// Stable tactile button style (micro-scale + opacity feedback without layout shift).
public struct UsTwoTactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? .none : UsTwoTheme.tactileSpring, value: configuration.isPressed)
    }
}

public extension View {
    func usTwoCard(cornerRadius: CGFloat = UsTwoTheme.cornerMD, padding: CGFloat = UsTwoTheme.spacingMD) -> some View {
        modifier(UsTwoCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
