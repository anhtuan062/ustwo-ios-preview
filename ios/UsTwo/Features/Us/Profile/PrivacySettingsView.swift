import SwiftUI

/// S10 — Quyền riêng tư & Khóa ứng dụng
/// - Biên nhận Đã xem và Phần trăm pin/đang sạc đồng bộ độc lập kèm hoàn tác khi lỗi máy chủ.
/// - Tắt khóa ứng dụng yêu cầu xác thực Face ID / Touch ID / mật mã thật.
/// - Không còn tùy chọn Phòng chung / Thú cưng hay hộp thoại đăng xuất trùng lặp (hợp nhất về S06/S07).
public struct PrivacySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var syncError: String?
    @State private var pendingFailedSettings: SharingSettingsDTO?
    @State private var isSavingSharing = false
    @State private var isUpdatingLock = false

    public var body: some View {
        let partner = env.partnerDisplayLabel

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    if let syncError {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Text(syncError)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            Button("Thử lại") {
                                Task { await retrySharingSync() }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        .padding(12)
                        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let lockError = env.appLock.lastAuthError {
                        HStack(spacing: 10) {
                            Image(systemName: "lock.slash")
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Text(lockError)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                        }
                        .padding(12)
                        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(partner) có thể thấy")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                            .textCase(.uppercase)

                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoPaperPalette.divider)

                            Toggle(isOn: Binding(
                                get: { env.sharingSettings.shareReadReceipts },
                                set: { next in
                                    Task {
                                        await updateSharingField(
                                            previous: env.sharingSettings,
                                            mutate: { $0.shareReadReceipts = next }
                                        )
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Trạng thái Đã xem tin nhắn")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Text("Cho \(partner) biết khi bạn đã đọc tin nhắn mới nhất")
                                        .font(.system(size: 13))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                            }
                            .tint(UsTwoPaperPalette.wine)
                            .disabled(isSavingSharing)
                            .padding(.vertical, 12)
                            .frame(minHeight: 62)

                            Divider().overlay(UsTwoPaperPalette.divider)

                            Toggle(isOn: Binding(
                                get: { env.sharingSettings.shareBattery },
                                set: { next in
                                    Task {
                                        await updateSharingField(
                                            previous: env.sharingSettings,
                                            mutate: {
                                                $0.shareBattery = next
                                                $0.shareCharging = next
                                            }
                                        )
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Phần trăm pin & đang sạc")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Text("Hiển thị mức pin hiện tại trên thẻ Bản đồ")
                                        .font(.system(size: 13))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                            }
                            .tint(UsTwoPaperPalette.wine)
                            .disabled(isSavingSharing)
                            .padding(.vertical, 12)
                            .frame(minHeight: 62)

                            Divider().overlay(UsTwoPaperPalette.divider)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Khóa ứng dụng")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                            .textCase(.uppercase)

                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoPaperPalette.divider)

                            Toggle(isOn: Binding(
                                get: { env.appLock.isLockEnabled },
                                set: { next in
                                    guard !isUpdatingLock else { return }
                                    isUpdatingLock = true
                                    Task {
                                        _ = await env.appLock.setLockEnabledWithAuthentication(next)
                                        isUpdatingLock = false
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Khóa bằng \(env.appLock.biometryDisplayName) / mật mã")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Text("Yêu cầu xác thực mỗi khi mở lại UsTwo; tắt khóa cần xác nhận danh tính.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                            }
                            .tint(UsTwoPaperPalette.wine)
                            .disabled(isUpdatingLock)
                            .padding(.vertical, 12)
                            .frame(minHeight: 66)

                            Divider().overlay(UsTwoPaperPalette.divider)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Quyền riêng tư")
        .navigationBarTitleDisplayMode(.large)
        .preferredColorScheme(.light)
    }

    private func updateSharingField(
        previous: SharingSettingsDTO,
        mutate: (inout SharingSettingsDTO) -> Void
    ) async {
        guard let cid = env.couple?.id else { return }
        var next = env.sharingSettings
        if env.locationService.hasConfirmedShareWithPartner {
            next.locationMode = env.locationService.sharingMode
            next.locationPrecision = env.locationService.precision
        }
        mutate(&next)
        env.sharingSettings = next
        isSavingSharing = true
        defer { isSavingSharing = false }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: next)
            env.locationService.syncBaseSharingSettings(next)
            pendingFailedSettings = nil
            syncError = nil
            if !next.allowWidgetPhotos {
                env.widgetStore.wipeAll()
            }
            env.updateWidgetSnapshot()
            UsTwoHaptics.light()
        } catch {
            // Rollback cleanly to the server-confirmed value while keeping user's intended toggle for "Thử lại"
            env.sharingSettings = previous
            pendingFailedSettings = next
            syncError = "Chưa đồng bộ thay đổi quyền riêng tư: \(error.localizedDescription)"
        }
    }

    private func retrySharingSync() async {
        guard let cid = env.couple?.id else { return }
        isSavingSharing = true
        defer { isSavingSharing = false }
        var next = pendingFailedSettings ?? env.sharingSettings
        if env.locationService.hasConfirmedShareWithPartner {
            next.locationMode = env.locationService.sharingMode
            next.locationPrecision = env.locationService.precision
        }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: next)
            env.sharingSettings = next
            env.locationService.syncBaseSharingSettings(next)
            pendingFailedSettings = nil
            syncError = nil
            if !next.allowWidgetPhotos {
                env.widgetStore.wipeAll()
            }
            env.updateWidgetSnapshot()
            UsTwoHaptics.light()
        } catch {
            syncError = "Chưa đồng bộ thay đổi quyền riêng tư: \(error.localizedDescription)"
        }
    }
}
