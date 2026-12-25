#if USTWO_PREVIEW
import SwiftUI

/// Floating compact badge ("Bản thử · An" / "Bản thử · Bình") visible across all 5 tabs in UsTwoPreview ONLY.
/// Never compiled into UsTwoCore or UsTwoFull (guarded by #if USTWO_PREVIEW).
public struct PreviewFloatingOverlay: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showControlPanel = false
    @State private var showCompanionSim = false
    @State private var currentRole: PreviewRole = .an
    @State private var forceDarkMode = false

    public init() {}

    public var body: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    showControlPanel = true
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(currentRole == .an ? UsTwoTheme.accent : Color.orange).frame(width: 8, height: 8)
                        Text("Bản thử · \(currentRole.displayName)")
                            .font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(UsTwoTheme.accent.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                }
                .accessibilityIdentifier("preview_control_pill")
                .padding(.trailing, 14)
                .padding(.top, 4)
            }
            Spacer()
        }
        .preferredColorScheme(forceDarkMode ? .dark : nil)
        .sheet(isPresented: $showControlPanel) {
            PreviewControlPanelSheet(
                currentRole: $currentRole,
                forceDarkMode: $forceDarkMode,
                onOpenCompanionSim: {
                    showControlPanel = false
                    showCompanionSim = true
                }
            )
        }
        .sheet(isPresented: $showCompanionSim) {
            SimulatedCompanionsSheet()
        }
        .task {
            if let gw = env.gateway as? PreviewBackendGateway {
                currentRole = await gw.store.activeRole
            }
        }
    }
}

private struct PreviewControlPanelSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Binding var currentRole: PreviewRole
    @Binding var forceDarkMode: Bool
    let onOpenCompanionSim: () -> Void

    @State private var autoReply = false
    @State private var offlineSelf = false
    @State private var showResetConfirm = false
    @State private var statusNote: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Vai đang thao tác (giữ nguyên dữ liệu, tách riêng nháp & ghi chú)") {
                    Picker("Đổi vai 1 chạm", selection: $currentRole) {
                        Text("An (A)").tag(PreviewRole.an)
                        Text("Bình (B)").tag(PreviewRole.binh)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: currentRole) { _, newRole in
                        Task { await switchRole(to: newRole) }
                    }

                    Toggle("Tự phản hồi giả lập (mặc định tắt)", isOn: $autoReply)
                        .onChange(of: autoReply) { _, val in
                            Task { await setAutoReply(val) }
                        }
                    Toggle("Chế độ tối (Dark Mode)", isOn: $forceDarkMode)
                    Toggle("Mất mạng vai hiện tại", isOn: $offlineSelf)
                        .onChange(of: offlineSelf) { _, val in
                            Task { await setOffline(val) }
                        }
                }

                Section("Tua đồng hồ ảo (thư hẹn giờ, trực tiếp GPS, trạng thái)") {
                    HStack(spacing: 8) {
                        timeButton("+30s", seconds: 30)
                        timeButton("+15p", seconds: 900)
                        timeButton("+2g", seconds: 7200)
                        timeButton("+1n", seconds: 86400)
                    }
                    if let clock = env.clock as? FixedClock {
                        Text("Giờ ảo hiện tại: \(clock.now.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Đi nhanh đến màn hình & Mô phỏng Widget / Notify") {
                    Button("Mở mô phỏng WidgetKit / Scriptable / UsTwo Notify") {
                        onOpenCompanionSim()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(UsTwoTheme.accent)

                    HStack {
                        routeChip("Trang chủ", .home)
                        routeChip("Bản đồ", .map)
                        routeChip("Chụp", .capture)
                        routeChip("Chat", .chat)
                        routeChip("Hai đứa", .us)
                    }
                    Button("Quay về trạng thái Đã ghép (bỏ qua onboarding)") {
                        Task { await applyScenario(.paired) }
                    }
                }

                Section("Kịch bản kiểm thử nhanh") {
                    ForEach(PreviewScenario.allCases) { sc in
                        Button(sc.rawValue) {
                            Task { await applyScenario(sc) }
                        }
                    }
                }

                Section {
                    Button("Khôi phục toàn bộ dữ liệu mẫu ban đầu", role: .destructive) {
                        showResetConfirm = true
                    }
                }

                if let statusNote {
                    Section {
                        Text(statusNote).font(.caption).foregroundStyle(UsTwoTheme.accent)
                    }
                }
            }
            .navigationTitle("Bảng điều khiển Bản thử")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { dismiss() } }
            }
            .confirmationDialog("Đặt lại dữ liệu bản thử?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Xác nhận đặt lại", role: .destructive) {
                    Task { await resetAll() }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Mọi tác vụ tự phản hồi đang chờ sẽ bị hủy và dữ liệu mẫu sẽ trở về trạng thái ban đầu.")
            }
        }
    }

    private func timeButton(_ label: String, seconds: TimeInterval) -> some View {
        Button(label) {
            if let clock = env.clock as? FixedClock {
                clock.advance(by: seconds)
                env.locationService.checkLiveExpiryIfNeeded()
                Task { await env.refreshDelta() }
                statusNote = "Đã tua đồng hồ ảo \(label)."
            }
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
    }

    private func routeChip(_ title: String, _ tab: MainTab) -> some View {
        Button(title) {
            env.authRoute = .ready
            env.selectedTab = tab
            dismiss()
        }
        .font(.caption2.weight(.semibold))
        .buttonStyle(.bordered)
    }

    private func switchRole(to role: PreviewRole) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.setActiveRole(role)
        env.activeUserId = role.userId
        env.replyingToMessage = nil
        env.messages = []
        env.lastSeq = 0
        await env.verifyDeviceAndLoadCouple()
        statusNote = "Đã chuyển sang vai \(role.fullLabel)."
    }

    private func setAutoReply(_ enabled: Bool) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.setAutoReply(enabled)
    }

    private func setOffline(_ offline: Bool) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.setRoleOffline(currentRole, offline: offline)
    }

    private func applyScenario(_ sc: PreviewScenario) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.applyScenario(sc)
        env.messages = []
        env.lastSeq = 0
        await env.verifyDeviceAndLoadCouple()
        statusNote = "Đã áp dụng kịch bản: \(sc.rawValue)."
    }

    private func resetAll() async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.resetToSeed(scenario: .paired)
        currentRole = .an
        autoReply = false
        offlineSelf = false
        env.activeUserId = PreviewRole.an.userId
        env.messages = []
        env.lastSeq = 0
        await env.verifyDeviceAndLoadCouple()
        statusNote = "Đã khôi phục dữ liệu mẫu nguyên tử."
    }
}

