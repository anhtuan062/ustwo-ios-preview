import SwiftUI
import UIKit

/// Solid high-contrast primary button (#8B1125 white text in Light, #F1A7B2 #231417 text in Dark).
public struct UsTwoPrimaryButton: View {
    let title: String
    let systemImage: String?
    let isLoading: Bool
    let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(UsTwoTheme.onAccent)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.body.weight(.semibold))
                }
                Text(title)
                    .font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(UsTwoTheme.accent)
            .foregroundStyle(UsTwoTheme.onAccent)
            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .disabled(isLoading)
        .opacity(isLoading ? 0.65 : 1.0)
    }
}

public struct UsTwoEmptyStateView: View {
    let icon: String
    let artworkKind: UsTwoV6ArtworkKind?
    let title: String
    let subtitle: String
    let actionTitle: String?
    let action: (() -> Void)?

    public init(
        icon: String,
        artworkKind: UsTwoV6ArtworkKind? = nil,
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.artworkKind = artworkKind
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: 12) {
            if let artworkKind {
                UsTwoV6ArtworkIcon(kind: artworkKind, size: 64)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(UsTwoTheme.editorialTitle(20))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            if let actionTitle, let action {
                UsTwoPrimaryButton(actionTitle, action: action)
                    .frame(maxWidth: 240)
                    .padding(.top, 6)
            }
        }
        .padding(UsTwoTheme.spacingLG)
        .frame(maxWidth: .infinity)
    }
}

public struct OfflineStatusBanner: View {
    let lastSyncedAt: Date?
    let pendingCount: Int
    let onRetry: () -> Void

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang ngoại tuyến")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                if let lastSyncedAt {
                    Text("Cập nhật cuối lúc \(lastSyncedAt.formatted(date: .omitted, time: .shortened))\(pendingCount > 0 ? " · \(pendingCount) đang chờ gửi" : "")")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text("Dữ liệu sẽ tự đồng bộ khi có mạng")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer()
            Button("Thử lại", action: onRetry)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

/// Clean circular avatar without fake online indicators (B01 / V6).
/// Uses Color.clear.overlay so high-res portrait photos NEVER expand container layout bounds.
public struct AvatarBadgeView: View {
    let initials: String
    let imageData: Data?
    let size: CGFloat
    let accent: Color
    let borderColor: Color
    let borderWidth: CGFloat

    public init(
        initials: String,
        imageData: Data? = nil,
        size: CGFloat = 40,
        accent: Color = UsTwoTheme.accent,
        borderColor: Color = UsTwoTheme.background,
        borderWidth: CGFloat = 1.5
    ) {
        self.initials = initials
        self.imageData = imageData
        self.size = size
        self.accent = accent
        self.borderColor = borderColor
        self.borderWidth = borderWidth
    }

    public var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .background(UsTwoTheme.surfaceElevated)
            .overlay {
                if let imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(initials)
                        .font(.system(size: size * 0.42, weight: .semibold, design: .serif))
                        .foregroundStyle(accent)
                }
            }
            .clipShape(Circle())
            .overlay(Circle().stroke(borderColor, lineWidth: borderWidth))
    }
}

/// Hairline editorial navigation row for sub-screens (Settings, FunHub, lists).
public struct UsTwoHairlineRow: View {
    let title: String
    let subtitle: String?
    let systemImage: String
    let badgeText: String?

    public init(title: String, subtitle: String? = nil, systemImage: String, badgeText: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.badgeText = badgeText
    }

    public var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .frame(width: 26, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }

            Spacer(minLength: 8)

            if let badgeText, !badgeText.isEmpty {
                Text(badgeText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(UsTwoTheme.onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(UsTwoTheme.accent)
                    .clipShape(Capsule())
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.65))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 14)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

// MARK: - UsTwo V6 Bespoke Editorial Artwork Icons (Tab 5 "Hai đứa" & Sub-screen Headers)

public enum UsTwoV6ArtworkKind: String, CaseIterable, Sendable {
    case album = "us_icon_album"
    case journal = "us_icon_journal"
    case letters = "us_icon_letters"
    case calendar = "us_icon_calendar"
    case fun = "us_icon_fun"
}

/// Renders bespoke painterly V6 icons (from V6Icons.xcassets PNG with transparent alpha,
/// backed by rich multi-layer Canvas illustrations — NEVER generic SF Symbols!).
public struct UsTwoV6ArtworkIcon: View {
    let kind: UsTwoV6ArtworkKind
    let size: CGFloat

    public init(kind: UsTwoV6ArtworkKind, size: CGFloat = 54) {
        self.kind = kind
        self.size = size
    }

