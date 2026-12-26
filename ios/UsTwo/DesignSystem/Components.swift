import SwiftUI

/// Solid high-contrast primary button (#953747 white text in Light, #F1A7B2 #231417 text in Dark).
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
                        .font(.body.weight(.medium))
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
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .accessibilityHidden(true)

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

/// Clean circular avatar without fake online indicators (B01).
public struct AvatarBadgeView: View {
    let initials: String
    let imageData: Data?
    let size: CGFloat
    let accent: Color

    public init(
        initials: String,
        imageData: Data? = nil,
        size: CGFloat = 36,
        accent: Color = UsTwoTheme.accent
    ) {
        self.initials = initials
        self.imageData = imageData
        self.size = size
        self.accent = accent
    }

    public var body: some View {
        Group {
            if let imageData, let uiImage = UIImage(data: imageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(UsTwoTheme.surfaceElevated)
                    Text(initials)
                        .font(.system(size: size * 0.42, weight: .semibold, design: .serif))
                        .foregroundStyle(accent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(UsTwoTheme.background, lineWidth: 1.5))
    }
}

/// Hairline editorial navigation row matching M05 / M09 / M12.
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
                    .font(.body)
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
