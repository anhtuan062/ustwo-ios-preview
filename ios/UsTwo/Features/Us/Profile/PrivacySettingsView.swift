import SwiftUI

/// U51 — Quyền riêng tư, Khóa ứng dụng & Thiết bị
/// - Split clearly into 3 human-readable groups: "<Partner> có thể thấy", "Khóa ứng dụng", "Thiết bị & Kết nối".
/// - Inline live location status with one-tap "Dừng ngay" when sharing.
/// - Honest pending/retry error handling when saving privacy changes fails.
public struct PrivacySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showDisconnectConfirm = false
    @State private var showSignOutConfirm = false
    @State private var syncError: String?

    public var body: some View {
        @Bindable var bindableEnv = env
        let partner = env.partnerDisplayLabel

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            Form {
                if let syncError {
                    Section {
                        HStack {
                            Text(syncError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer()
                            Button("Thử lại") {
                                Task { await persistSharingSettings(env.sharingSettings) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                }

                // Group 1: What partner can see
                Section("\(partner) có thể thấy") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Chia sẻ vị trí")
                            Text(env.locationService.sharingMode == .private
                                 ? "Đang tắt (Riêng tư)"
                                 : "Đang bật · \(env.locationService.sharingMode.titleVi)")
                                .font(.caption)
                                .foregroundStyle(env.locationService.sharingMode == .private ? UsTwoTheme.textSecondary : UsTwoTheme.sage)
                        }
                        Spacer()
                        if env.locationService.sharingMode != .private {
                            Button("Dừng ngay") {
                                Task { await env.locationService.stopSharingImmediately(revertToPrevious: false) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }

                    Toggle("Ảnh khoảnh khắc trên Widget", isOn: $bindableEnv.sharingSettings.allowWidgetPhotos)
                        .tint(UsTwoTheme.accent)
                    Toggle("Trạng thái Đã xem tin nhắn", isOn: $bindableEnv.sharingSettings.shareReadReceipts)
                        .tint(UsTwoTheme.accent)
                    Toggle("Phần trăm pin", isOn: $bindableEnv.sharingSettings.shareBattery)
                        .tint(UsTwoTheme.accent)
                    Toggle("Trạng thái đang sạc", isOn: $bindableEnv.sharingSettings.shareCharging)
                        .tint(UsTwoTheme.accent)
                    Toggle("Lần hoạt động gần nhất", isOn: $bindableEnv.sharingSettings.shareLastActive)
                        .tint(UsTwoTheme.accent)
                    Toggle("Hiện xem trước nội dung trong thông báo", isOn: $bindableEnv.sharingSettings.notifyPreview)
                        .tint(UsTwoTheme.accent)
                    Toggle("Ẩn góc Phòng chung, Thú cưng & Trò chơi", isOn: $bindableEnv.viewerOverrides.hideV2World)
                        .tint(UsTwoTheme.accent)
                }
                .onChange(of: env.sharingSettings) { _, updated in
                    Task { await persistSharingSettings(updated) }
                }
                .onChange(of: env.viewerOverrides.hideV2World) { _, _ in
                    if let cid = env.couple?.id {
                        Task { try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides) }
                    }
                }

                // Group 2: App Lock
                Section(
                    header: Text("Khóa ứng dụng"),
                    footer: Text("Khi bật, UsTwo che màn hình trong trình chuyển ứng dụng và yêu cầu mở khóa trước khi mở liên kết từ widget hay thông báo.")
                ) {
                    Toggle("Khóa bằng Face ID / mật mã", isOn: Binding(
                        get: { env.appLock.isLockEnabled },
                        set: { env.appLock.setLockEnabled($0) }
                    ))
                    .tint(UsTwoTheme.accent)
                }

                // Group 3: Device & Pair
                Section("Thiết bị & Kết nối") {
                    HStack {
                        Text("Bản cài đặt")
                        Spacer()
                        Text(env.config.buildFlavor == .full ? "Full (Widget + APNs)" : "Core")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    Button("Mở Cài đặt quyền iPhone") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .foregroundStyle(UsTwoTheme.accent)

                    Button("Đăng xuất iPhone này", role: .destructive) {
                        showSignOutConfirm = true
                    }

                    Button("Ngắt kết nối cặp đôi...", role: .destructive) {
                        showDisconnectConfirm = true
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Quyền riêng tư")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog("Đăng xuất tài khoản?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("Đăng xuất & xóa dữ liệu tạm máy này", role: .destructive) {
                Task { await env.signOut() }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Phiên đăng nhập và ảnh tạm của widget trên iPhone này sẽ bị xóa ngay.")
        }
        .confirmationDialog("Ngắt kết nối cặp đôi?", isPresented: $showDisconnectConfirm, titleVisibility: .visible) {
            Button("Xác nhận ngắt kết nối", role: .destructive) {
                Task { try? await env.disconnectPair() }
            }
            Button("Giữ kết nối", role: .cancel) {}
        } message: {
            Text("Chia sẻ vị trí, tin nhắn mới, thư hẹn giờ và thông báo sẽ dừng ngay. Kỷ niệm cũ không bị xóa tự động.")
        }
    }

    private func persistSharingSettings(_ updated: SharingSettingsDTO) async {
        guard let cid = env.couple?.id else { return }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: updated)
            syncError = nil
            if !updated.allowWidgetPhotos {
                env.widgetStore.wipeAll()
            }
            env.updateWidgetSnapshot()
        } catch {
            syncError = "Chưa đồng bộ thay đổi quyền riêng tư: \(error.localizedDescription)"
        }
    }
}