    public var body: some View {
        Group {
            if let uiImage = UIImage(named: kind.rawValue) {
                Image(uiImage: uiImage)
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                V6PaintedFallbackArtwork(kind: kind)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Dedicated Hai đứa row matching B00-B02-Mockup.png:
/// bespoke watercolor artwork on transparent background + bold ink title + optional wine badge + chevron.
public struct UsTwoV6UsRow: View {
    let artwork: UsTwoV6ArtworkKind
    let title: String
    let badgeCount: Int
    let artworkSize: CGFloat
    let artworkColumnWidth: CGFloat?
    let rowMinHeight: CGFloat
    let titleFontSize: CGFloat

    public init(
        artwork: UsTwoV6ArtworkKind,
        title: String,
        badgeCount: Int = 0,
        artworkSize: CGFloat = 46,
        artworkColumnWidth: CGFloat? = nil,
        rowMinHeight: CGFloat = 60,
        titleFontSize: CGFloat = 17.5
    ) {
        self.artwork = artwork
        self.title = title
        self.badgeCount = badgeCount
        self.artworkSize = artworkSize
        self.artworkColumnWidth = artworkColumnWidth
        self.rowMinHeight = rowMinHeight
        self.titleFontSize = titleFontSize
    }

    private var badgeDisplayText: String {
        badgeCount > 99 ? "99+" : "\(badgeCount)"
    }

    public var body: some View {
        HStack(spacing: 14) {
            UsTwoV6ArtworkIcon(kind: artwork, size: artworkSize)
                .frame(width: artworkColumnWidth ?? artworkSize, height: artworkSize, alignment: .center)

            Text(title)
                .font(.system(size: titleFontSize, weight: .semibold))
                .foregroundStyle(UsTwoPaperPalette.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if badgeCount > 0 {
                Text(badgeDisplayText)
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 26, minHeight: 26)
                    .padding(.horizontal, badgeCount >= 10 ? 7 : 0)
                    .background(UsTwoPaperPalette.wine)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(badgeCount > 0 ? "\(title), \(badgeCount) chưa đọc" : title)
    }
}

/// Rich multi-layer SwiftUI Canvas/Shape fallback artwork matching the exact 5 gouache illustrations in 05-Hai-dua.png
/// (used only if PNG asset is unavailable; zero SF Symbols).
private struct V6PaintedFallbackArtwork: View {
    let kind: UsTwoV6ArtworkKind

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            switch kind {
            case .album:
                // Back Polaroid (misty lake, tilted +8 deg)
                ctx.drawLayer { layer in
                    layer.translateBy(x: w * 0.62, y: h * 0.56)
                    layer.rotate(by: .degrees(8))
                    let card = CGRect(x: -w * 0.28, y: -h * 0.30, width: w * 0.56, height: h * 0.62)
                    layer.fill(Path(roundedRect: card, cornerRadius: 3), with: .color(Color(red: 0.96, green: 0.93, blue: 0.87)))
                    layer.stroke(Path(roundedRect: card, cornerRadius: 3), with: .color(Color(red: 0.72, green: 0.66, blue: 0.58)), lineWidth: 1)
                    let pic = CGRect(x: card.minX + 4, y: card.minY + 4, width: card.width - 8, height: card.height * 0.66)
                    layer.fill(Path(pic), with: .color(Color(red: 0.72, green: 0.82, blue: 0.84)))
                    var hill = Path()
                    hill.move(to: CGPoint(x: pic.minX, y: pic.maxY))
                    hill.addLine(to: CGPoint(x: pic.minX + pic.width * 0.35, y: pic.minY + pic.height * 0.45))
                    hill.addLine(to: CGPoint(x: pic.maxX, y: pic.minY + pic.height * 0.65))
                    hill.addLine(to: CGPoint(x: pic.maxX, y: pic.maxY))
                    hill.closeSubpath()
                    layer.fill(hill, with: .color(Color(red: 0.48, green: 0.58, blue: 0.52)))
                }
                // Front Polaroid (pink bougainvillea on yellow wall, tilted -8 deg)
                ctx.drawLayer { layer in
                    layer.translateBy(x: w * 0.38, y: h * 0.50)
                    layer.rotate(by: .degrees(-8))
                    let card = CGRect(x: -w * 0.30, y: -h * 0.33, width: w * 0.60, height: h * 0.66)
                    layer.fill(Path(roundedRect: card, cornerRadius: 3), with: .color(Color(red: 0.99, green: 0.97, blue: 0.93)))
                    layer.stroke(Path(roundedRect: card, cornerRadius: 3), with: .color(Color(red: 0.70, green: 0.63, blue: 0.54)), lineWidth: 1)
                    let pic = CGRect(x: card.minX + 4, y: card.minY + 4, width: card.width - 8, height: card.height * 0.68)
                    layer.fill(Path(pic), with: .color(Color(red: 0.89, green: 0.82, blue: 0.63)))
                    // Green foliage & magenta blossoms
                    for (dx, dy, r, isPink) in [(0.25, 0.32, 4.5, true), (0.45, 0.25, 5.0, true), (0.62, 0.42, 4.2, true), (0.35, 0.50, 4.0, false), (0.55, 0.28, 3.8, false)] {
                        let c = CGRect(x: pic.minX + pic.width * dx - r, y: pic.minY + pic.height * dy - r, width: r * 2, height: r * 2)
                        layer.fill(Path(ellipseIn: c), with: .color(isPink ? Color(red: 0.84, green: 0.24, blue: 0.45) : Color(red: 0.34, green: 0.52, blue: 0.32)))
                    }
                }

            case .journal:
                // Olive clothbound hardcover book with gold leaf & burgundy ribbon
                let bookRect = CGRect(x: w * 0.16, y: h * 0.14, width: w * 0.66, height: h * 0.72)
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: w * 0.44, y: h * 0.80))
                ribbon.addLine(to: CGPoint(x: w * 0.54, y: h * 0.80))
                ribbon.addLine(to: CGPoint(x: w * 0.56, y: h * 0.96))
                ribbon.addLine(to: CGPoint(x: w * 0.49, y: h * 0.91))
                ribbon.addLine(to: CGPoint(x: w * 0.42, y: h * 0.96))
                ribbon.closeSubpath()
                ctx.fill(ribbon, with: .color(Color(red: 0.55, green: 0.08, blue: 0.15)))

                // Cream page edge block
                let pages = CGRect(x: bookRect.minX + 5, y: bookRect.maxY - 9, width: bookRect.width - 7, height: 8)
                ctx.fill(Path(roundedRect: pages, cornerRadius: 2), with: .color(Color(red: 0.95, green: 0.91, blue: 0.83)))

                // Olive cover
                let cover = CGRect(x: bookRect.minX, y: bookRect.minY, width: bookRect.width, height: bookRect.height - 6)
                ctx.fill(Path(roundedRect: cover, cornerRadius: 6), with: .color(Color(red: 0.39, green: 0.44, blue: 0.30)))
                ctx.stroke(Path(roundedRect: cover, cornerRadius: 6), with: .color(Color(red: 0.25, green: 0.29, blue: 0.19)), lineWidth: 1.2)

                // Spine ridge
                let spine = CGRect(x: cover.minX, y: cover.minY, width: 9, height: cover.height)
                ctx.fill(Path(roundedRect: spine, cornerRadius: 4), with: .color(Color(red: 0.30, green: 0.35, blue: 0.22)))

                // Gold botanical sprig
                var stem = Path()
                stem.move(to: CGPoint(x: cover.midX + 2, y: cover.maxY - 12))
                stem.addQuadCurve(to: CGPoint(x: cover.midX + 6, y: cover.minY + 11), control: CGPoint(x: cover.midX, y: cover.midY))
                ctx.stroke(stem, with: .color(Color(red: 0.84, green: 0.74, blue: 0.47)), lineWidth: 1.4)
                for (dx, dy) in [(-4.0, -4.0), (5.0, -6.0), (-5.0, 4.0), (5.0, 2.0)] {
                    let leaf = CGRect(x: cover.midX + 3 + dx, y: cover.midY + dy, width: 6, height: 3.5)
                    ctx.fill(Path(ellipseIn: leaf), with: .color(Color(red: 0.84, green: 0.74, blue: 0.47)))
                }

            case .letters:
                // Cream textured paper envelope with burgundy wax seal
                let envRect = CGRect(x: w * 0.08, y: h * 0.22, width: w * 0.84, height: h * 0.56)
                ctx.fill(Path(roundedRect: envRect, cornerRadius: 4), with: .color(Color(red: 0.96, green: 0.91, blue: 0.82)))
                ctx.stroke(Path(roundedRect: envRect, cornerRadius: 4), with: .color(Color(red: 0.76, green: 0.68, blue: 0.56)), lineWidth: 1.2)
                var flap = Path()
                flap.move(to: CGPoint(x: envRect.minX + 2, y: envRect.minY + 2))
                flap.addLine(to: CGPoint(x: envRect.midX, y: envRect.midY + 6))
                flap.addLine(to: CGPoint(x: envRect.maxX - 2, y: envRect.minY + 2))
                ctx.stroke(flap, with: .color(Color(red: 0.74, green: 0.65, blue: 0.53)), lineWidth: 1.1)
                // Burgundy wax seal
                let seal = CGRect(x: envRect.midX - 8.5, y: envRect.midY - 3, width: 17, height: 17)
                ctx.fill(Path(ellipseIn: seal), with: .color(Color(red: 0.55, green: 0.08, blue: 0.15)))
                ctx.stroke(Path(ellipseIn: seal.insetBy(dx: 2.5, dy: 2.5)), with: .color(Color(red: 0.75, green: 0.30, blue: 0.35)), lineWidth: 0.8)

            case .calendar:
                // Desk flip calendar with terracotta top band & 4 rings
                let body = CGRect(x: w * 0.14, y: h * 0.22, width: w * 0.72, height: h * 0.62)
                ctx.fill(Path(roundedRect: body, cornerRadius: 5), with: .color(Color(red: 0.97, green: 0.93, blue: 0.86)))
                ctx.stroke(Path(roundedRect: body, cornerRadius: 5), with: .color(Color(red: 0.70, green: 0.58, blue: 0.48)), lineWidth: 1.2)
                let header = CGRect(x: body.minX, y: body.minY, width: body.width, height: body.height * 0.28)
                ctx.fill(Path(roundedRect: header, cornerRadius: 4), with: .color(Color(red: 0.58, green: 0.18, blue: 0.16)))
                for i in 0..<4 {
                    let rx = body.minX + 8 + CGFloat(i) * ((body.width - 20) / 3.0)
                    let ring = CGRect(x: rx, y: body.minY - 5, width: 5, height: 10)
                    ctx.stroke(Path(roundedRect: ring, cornerRadius: 2.5), with: .color(Color(red: 0.44, green: 0.22, blue: 0.16)), lineWidth: 1.8)
                }
                for row in 0..<3 {
                    for col in 0..<4 {
                        let dot = CGRect(x: body.minX + 8 + CGFloat(col) * 8.5, y: header.maxY + 6 + CGFloat(row) * 7, width: 3.5, height: 3.5)
                        ctx.fill(Path(ellipseIn: dot), with: .color(Color(red: 0.68, green: 0.58, blue: 0.50)))
                    }
                }

            case .fun:
                // Curled-up sleeping ginger tabby cat
                let body = CGRect(x: w * 0.10, y: h * 0.34, width: w * 0.78, height: h * 0.46)
                ctx.fill(Path(ellipseIn: body), with: .color(Color(red: 0.87, green: 0.56, blue: 0.30)))
                ctx.stroke(Path(ellipseIn: body), with: .color(Color(red: 0.66, green: 0.38, blue: 0.18)), lineWidth: 1)
                let head = CGRect(x: w * 0.54, y: h * 0.34, width: w * 0.30, height: h * 0.30)
                ctx.fill(Path(ellipseIn: head), with: .color(Color(red: 0.91, green: 0.61, blue: 0.34)))
                // Ears
                var ear1 = Path()
                ear1.move(to: CGPoint(x: head.minX + 3, y: head.minY + 4))
                ear1.addLine(to: CGPoint(x: head.minX + 5, y: head.minY - 5))
                ear1.addLine(to: CGPoint(x: head.minX + 11, y: head.minY + 2))
                ear1.closeSubpath()
                ctx.fill(ear1, with: .color(Color(red: 0.82, green: 0.48, blue: 0.24)))
                // Closed sleeping eyes
                var eye = Path()
                eye.move(to: CGPoint(x: head.minX + 5, y: head.midY + 1))
                eye.addQuadCurve(to: CGPoint(x: head.minX + 12, y: head.midY + 1), control: CGPoint(x: head.minX + 8.5, y: head.midY + 4))
                ctx.stroke(eye, with: .color(Color(red: 0.32, green: 0.18, blue: 0.12)), lineWidth: 1.3)
                // Tabby stripes
                for dx in [0.24, 0.34, 0.44] {
                    var st = Path()
                    st.move(to: CGPoint(x: w * dx, y: body.minY + 3))
                    st.addQuadCurve(to: CGPoint(x: w * dx - 2, y: body.midY + 2), control: CGPoint(x: w * dx + 3, y: body.minY + 10))
                    ctx.stroke(st, with: .color(Color(red: 0.68, green: 0.36, blue: 0.16)), lineWidth: 1.5)
                }
            }
        }
    }
}
