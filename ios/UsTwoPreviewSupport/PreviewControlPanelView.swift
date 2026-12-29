#if USTWO_PREVIEW
import SwiftUI

/// U56 — Compact, non-obtrusive Preview Control Pill ("Bản thử · An" / "Bản thử · Bình")
/// - Never compiled into UsTwoCore or UsTwoFull (#if USTWO_PREVIEW).
/// - Supports Clean Screenshot Mode (`env.hidePreviewChromeForCapture`) so QA screenshots have zero floating chrome.
public struct PreviewFloatingOverlay: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showControlPanel = false
    @State private var showCompanionSim = false
    @State private var currentRole: PreviewRole = .an

    public init() {}

    public var body: some View {
        VStack {
            HStack {
                Spacer()
                if env.hidePreviewChromeForCapture {
                    // Subtle invisible top-right restore tap target during clean screenshot mode
                    Button {
                        env.hidePreviewChromeForCapture = false
                        showControlPanel = true
                    } label: {
                        Color.clear.frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("preview_control_pill")
                    .accessibilityLabel("Hiện lại bảng điều khiển bản thử")
                } else {
                    Button {
                        showControlPanel = true
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(currentRole == .an ? UsTwoTheme.accent : UsTwoTheme.peach)
                                .frame(width: 7, height: 7)
                            Text("Bản thử · \(currentRole.displayName)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(UsTwoTheme.surface.opacity(0.94))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                    }
                    .accessibilityIdentifier("preview_control_pill")
                    .padding(.trailing, 14)
                    .padding(.top, 4)
                }
            }
            Spacer()
        }
        .sheet(isPresented: $showControlPanel) {
            PreviewControlPanelSheet(
                currentRole: $currentRole,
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
    let onOpenCompanionSim: () -> Void

    @State private var autoReply = false
    @State private var offlineSelf = false
    @State private var showResetConfirm = false
    @State private var statusNote: String?

    var body: some View {
        @Bindable var bindableEnv = env
        NavigationStack {
            Form {
                // Section 1: Role Switch & Visual QA
                Section("Vai thao tác & Giao diện") {
                    Picker("Đổi vai 1 chạm", selection: $currentRole) {
                        Text("An (A)").tag(PreviewRole.an)
                        Text("Bình (B)").tag(PreviewRole.binh)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: currentRole) { _, newRole in
                        Task { await switchRole(to: newRole) }
                    }

                    Toggle("Chế độ tối (Dark Mode)", isOn: $bindableEnv.forceDarkMode)
                        .tint(UsTwoTheme.accent)
                        .accessibilityIdentifier("preview_dark_mode_toggle")

                    Toggle("Ẩn nút Bản thử (chụp ảnh sạch)", isOn: $bindableEnv.hidePreviewChromeForCapture)
                        .tint(UsTwoTheme.accent)
                        .accessibilityIdentifier("preview_hide_chrome_toggle")
                }

                Section("Đăng nhập và ghép đôi") {
                    authScene("Đăng nhập", "login")
                    authScene("Khôi phục mật khẩu", "recovery")
                    authScene("Đăng ký từ lời mời", "registration")
                    authScene("Mời người ấy", "invite")
                    authScene("Đang chờ email", "invite-waiting")
                    authScene("Cần xác nhận thiết bị", "device-replacement")
                    authScene("Xác nhận ghép đôi", "pair-confirm")
                    authScene("Đang chờ người ấy", "pair-waiting")
                    authScene("Lời mời bị từ chối", "pair-declined")
                    authScene("Cặp đôi đã ngắt", "disconnected")
                    authScene("Chờ kết nối lại", "reconnect-waiting")
                    authScene("Kết nối lại bị từ chối", "reconnect-declined")
                    authScene("Ghép đôi thành công", "connected")
                    authScene("Thiết lập cặp đôi", "setup")
                    authScene("Lỗi cần thử lại", "retry")
                    authScene("Tài khoản chưa cấp quyền", "not-provisioned")
                }

                // Section 2: Network & Error Simulation
                Section("Mô phỏng mạng & Đồng hồ ảo") {
                    Toggle("Mất mạng vai hiện tại", isOn: $offlineSelf)
                        .tint(UsTwoTheme.accent)
                        .onChange(of: offlineSelf) { _, val in
                            Task { await setOffline(val) }
                        }

                    Toggle("Tự phản hồi giả lập", isOn: $autoReply)
                        .tint(UsTwoTheme.accent)
                        .onChange(of: autoReply) { _, val in
                            Task { await setAutoReply(val) }
                        }

                    HStack(spacing: 8) {
                        timeButton("+30s", seconds: 30)
                        timeButton("+15p", seconds: 900)
                        timeButton("+2g", seconds: 7200)
                        timeButton("+1n", seconds: 86400)
                    }

                    if let clock = env.clock as? FixedClock {
                        Text("Giờ ảo: \(clock.now.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }

                // Section 3: Quick Mockup Routes (M01–M12) & Companions
                Section("Đi nhanh đến màn hình") {
                    Button("Mở mô phỏng WidgetKit / Scriptable / Notify") {
                        onOpenCompanionSim()
                    }
                    .foregroundStyle(UsTwoTheme.accent)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            tabChip("Trang chủ", .home)
                            tabChip("Bản đồ", .map)
                            tabChip("Chụp", .capture)
                            tabChip("Chat", .chat)
                            tabChip("Hai đứa", .us)
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            usRouteChip("Album", .albumAndMemoryMap)
                            usRouteChip("Nhật ký", .journal)
                            usRouteChip("Thư", .letters)
                            usRouteChip("Widget", .widgetAndNotify)
                            usRouteChip("Câu hỏi", .dailyQuestion)
                            usRouteChip("Trò chơi", .miniGames)
                            usRouteChip("Góc vui", .funHub)
                        }
                    }
                }

                // Section 4: Scenarios
                Section("Kịch bản kiểm thử") {
                    ForEach(PreviewScenario.allCases) { sc in
                        Button(sc.rawValue) {
                            Task { await applyScenario(sc) }
                        }
                    }
                }

                // Section 5: Atomic Reset
                Section {
                    Button("Khôi phục dữ liệu mẫu ban đầu", role: .destructive) {
                        showResetConfirm = true
                    }
                }

                if let statusNote {
                    Section {
                        Text(statusNote)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                }
            }
            .navigationTitle("Bảng điều khiển Bản thử")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { dismiss() } }
            }
            .confirmationDialog("Đặt lại dữ liệu bản thử?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Xác nhận đặt lại", role: .destructive) {
                    Task { await resetAll() }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Mọi dữ liệu tạm sẽ được xóa và khôi phục về trạng thái mẫu ban đầu.")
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

    private func authScene(_ title: String, _ scene: String) -> some View {
        Button(title) {
            env.previewAuthScene(scene)
            dismiss()
        }
        .accessibilityIdentifier("preview_auth_" + scene)
    }

    private func tabChip(_ title: String, _ tab: MainTab) -> some View {
        Button(title) {
            env.authRoute = .ready
            env.selectedTab = tab
            dismiss()
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.bordered)
    }

    private func usRouteChip(_ title: String, _ route: UsRoute) -> some View {
        Button(title) {
            env.authRoute = .ready
            env.usPath = [route]
            env.selectedTab = .us
            dismiss()
        }
        .font(.caption.weight(.medium))
        .buttonStyle(.bordered)
    }

    private func switchRole(to role: PreviewRole) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        env.voiceHaptic.discardVoiceDraft()
#if USTWO_PREVIEW
        env.previewChatComposerState = nil
#endif
        env.syncEngine.purgeAllPendingForUserSwitchOrRevoke()
        await gw.store.setActiveRole(role)
        env.activeUserId = role.userId
        env.replyingToMessage = nil
        env.messages = []
        env.mediaCache = [:]
        env.usPath = []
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
        env.syncEngine.setSimulatedOnline(!offline)
    }

    private func applyScenario(_ sc: PreviewScenario) async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        await gw.store.applyScenario(sc)
        env.moments = []
        env.partnerMoments = []
        env.hasMorePartnerMoments = false
        env.isLoadingPartnerMomentsPage = false
        env.partnerMomentHistoryLoadError = nil
        env.seenMomentIds = []
        env.unseenPartnerMomentCount = 0
        env.selectedHomeMomentId = nil
        env.messages = []
        env.lastSeq = 0
        await env.verifyDeviceAndLoadCouple()
        if sc.rawValue.hasPrefix("C21:") {
            let isOffline = sc == .c21VideoOffline
            await gw.store.setRoleOffline(currentRole, offline: isOffline)
            env.syncEngine.setSimulatedOnline(!isOffline)
        }
#if USTWO_PREVIEW
        switch sc {
        case .t07StickerPicker:
            env.voiceHaptic.discardVoiceDraft()
            env.previewChatComposerState = "stickers"
            env.selectedTab = .chat
        case .t08Recording:
            guard let fixture = Bundle.main.url(forResource: "T08PreviewAudio", withExtension: "wav") else {
                statusNote = "Thiếu fixture âm thanh T08PreviewAudio.wav."
                return
            }
            env.voiceHaptic.discardVoiceDraft()
            env.voiceHaptic.configurePreviewRecording(fileURL: fixture)
            env.previewChatComposerState = "recording"
            env.selectedTab = .chat
        case .t08Playback:
            guard let fixture = Bundle.main.url(forResource: "T08PreviewAudio", withExtension: "wav") else {
                statusNote = "Thiếu fixture âm thanh T08PreviewAudio.wav."
                return
            }
            env.voiceHaptic.discardVoiceDraft()
            env.voiceHaptic.configurePreviewDraft(fileURL: fixture, position: 5, isPlaying: true)
            env.previewChatComposerState = "playback"
            env.selectedTab = .chat
        case .t09MediaPicker:
            env.voiceHaptic.discardVoiceDraft()
            env.previewChatComposerState = "picker"
            env.selectedTab = .chat
        case .t10PhotoComposer:
            env.voiceHaptic.discardVoiceDraft()
            env.previewChatComposerState = "photo"
            env.selectedTab = .chat
        case .t10VideoComposer:
            env.voiceHaptic.discardVoiceDraft()
            env.previewChatComposerState = "video"
            env.selectedTab = .chat
        default:
            env.previewChatComposerState = nil
        }
#endif
        statusNote = "Đã áp dụng kịch bản: \(sc.rawValue)."
    }

    private func resetAll() async {
        guard let gw = env.gateway as? PreviewBackendGateway else { return }
        env.voiceHaptic.stopAllPlayback()
        env.syncEngine.purgeAllPendingForUserSwitchOrRevoke()
        env.syncEngine.setSimulatedOnline(true)
        await gw.store.resetToSeed(scenario: .paired)
        currentRole = .an
        autoReply = false
        offlineSelf = false
        env.activeUserId = PreviewRole.an.userId
        env.messages = []
        env.mediaCache = [:]
        env.usPath = []
        env.lastSeq = 0
        await env.verifyDeviceAndLoadCouple()
        statusNote = "Đã khôi phục dữ liệu mẫu ban đầu."
    }
}

extension PreviewWorldStore {
    func setAutoReply(_ val: Bool) { autoReplyEnabled = val }
    func setRoleOffline(_ role: PreviewRole, offline: Bool) {
        if offline { offlineRoles.insert(role) } else { offlineRoles.remove(role) }
    }
}

/// In-app simulation of WidgetKit, Scriptable & UsTwo Notify.
private struct SimulatedCompanionsSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("Bản mô phỏng trên Simulator dùng chung mô hình WidgetSnapshot và payload kín đáo của ứng dụng chính.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    let eligibleMoment = env.moments.first {
                        WidgetSnapshot.canDisplayMomentOnWidget(
                            isMomentNotChatOnly: true,
                            senderAllowedWidget: $0.allowWidget,
                            receiverEnabledWidget: env.sharingSettings.allowWidgetPhotos,
                            isRecalled: $0.recalledAt != nil,
                            isOneTime: false
                        )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("WidgetKit · Mô phỏng").font(.headline)
                        if let m = eligibleMoment {
                            if let data = m.localThumbnailData ?? env.mediaCache[m.mediaId], let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 160)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            if let cap = m.caption {
                                Text(cap).font(UsTwoTheme.editorialBody(16))
                            }
                            UsTwoPrimaryButton("Mở khoảnh khắc") {
                                env.handleIncomingURL(UsTwoDeepLink.moment(id: m.id).url)
                                dismiss()
                            }
                        } else {
                            Text("Chế độ kín đáo — chưa có ảnh được phép hiển thị.")
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                    .usTwoCard(cornerRadius: 14)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("UsTwo Notify · Mô phỏng").font(.headline)
                        Text("UsTwo · \"Bạn có tin nhắn mới\" (kín đáo, không lộ nội dung hay vị trí).")
                            .font(.subheadline)
                        HStack(spacing: 10) {
                            Button("Mở Chat") {
                                env.handleIncomingURL(UsTwoDeepLink.chat(messageId: nil).url)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                            Button("Mở ảnh đã thu hồi") {
                                env.handleIncomingURL(UsTwoDeepLink.moment(id: UUID()).url)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .usTwoCard(cornerRadius: 14)
                }
                .padding(16)
            }
            .navigationTitle("Mô phỏng Widget & Notify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { dismiss() } }
            }
        }
    }
}
#endif