extension PreviewWorldStore {
    func setAutoReply(_ val: Bool) { autoReplyEnabled = val }
    func setRoleOffline(_ role: PreviewRole, offline: Bool) {
        if offline { offlineRoles.insert(role) } else { offlineRoles.remove(role) }
    }
}

/// In-app simulation of WidgetKit, Scriptable & UsTwo Notify (clearly labeled "Mô phỏng", Section 4).
private struct SimulatedCompanionsSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("Các khung bên dưới là BẢN MÔ PHỎNG trên Simulator (dùng chung mô hình WidgetSnapshot và payload kín đáo của ứng dụng chính).")
                        .font(.caption).foregroundStyle(.secondary)

                    let eligibleMoment = env.moments.first {
                        WidgetSnapshot.canDisplayMomentOnWidget(
                            isMomentNotChatOnly: true,
                            senderAllowedWidget: $0.allowWidget,
                            receiverEnabledWidget: env.sharingSettings.allowWidgetPhotos,
                            isRecalled: $0.recalledAt != nil,
                            isOneTime: false
                        )
                    }

                    // Simulated WidgetKit card
                    VStack(alignment: .leading, spacing: 8) {
                        Label("WidgetKit • Mô phỏng", systemImage: "square.grid.2x2.fill").font(.headline)
                        if let m = eligibleMoment {
                            if let data = m.localThumbnailData, let img = UIImage(data: data) {
                                Image(uiImage: img).resizable().scaledToFill().frame(height: 150).clipped().clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            Text(m.caption ?? "Khoảnh khắc").font(.subheadline)
                            Button("Chạm mở khoảnh khắc (ustwo://moment/...)") {
                                env.handleIncomingURL(UsTwoDeepLink.moment(id: m.id).url)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent).tint(UsTwoTheme.accent)
                        } else {
                            Text("Đang ở chế độ kín (chưa có khoảnh khắc hợp lệ hoặc đã tắt hiện ảnh widget).").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .usTwoCard()

                    // Simulated UsTwo Notify Web Push Banner
                    VStack(alignment: .leading, spacing: 8) {
                        Label("UsTwo Notify Web Push • Mô phỏng", systemImage: "bell.badge.fill").font(.headline)
                        Text("Tiêu đề: UsTwo • Nội dung kín: \"Bạn có tin nhắn mới\" (không lộ nội dung hay tọa độ).")
                            .font(.subheadline)
                        HStack {
                            Button("Chạm mở Trò chuyện") {
                                env.handleIncomingURL(UsTwoDeepLink.chat(messageId: nil).url)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                            Button("Thử Deep Link ảnh đã thu hồi") {
                                env.handleIncomingURL(UsTwoDeepLink.moment(id: UUID()).url)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .usTwoCard()
                }
                .padding(16)
            }
            .navigationTitle("Mô phỏng Widget & Notify")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { dismiss() } }
            }
        }
    }
}
#endif
