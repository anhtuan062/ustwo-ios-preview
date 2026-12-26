import SwiftUI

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
            UsTwoHaptics.light()
            action()
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 18)
            .background(UsTwoTheme.accentGradient)
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .shadow(color: UsTwoTheme.accent.opacity(0.28), radius: 10, x: 0, y: 5)
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .disabled(isLoading)
        .opacity(isLoading ? 0.72 : 1.0)
    }
}

public struct UsTwoIconBadge: View {
    let systemName: String
    let tint: Color
    let size: CGFloat

    public init(systemName: String, tint: Color = UsTwoTheme.accent, size: CGFloat = 40) {
        self.systemName = systemName
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(tint.opacity(0.15))
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

public struct UsTwoSectionHeader: View {
    let eyebrow: String?
    let title: String

    public init(eyebrow: String? = nil, title: String) {
        self.eyebrow = eyebrow
        self.title = title
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let eyebrow {
                Text(eyebrow.uppercased())
                    .font(UsTwoTheme.sectionEyebrow)
                    .tracking(1.0)
                    .foregroundStyle(UsTwoTheme.accent)
            }
            Text(title)
                .font(UsTwoTheme.editorialTitle(20))
                .foregroundStyle(UsTwoTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct UsTwoEmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String
    let actionTitle: String?
    let action: (() -> Void)?

    public init(icon: String, title: String, subtitle: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(UsTwoTheme.accentSoft)
                    .frame(width: 72, height: 72)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            .accessibilityHidden(true)

            Text(title)
                .font(UsTwoTheme.editorialTitle(20))
                .multilineTextAlignment(.center)
                .foregroundStyle(UsTwoTheme.textPrimary)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            if let actionTitle, let action {
                UsTwoPrimaryButton(actionTitle, action: action)
                    .frame(maxWidth: 220)
                    .padding(.top, 4)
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
        HStack(spacing: 12) {
            UsTwoIconBadge(systemName: "wifi.slash", tint: UsTwoTheme.statusWarning, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang ngoại tuyến")
                    .font(.subheadline.weight(.semibold))
                if let lastSyncedAt {
                    Text("Đồng bộ cuối lúc \(lastSyncedAt.formatted(date: .omitted, time: .shortened))\(pendingCount > 0 ? " • \(pendingCount) đang chờ gửi" : "")")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text("Chưa có dữ liệu đồng bộ gần đây")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer()
            Button("Thử lại") {
                UsTwoHaptics.light()
                onRetry()
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UsTwoTheme.statusWarning.opacity(0.18))
            .foregroundStyle(UsTwoTheme.statusWarning)
            .clipShape(Capsule())
            .frame(minHeight: UsTwoTheme.minTouchSize)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous)
                .stroke(UsTwoTheme.statusWarning.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: UsTwoTheme.cardShadow, radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

public struct AvatarBadgeView: View {
    let initials: String
    let imageData: Data?
    let size: CGFloat
    let accent: Color
    let showOnlineDot: Bool

    public init(
        initials: String,
        imageData: Data? = nil,
        size: CGFloat = 40,
        accent: Color = UsTwoTheme.accent,
        showOnlineDot: Bool = false
    ) {
        self.initials = initials
        self.imageData = imageData
        self.size = size
        self.accent = accent
        self.showOnlineDot = showOnlineDot
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [accent.opacity(0.30), accent.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Text(initials)
                            .font(.system(size: size * 0.40, weight: .bold, design: .serif))
                            .foregroundStyle(accent)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .stroke(UsTwoTheme.surface, lineWidth: max(2, size * 0.065))
            )
            .shadow(color: accent.opacity(0.22), radius: 6, x: 0, y: 3)

            if showOnlineDot {
                Circle()
                    .fill(UsTwoTheme.statusOnline)
                    .frame(width: max(9, size * 0.26), height: max(9, size * 0.26))
                    .overlay(Circle().stroke(UsTwoTheme.surface, lineWidth: 2))
            }
        }
    }
}
