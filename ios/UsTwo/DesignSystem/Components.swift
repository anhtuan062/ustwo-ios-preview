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
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
            .padding(.horizontal, 16)
            .background(UsTwoTheme.accent)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        }
        .disabled(isLoading)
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
                .font(.system(size: 36))
                .foregroundStyle(UsTwoTheme.accent)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(UsTwoTheme.accent)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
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
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(UsTwoTheme.statusWarning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang ngoại tuyến")
                    .font(.subheadline.weight(.semibold))
                if let lastSyncedAt {
                    Text("Dữ liệu cuối lúc \(lastSyncedAt.formatted(date: .omitted, time: .shortened))\(pendingCount > 0 ? " • \(pendingCount) đang chờ gửi" : "")")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text("Chưa có dữ liệu đồng bộ gần đây")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer()
            Button("Thử lại", action: onRetry)
                .font(.caption.weight(.semibold))
                .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.statusWarning.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

public struct AvatarBadgeView: View {
    let initials: String
    let imageData: Data?
    let size: CGFloat
    let accent: Color

    public init(initials: String, imageData: Data? = nil, size: CGFloat = 40, accent: Color = UsTwoTheme.accent) {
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
                    Circle().fill(accent.opacity(0.22))
                    Text(initials)
                        .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(UsTwoTheme.surface, lineWidth: 2))
    }
}
