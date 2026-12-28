import SwiftUI

struct MapPermissionBanner: View {
    let action: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 15
    @ScaledMetric(relativeTo: .footnote) private var detailSize: CGFloat = 13
    @ScaledMetric(relativeTo: .footnote) private var buttonSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "location.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(MapDesignTokens.primary)
                .frame(width: 32)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Cập nhật vị trí nền")
                    .font(.system(size: titleSize, weight: .semibold))
                    .foregroundStyle(MapDesignTokens.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Chọn ‘Luôn luôn’ trong Cài đặt để cập nhật vị trí khi bạn không mở UsTwo.")
                    .font(.system(size: detailSize, weight: .regular))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
            }

            Spacer(minLength: 4)

            Button(action: action) {
                Text("Cài đặt")
                    .font(.system(size: buttonSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .background(MapDesignTokens.primary, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .accessibilityLabel("Mở Cài đặt để cập nhật vị trí nền")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(MapDesignTokens.divider.opacity(0.72), lineWidth: 0.7)
        }
        .shadow(color: .black.opacity(0.10), radius: 9, y: 3)
        .accessibilityElement(children: .contain)
    }
}
