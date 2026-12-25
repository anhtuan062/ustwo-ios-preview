import SwiftUI

/// Privacy, Permissions, App Lock, Widget/Notification toggles, Device management & Disconnect Pair (Section 5.1 / 5.5 / AC13).
public struct PrivacySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showDisconnectConfirm = false
    @State private var showSignOutConfirm = false

    public var body: some View {
        @Bindable var env = env
        Form {
            Section("Bảo mật & Khóa ứng dụng") {
                Toggle("Khóa UsTwo bằng Face ID / mật mã", isOn: Binding(
                    get: { env.appLock.isLockEnabled },
                    set: { env.appLock.setLockEnabled($0) }
                ))
                Text("Khi bật, UsTwo tự che màn hình trong danh sách ứng dụng gần đây và yêu cầu mở khóa trước khi đi theo liên kết từ widget hay thông báo.")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }

            Section("Quyền chia sẻ trạng thái & Widget") {
                Toggle("Cho phép hiện ảnh khoảnh khắc trên Widget", isOn: $env.sharingSettings.allowWidgetPhotos)
                Toggle("Chia sẻ trạng thái Đã xem tin nhắn", isOn: $env.sharingSettings.shareReadReceipts)
                Toggle("Chia sẻ phần trăm pin", isOn: $env.sharingSettings.shareBattery)
                Toggle("Chia sẻ trạng thái đang sạc", isOn: $env.sharingSettings.shareCharging)
                Toggle("Chia sẻ lần hoạt động gần nhất", isOn: $env.sharingSettings.shareLastActive)
                Toggle("Ẩn nhóm Thế giới chung (V2.0)", isOn: $env.viewerOverrides.hideV2World)
            }
            .onChange(of: env.sharingSettings) { _, updated in
                if let cid = env.couple?.id {
                    Task {
                        _ = try? await env.gateway.updateSharingSettings(coupleId: cid, settings: updated)
                        if !updated.allowWidgetPhotos {
                            env.widgetStore.wipeAll()
                        }
                        env.updateWidgetSnapshot()
                    }
                }
            }
            .onChange(of: env.viewerOverrides.hideV2World) { _, _ in
                if let cid = env.couple?.id {
                    Task { try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides) }
                }
            }

            Section("Thông báo & Cấu hình build") {
                HStack {
                    Text("Bản cài đặt")
                    Spacer()
                    Text(env.config.buildFlavor == .full ? "Full (Widget + APNs)" : "Core (Chạy không cần Push/Widget)")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Toggle("Hiện xem trước nội dung trong thông báo", isOn: $env.sharingSettings.notifyPreview)
                Button("Cấp quyền thông báo trên iPhone") {
                    Task { _ = await env.notificationService.requestAuthorization() }
                }
                Button("Mở Cài đặt quyền iOS") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            Section("Thiết bị & Kết nối cặp đôi") {
                Button("Đăng xuất iPhone này", role: .destructive) {
                    showSignOutConfirm = true
                }
                Button("Ngắt kết nối cặp đôi...", role: .destructive) {
                    showDisconnectConfirm = true
                }
            }
        }
        .navigationTitle("Quyền riêng tư")
        .confirmationDialog("Đăng xuất tài khoản?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("Đăng xuất & xóa cache máy này", role: .destructive) {
                Task { await env.signOut() }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Phiên thiết bị, token thông báo đẩy và snapshot widget trên máy này sẽ bị xóa ngay.")
        }
        .confirmationDialog("Ngắt kết nối cặp đôi?", isPresented: $showDisconnectConfirm, titleVisibility: .visible) {
            Button("Xác nhận ngắt kết nối", role: .destructive) {
                Task { try? await env.disconnectPair() }
            }
            Button("Giữ kết nối", role: .cancel) {}
        } message: {
            Text("Hành động này sẽ dừng ngay chia sẻ vị trí, chặn nhắn tin mới, hủy lịch giao thư và push đang chờ. Dữ liệu kỷ niệm cũ không bị xóa tự động.")
        }
    }
}
