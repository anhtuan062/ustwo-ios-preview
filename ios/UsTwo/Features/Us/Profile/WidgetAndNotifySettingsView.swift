import SwiftUI
import UIKit

/// N01–N07 — Widget màn hình chính & Thông báo
/// - Live Widget preview loads cold thumbnails via `env.loadMediaThumbnailData`.
/// - Separate WidgetKit / Scriptable purpose selector (`N02`) + split Widget/Notify pairing codes with 6-char clamp, Paste & Clear.
/// - Toggle rollbacks on server failure; foreground notification permission refresh (`scenePhase == .active`).
/// - Strict HTTPS validation for UsTwo Notify URL; never opens unapproved URL on pairing error.
/// - Confirmation dialog + per-row loading lock on grant revocation (`N06`); preserves grants on reload error.
public struct WidgetAndNotifySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeSection = 0 // 0 = Widget iPhone, 1 = Thông báo
    @State private var grants: [CompanionGrantDTO] = []
    @State private var grantsLoadError: String?
    @State private var widgetPairingCode = ""
    @State private var widgetPairingPurpose = "widgetkit" // "widgetkit" | "scriptable"
    @State private var notifyPairingCode = ""
    @State private var isApproving = false
    @State private var isLaunchingOneTapNotify = false
    @State private var showManualWidgetCode = false
    @State private var showManualNotifySetup = false
    @State private var pendingRevokeGrant: CompanionGrantDTO?
    @State private var revokingGrantIds: Set<UUID> = []
    @State private var previewImageData: Data?
    @State private var isRevertingWidgetToggle = false
    @State private var isRevertingNotifyToggle = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?
    @State private var notifySiteURL: String = UserDefaults.standard.string(forKey: "ustwo.notify.site_url") ?? "https://anhtuan062.github.io/ustwo-ios-preview/"

    private var eligiblePreviewMoment: MomentItem? {
        env.moments.first {
            WidgetSnapshot.canDisplayMomentOnWidget(
                isMomentNotChatOnly: true,
                senderAllowedWidget: $0.allowWidget,
                receiverEnabledWidget: env.sharingSettings.allowWidgetPhotos,
                isRecalled: $0.recalledAt != nil,
                isOneTime: false
            )
        }
    }

    public var body: some View {
        @Bindable var bindableEnv = env

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    Text(activeSection == 0 ? "Widget màn hình chính" : "Thông báo khi đóng app")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(UsTwoPaperPalette.wine)

                    Picker("Tiện ích", selection: $activeSection) {
                        Text("Widget iPhone").tag(0)
                        Text("Thông báo").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if activeSection == 0 {
                        widgetPhotoSection(allowWidgetBinding: $bindableEnv.sharingSettings.allowWidgetPhotos)
                    } else {
                        notifyPushSection(previewBinding: $bindableEnv.sharingSettings.notifyPreview)
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .confirmationDialog(
            "Thu hồi kết nối này?",
            isPresented: Binding(
                get: { pendingRevokeGrant != nil },
                set: { if !$0 { pendingRevokeGrant = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Thu hồi", role: .destructive) {
                if let grant = pendingRevokeGrant {
                    pendingRevokeGrant = nil
                    Task { await revokeGrant(grant.id) }
                }
            }
            Button("Hủy", role: .cancel) { pendingRevokeGrant = nil }
        } message: {
            if let grant = pendingRevokeGrant {
                Text("\(labelForType(grant.companionType)) (\(grant.deviceLabel)) sẽ ngừng nhận ảnh hoặc thông báo từ tài khoản của bạn.")
            }
        }
        .task {
            await env.notificationService.refreshStatus()
            await reloadGrants()
            await loadPreviewThumbnailIfNeeded()
        }
        .onChange(of: eligiblePreviewMoment?.id) { _, _ in
            Task { await loadPreviewThumbnailIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await env.notificationService.refreshStatus() }
            }
        }
        .refreshable {
            await env.notificationService.refreshStatus()
            await reloadGrants()
            await loadPreviewThumbnailIfNeeded()
        }
    }

    // MARK: - Tab 1: Widget iPhone (N01–N02)

    private func widgetPhotoSection(allowWidgetBinding: Binding<Bool>) -> some View {
        let partner = env.partnerDisplayLabel
        let widgetGrants = grants.filter { $0.companionType == "widgetkit" || $0.companionType == "scriptable" }

        return VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 8) {
                ZStack {
                    if let m = eligiblePreviewMoment,
                       let data = m.localThumbnailData ?? env.mediaCache[m.mediaId] ?? previewImageData,
                       let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 162, height: 162)
                            .clipped()
                    } else {
                        ZStack {
                            UsTwoPaperPalette.controlFill
                            VStack(spacing: 6) {
                                Image(systemName: "photo")
                                    .font(.title3)
                                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                Text(env.sharingSettings.allowWidgetPhotos ? "Chưa có ảnh mới" : "Đang ẩn ảnh")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            }
                        }
                        .frame(width: 162, height: 162)
                    }
                }
                .frame(width: 162, height: 162)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
                )

                Text("Xem trước Widget (Ảnh của \(partner))")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                Divider().overlay(UsTwoPaperPalette.divider)
                Toggle(isOn: allowWidgetBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hiện ảnh của \(partner)")
                            .font(.body)
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        Text("Tự động hiển thị khoảnh khắc mới nhất lên Widget.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                }
                .tint(UsTwoPaperPalette.wine)
                .padding(.vertical, 8)
                .onChange(of: env.sharingSettings.allowWidgetPhotos) { oldVal, newVal in
                    guard !isRevertingWidgetToggle else { return }
                    Task { await saveAllowWidgetToggle(newVal: newVal, previousVal: oldVal) }
                }
                Divider().overlay(UsTwoPaperPalette.divider)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    Text("Kích hoạt Widget 1 chạm")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                }

                if env.config.buildFlavor != .full {
                    Text("Lưu ý: Bạn đang cài bản Core chưa có Widget. Hãy cài file UsTwo-Full-unsigned.ipa qua iloader để dùng Widget.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.statusWarning)
                }

                guideStep(number: "1", text: "Ra Màn hình chính iPhone → nhấn giữ khoảng trống → bấm dấu + góc trên trái → tìm UsTwo và thêm Widget cỡ Nhỏ hoặc Vừa.")
                guideStep(number: "2", text: "Chạm 1 lần vào Widget vừa thêm → UsTwo sẽ tự mở lên và kích hoạt ngay, không cần dán URL hay gõ mã.")

                Button {
                    env.reloadWidgetsIfEnabled()
                    UsTwoHaptics.success()
                    feedbackMessage = "Đã gửi lệnh làm mới Widget lên Màn hình chính."
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                        Text("Làm mới Widget ngay")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(UsTwoPaperPalette.wineSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            // N02: Explicit WidgetKit vs Scriptable purpose selector
            DisclosureGroup("Nhập mã thủ công nếu cần", isExpanded: $showManualWidgetCode) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Loại kết nối", selection: $widgetPairingPurpose) {
                        Text("Widget iPhone").tag("widgetkit")
                        Text("Scriptable").tag("scriptable")
                    }
                    .pickerStyle(.segmented)

                    inlinePairingApprovalCard(
                        title: widgetPairingPurpose == "scriptable"
                            ? "Mã 6 ký tự từ Scriptable"
                            : "Mã 6 ký tự từ Widget iPhone",
                        code: $widgetPairingCode,
                        purpose: widgetPairingPurpose
                    )
                }
                .padding(.top, 8)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(UsTwoPaperPalette.textSecondary)
            .padding(.horizontal, 4)

            if let grantsLoadError {
                grantsErrorRow(grantsLoadError)
            }

            if !widgetGrants.isEmpty {
                connectedGrantsList(title: "Widget đang kết nối", items: widgetGrants)
            }
        }
    }

    // MARK: - Tab 2: Thông báo trên iPhone & khi đóng app (N03–N06)

    private func notifyPushSection(previewBinding: Binding<Bool>) -> some View {
        let notifyGrants = grants.filter { $0.companionType == "notify" }
        let localStatus = env.notificationService.authorizationStatus

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: localStatus == .authorized ? "bell.badge.fill" : "bell.fill")
                        .foregroundStyle(localStatus == .authorized ? UsTwoTheme.sage : UsTwoPaperPalette.wine)
                    Text("Thông báo nhắc lịch trên iPhone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    Spacer()
                    Text(localStatus == .authorized ? "Đã bật" : (localStatus == .denied ? "Đang tắt" : "Chưa bật"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(localStatus == .authorized ? UsTwoTheme.sage : UsTwoPaperPalette.textSecondary)
                }

                Text("Cho phép UsTwo gửi thông báo nhắc lịch hẹn, kỷ niệm và sinh nhật ngay trên iPhone.")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    .lineSpacing(2)

                if localStatus == .denied {
                    Button {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            openURL(settingsURL)
                        }
                    } label: {
                        HStack {
                            Image(systemName: "gearshape")
                            Text("Mở Cài đặt iPhone để bật lại thông báo")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(UsTwoPaperPalette.wineSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if localStatus != .authorized {
                    UsTwoPrimaryButton("Bật quyền thông báo ngay") {
                        Task {
                            let ok = await env.notificationService.requestAuthorization()
                            feedbackMessage = ok
                                ? "Đã bật quyền thông báo trên iPhone thành công!"
                                : "Bạn chưa cho phép thông báo. Có thể bật lại trong Cài đặt iPhone."
                        }
                    }
                }
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "safari.fill")
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    Text("Thông báo khi đóng app — UsTwo Notify")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                }

                Text("Nhận thông báo tin nhắn và khoảnh khắc mới khi đóng app bằng Web Push miễn phí của Safari iOS, tự động kết nối không cần gõ mã.")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    .lineSpacing(2)

                UsTwoPrimaryButton("Mở UsTwo Notify tự kết nối", isLoading: isLaunchingOneTapNotify) {
                    Task { await launchPreApprovedNotify() }
                }
                .disabled(isLaunchingOneTapNotify)

                guideStep(number: "1", text: "Bấm nút trên để mở Safari với liên kết đã duyệt sẵn → chọn Chia sẻ → Thêm vào Màn hình chính.")
                guideStep(number: "2", text: "Mở biểu tượng UsTwo Notify ngoài Màn hình chính rồi bấm Bật thông báo là xong.")
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            VStack(spacing: 0) {
                Divider().overlay(UsTwoPaperPalette.divider)
                Toggle("Hiện nội dung tin nhắn trong thông báo", isOn: previewBinding)
                    .tint(UsTwoPaperPalette.wine)
                    .padding(.vertical, 10)
                    .onChange(of: env.sharingSettings.notifyPreview) { oldVal, newVal in
                        guard !isRevertingNotifyToggle else { return }
                        Task { await saveNotifyPreviewToggle(newVal: newVal, previousVal: oldVal) }
                    }
                Divider().overlay(UsTwoPaperPalette.divider)
            }

            DisclosureGroup("Cài đặt nâng cao hoặc nhập mã thủ công", isExpanded: $showManualNotifySetup) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Đường dẫn trang UsTwo Notify (HTTPS)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        TextField("https://anhtuan062.github.io/ustwo-ios-preview/", text: $notifySiteURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.footnote.monospaced())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(UsTwoPaperPalette.background)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(
                                isValidHTTPSURL(notifySiteURL) ? UsTwoPaperPalette.divider : UsTwoTheme.statusDanger,
                                lineWidth: 1
                            ))
                            .onChange(of: notifySiteURL) { _, newVal in
                                let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                                if isValidHTTPSURL(trimmed) {
                                    UserDefaults.standard.set(trimmed, forKey: "ustwo.notify.site_url")
                                }
                            }
                        if !isValidHTTPSURL(notifySiteURL) {
                            Text("Đường dẫn phải bắt đầu bằng https:// và hợp lệ.")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }
                    }
                    inlinePairingApprovalCard(
                        title: "Nhập mã 6 ký tự từ UsTwo Notify",
                        code: $notifyPairingCode,
                        purpose: "notify"
                    )
                }
                .padding(.top, 8)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(UsTwoPaperPalette.textSecondary)
            .padding(.horizontal, 4)

            if let grantsLoadError {
                grantsErrorRow(grantsLoadError)
            }

            if !notifyGrants.isEmpty {
                connectedGrantsList(title: "Thiết bị đang nhận thông báo", items: notifyGrants)
            }
        }
    }

    private func grantsErrorRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text("Chưa làm mới được danh sách thiết bị: \(message)")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.statusDanger)
            Spacer()
            Button("Thử lại") { Task { await reloadGrants() } }
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
        }
    }

    private func guideStep(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(UsTwoPaperPalette.wine)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sanitizePairingCode(_ raw: String) -> String {
        let allowed = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return String(allowed.prefix(6))
    }

    private func inlinePairingApprovalCard(title: String, code: Binding<String>, purpose: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.textPrimary)

            HStack(spacing: 8) {
                TextField("VD: A7K9M2", text: Binding(
                    get: { code.wrappedValue },
                    set: { code.wrappedValue = sanitizePairingCode($0) }
                ))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.title3.monospaced().weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(UsTwoPaperPalette.background)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 1))

                if code.wrappedValue.isEmpty {
                    Button("Dán") {
                        if let clip = UIPasteboard.general.string {
                            code.wrappedValue = sanitizePairingCode(clip)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(UsTwoPaperPalette.wineSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Button {
                        code.wrappedValue = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .frame(width: 40, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Xóa mã vừa nhập")
                }
            }

            UsTwoPrimaryButton("Duyệt kết nối", isLoading: isApproving) {
                Task { await approveCode(code: code, purpose: purpose) }
            }
            .disabled(isApproving || code.wrappedValue.count < 6)
        }
        .usTwoCard(cornerRadius: 16, padding: 14)
    }

    private func connectedGrantsList(title: String, items: [CompanionGrantDTO]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.textSecondary)

            Divider().overlay(UsTwoPaperPalette.divider)
            ForEach(items) { grant in
                let isRevoking = revokingGrantIds.contains(grant.id)
                let isExpired = grant.expiresAt < env.clock.now
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("\(labelForType(grant.companionType)) · \(grant.deviceLabel)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            Text(isExpired ? "Hết hạn" : "Đang hoạt động")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(isExpired ? UsTwoTheme.statusWarning : UsTwoTheme.sage)
                        }
                        if let used = grant.lastUsedAt {
                            Text("Cập nhật cuối: \(used.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        } else {
                            Text("Hết hạn: \(grant.expiresAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption2)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }
                    Spacer()
                    if isRevoking {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Thu hồi", role: .destructive) {
                            pendingRevokeGrant = grant
                        }
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 36)
                    }
                }
                .padding(.vertical, 8)
                Divider().overlay(UsTwoPaperPalette.divider)
            }
        }
    }

    // MARK: - Actions

    private func isValidHTTPSURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    private func labelForType(_ type: String) -> String {
        switch type {
        case "widgetkit": return "Widget iPhone"
        case "scriptable": return "Scriptable"
        case "notify": return "UsTwo Notify"
        default: return type
        }
    }

    private func loadPreviewThumbnailIfNeeded() async {
        guard let m = eligiblePreviewMoment else {
            previewImageData = nil
            return
        }
        if let cached = m.localThumbnailData ?? env.mediaCache[m.mediaId] {
            previewImageData = cached
            return
        }
        previewImageData = await env.loadMediaThumbnailData(mediaId: m.mediaId)
    }

    private func reloadGrants() async {
        do {
            let fetched = try await env.gateway.listCompanionGrants()
            grants = fetched
            grantsLoadError = nil
        } catch {
            grantsLoadError = error.localizedDescription
        }
    }

    private func saveAllowWidgetToggle(newVal: Bool, previousVal: Bool) async {
        guard let cid = env.couple?.id else { return }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: env.sharingSettings)
            if !newVal { env.widgetStore.wipeAll() }
            env.updateWidgetSnapshot()
            errorMessage = nil
        } catch {
            isRevertingWidgetToggle = true
            env.sharingSettings.allowWidgetPhotos = previousVal
            isRevertingWidgetToggle = false
            errorMessage = "Chưa lưu được cài đặt widget: \(error.localizedDescription)"
        }
    }

    private func saveNotifyPreviewToggle(newVal: Bool, previousVal: Bool) async {
        guard let cid = env.couple?.id else { return }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: env.sharingSettings)
            errorMessage = nil
        } catch {
            isRevertingNotifyToggle = true
            env.sharingSettings.notifyPreview = previousVal
            isRevertingNotifyToggle = false
            errorMessage = "Chưa lưu được cài đặt xem trước thông báo: \(error.localizedDescription)"
        }
    }

    private func launchPreApprovedNotify() async {
        guard !isLaunchingOneTapNotify else { return }
        isLaunchingOneTapNotify = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isLaunchingOneTapNotify = false }

        let baseSite = notifySiteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidHTTPSURL(baseSite) else {
            errorMessage = "Đường dẫn UsTwo Notify phải là liên kết HTTPS hợp lệ."
            return
        }

        guard let supaURL = env.config.supabaseURL else {
            errorMessage = "Bản xem trước ngoại tuyến chưa kết nối máy chủ UsTwo Notify."
            return
        }

        let cleanSite = baseSite.split(separator: "#").first.map(String.init) ?? baseSite
        let apiStr = supaURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        struct StartRes: Decodable {
            let pairing_id: String
            let short_code: String
            let client_secret: String
        }

        do {
            let startURL = supaURL.appendingPathComponent("functions/v1/widget-api/pair/start")
            var req = URLRequest(url: startURL)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "purpose": "notify",
                "device_label": "iPhone UsTwo Notify"
            ])
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                errorMessage = "Máy chủ UsTwo Notify chưa phản hồi. Hãy thử lại hoặc dùng mã thủ công."
                return
            }
            let parsed = try JSONDecoder().decode(StartRes.self, from: data)
            try await env.gateway.approveCompanionPairing(shortCode: parsed.short_code, expectedPurpose: "notify")

            let encApi = apiStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiStr
            let encPid = parsed.pairing_id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? parsed.pairing_id
            let encSec = parsed.client_secret.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? parsed.client_secret
            let targetStr = "\(cleanSite)#api=\(encApi)&pid=\(encPid)&sec=\(encSec)"
            guard let url = URL(string: targetStr) else {
                errorMessage = "Không tạo được liên kết UsTwo Notify hợp lệ."
                return
            }
            UsTwoHaptics.success()
            feedbackMessage = "Đã tạo liên kết duyệt sẵn. Hãy thêm trang vào Màn hình chính rồi mở để bật thông báo."
            openURL(url)
            await reloadGrants()
        } catch {
            errorMessage = "Chưa tạo được kết nối UsTwo Notify: \(error.localizedDescription)"
        }
    }

    private func approveCode(code: Binding<String>, purpose: String) async {
        UsTwoKeyboard.dismiss()
        let cleaned = sanitizePairingCode(code.wrappedValue)
        guard cleaned.count == 6, !isApproving else { return }
        isApproving = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isApproving = false }
        do {
            try await env.gateway.approveCompanionPairing(shortCode: cleaned, expectedPurpose: purpose)
            code.wrappedValue = ""
            switch purpose {
            case "scriptable":
                feedbackMessage = "Đã duyệt Scriptable thành công! Quay lại Scriptable để hoàn tất."
            case "notify":
                feedbackMessage = "Đã duyệt UsTwo Notify thành công! Quay lại trang UsTwo Notify để bật thông báo."
            default:
                feedbackMessage = "Đã duyệt Widget iPhone thành công! Quay lại Màn hình chính để làm mới Widget."
            }
            UsTwoHaptics.success()
            await reloadGrants()
        } catch {
            errorMessage = "Chưa duyệt được mã \(labelForType(purpose)): \(error.localizedDescription)"
        }
    }

    private func revokeGrant(_ id: UUID) async {
        guard !revokingGrantIds.contains(id) else { return }
        revokingGrantIds.insert(id)
        defer { revokingGrantIds.remove(id) }
        do {
            try await env.gateway.revokeCompanionGrant(grantId: id)
            feedbackMessage = "Đã thu hồi kết nối trên máy chủ."
            errorMessage = nil
            await reloadGrants()
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa thu hồi được kết nối: \(error.localizedDescription)"
        }
    }
}
