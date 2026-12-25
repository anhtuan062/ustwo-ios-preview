import SwiftUI

/// Warm, photo-first design system for UsTwo:
/// Light cream canvas, dusty rose accent, adaptive dark mode, system typography, 44pt minimum touch targets.
public enum UsTwoTheme {
    // Colors (adaptive for Light & Dark mode)
    public static let background = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.095, blue: 0.10, alpha: 1.0)
            : UIColor(red: 0.980, green: 0.965, blue: 0.945, alpha: 1.0) // #FAF6F1 warm cream
    })

    public static let surface = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.145, blue: 0.15, alpha: 1.0)
            : UIColor(red: 1.0, green: 0.992, blue: 0.984, alpha: 1.0)
    })

    public static let surfaceElevated = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.21, green: 0.19, blue: 0.20, alpha: 1.0)
            : UIColor(red: 0.955, green: 0.930, blue: 0.905, alpha: 1.0)
    })

    public static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.859, green: 0.553, blue: 0.569, alpha: 1.0)
            : UIColor(red: 0.788, green: 0.478, blue: 0.494, alpha: 1.0) // #C97A7E dusty rose
    })

    public static let accentSoft = accent.opacity(0.14)
    public static let textPrimary = Color.primary
    public static let textSecondary = Color.secondary
    public static let divider = Color.primary.opacity(0.08)

    // Semantic system status colors
    public static let statusOnline = Color.green
    public static let statusWarning = Color.orange
    public static let statusDanger = Color.red

    // Spacing & Radius Tokens
    public static let spacingXS: CGFloat = 6
    public static let spacingSM: CGFloat = 10
    public static let spacingMD: CGFloat = 16
    public static let spacingLG: CGFloat = 24
    public static let cornerSM: CGFloat = 12
    public static let cornerMD: CGFloat = 18
    public static let cornerLG: CGFloat = 26
    public static let minTouchSize: CGFloat = 44
}

public struct UsTwoCardModifier: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .padding(UsTwoTheme.spacingMD)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous)
                    .stroke(UsTwoTheme.divider, lineWidth: 1)
            )
    }
}

public extension View {
    func usTwoCard() -> some View {
        modifier(UsTwoCardModifier())
    }
}
