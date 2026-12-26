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

                // Group 1: Streamlined partner visibility (removed duplicates already in Widget & Notify)
                Section("\(partner) có thể thấy") {
                    Toggle("Trạng thái Đã xem tin nhắn", isOn: $bindableEnv.sharingSettings.shareReadReceipts)
                        .tint(UsTwoTheme.accent)
                    Toggle("Phần trăm pin & đang sạc", isOn: Binding(
                        get: { env.sharingSettings.shareBattery },
                        set: { enabled in
                            env.sharingSettings.shareBattery = enabled
                            env.sharingSettings.shareCharging = enabled
                        }
                    ))
                    .tint(UsTwoTheme.accent)
                    Toggle("Ẩn góc Phòng chung & Thú cưng", isOn: $bindableEnv.viewerOverrides.hideV2World)
                        .tint(UsTwoTheme.accent)
                }
                .onChange(of: env.sharingSettings) { _, updated in
                    Task { await persistSharingSettings(updated) }
                }
                .onChange(of: env.viewerOverrides.hideV2World) { _, _ in
                    if let cid = env.couple?.id {
                        Task {
                            do {
                                try await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides)
                                syncError = nil
                            } catch {
                                syncError = "Chưa lưu tùy chọn hiển thị: \(error.localizedDescription)"
                            }
                        }
                    }
                }

                // Group 2: App Lock
                Section(
                    header: Text("Khóa ứng dụng"),
                    footer: Text("Khi bật, UsTwo yêu cầu Face ID hoặc mật mã mỗi khi mở lại ứng dụng.")
                ) {
                    Toggle("Khóa bằng Face ID / mật mã", isOn: Binding(
                        get: { env.appLock.isLockEnabled },
                        set: { env.appLock.setLockEnabled($0) }
                    ))
                    .tint(UsTwoTheme.accent)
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
