import SwiftUI
import UIKit

/// N01–N07 — Widget màn hình chính & Thông báo
public struct WidgetAndNotifySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeSection = 0 // 0 = Widget iPhone, 1 = Thông báo
    @State private var grants: [CompanionGrantDTO] = []
    @State private var grantsLoadError: String?
    @State private var widgetPairingCode = ""
    @State private var widgetPairingPurpose = "widgetkit" // "widgetkit" | "scriptable"
    @State private var isApproving = false
    @State private var showManualWidgetCode = false
    @State private var pendingRevokeGrant: CompanionGrantDTO?
    @State private var revokingGrantIds: Set<UUID> = []
    @State private var updatingExtrasGrantIds: Set<UUID> = []
    @State private var widgetVisibility: WidgetVisibility?
    @State private var savingVisibility = false
    @State private var approveExtras = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    public var body: some View {
        @Bindable var bindableEnv = env

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    Text(activeSection == 0 ? "Widget màn hình chính" : "Thông báo khi đóng app")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(UsTwoPaperPalette.wine)

                    UsTwoSegmentedControl(
                        selection: $activeSection,
                        options: [
                            UsTwoSegmentedOption(0, title: "Widget"),
                            UsTwoSegmentedOption(1, title: "Thông báo")
                        ]
                    )

                    if activeSection == 0 {
                        widgetPhotoSection
                    } else {
                        NotifySettingsSection(grants: grants.filter { $0.companionType == "notify" },
                            revoking: revokingGrantIds, onRevoke: { pendingRevokeGrant = $0 }, onReload: reloadGrants)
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
        .navigationTitle("Widget & Thông báo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(UsTwoPaperPalette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .preferredColorScheme(.light)
        .sheet(item: $bindableEnv.pendingWidgetApproval) { request in
            widgetApprovalSheet(request)
        }
        .onChange(of: env.pendingWidgetApproval) { _, request in
            if let request { activeSection = request.purpose == "notify" ? 1 : 0 }
        }
        .onChange(of: env.notifySettingsRequested, initial: true) { _, requested in
            if requested { activeSection = 1; env.notifySettingsRequested = false }
        }
        .confirmationDialog(
            pendingRevokeGrant?.companionType == "notify" ? "Ngừng nhận trên \(pendingRevokeGrant?.deviceLabel ?? "thiết bị")?" : "Thu hồi kết nối này?",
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
            await reloadVisibility()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await env.notificationService.refreshStatus()
                    await reloadGrants()
                }
            }
        }
        .refreshable {
            await env.notificationService.refreshStatus()
            await reloadGrants()
            await reloadVisibility()
        }
    }

    // MARK: - Tab 1: Widget iPhone (N01–N02)

    private var widgetPhotoSection: some View {
        let widgetGrants = grants.filter { $0.companionType == "widgetkit" || $0.companionType == "scriptable" }
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 11) {
                Text("Chỉ trên Widget").font(.headline)
                Text("Khi một người ẩn chú thích, vị trí hoặc khoảng cách, lựa chọn đó áp dụng cho Widget iPhone và Scriptable của cả hai.")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                visibilityToggle("Hiện ảnh của người ấy", field: \.photos)
                visibilityToggle("Hiện chú thích", field: \.caption)
                visibilityToggle("Hiện vị trí", field: \.location)
                visibilityToggle("Hiện khoảng cách", field: \.distance)
                    .disabled(widgetVisibility?.location != true)
                if widgetVisibility == nil {
                    Button("Tải cài đặt Widget") { Task { await reloadVisibility() } }
                        .font(.footnote.weight(.semibold))
                }
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            VStack(alignment: .leading, spacing: 10) {
                Label("Kết nối Widget", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                if env.config.buildFlavor != .full {
                    Text("Bản Core dùng Scriptable. Nhập máy chủ trong UsTwoPhoto rồi tạo mã để duyệt tại đây.")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                } else {
                    guideStep(number: "1", text: "Thêm UsTwo cỡ Nhỏ hoặc Vừa. Nếu dùng máy chủ riêng, nhấn giữ Widget và chọn Sửa tiện ích.")
                    guideStep(number: "2", text: "Chạm Tạo mã, mở mã để duyệt trong UsTwo rồi trở lại Widget và bấm làm mới.")
                    Text("Để hiện vị trí, cả hai bạn cần bật Hiện vị trí trong mục Chỉ trên Widget. Trên thiết bị đang xem, bật Cho phép số ngày, vị trí và khoảng cách cho kết nối đó; trong Sửa tiện ích, giữ Hiện vị trí được bật.")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    Button("Yêu cầu làm mới Widget") {
                        env.reloadWidgetsIfEnabled()
                        feedbackMessage = "Đã yêu cầu iOS làm mới Widget."
                    }
                    .font(.footnote.weight(.semibold))
                }
                if let endpoint = WidgetContract.endpoint(env.config.supabaseURL?.absoluteString) {
                    HStack(spacing: 8) {
                        Text(endpoint.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .textSelection(.enabled)
                        Spacer()
                        Button("Sao chép") {
                            UIPasteboard.general.string = endpoint.absoluteString
                            feedbackMessage = "Đã sao chép địa chỉ máy chủ."
                        }
                        .font(.caption.weight(.semibold))
                    }
                } else {
                    Text("Chưa có địa chỉ máy chủ HTTPS dùng cho Widget.")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                }
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            DisclosureGroup("Nhập mã ghép", isExpanded: $showManualWidgetCode) {
                VStack(alignment: .leading, spacing: 10) {
                    UsTwoSegmentedControl(
                        selection: $widgetPairingPurpose,
                        options: [
                            UsTwoSegmentedOption("widgetkit", title: "Widget iPhone"),
                            UsTwoSegmentedOption("scriptable", title: "Scriptable")
                        ],
                        compact: true
                    )
                    inlinePairingApprovalCard(
                        title: "Mã 6 ký tự từ \(labelForType(widgetPairingPurpose))",
                        code: $widgetPairingCode, purpose: widgetPairingPurpose
                    )
                }
                .padding(.top, 8)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(UsTwoPaperPalette.textSecondary)
            .padding(.horizontal, 4)

            if let grantsLoadError { grantsErrorRow(grantsLoadError) }
            if !widgetGrants.isEmpty {
                connectedGrantsList(title: "Widget đang kết nối", items: widgetGrants)
            }
        }
    }

    private func visibilityToggle(_ title: String, field: WritableKeyPath<WidgetVisibility, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { widgetVisibility?[keyPath: field] ?? false },
            set: { value in
                guard var updated = widgetVisibility, !savingVisibility else { return }
                updated[keyPath: field] = value
                savingVisibility = true
                Task { await saveVisibility(updated) }
            }
        ))
        .tint(UsTwoPaperPalette.wine)
        .disabled(widgetVisibility == nil || savingVisibility || !env.appLock.isUnlocked)
    }

    private func widgetApprovalSheet(_ request: WidgetApprovalRequest) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(labelForType(request.purpose)).font(.headline)
                    Text(request.code).font(.largeTitle.monospaced().weight(.semibold))
                        .accessibilityIdentifier("widget.approval.code")
                    if request.purpose == "notify" {
                        Text("Cho phép UsTwo Notify vừa tạo mã này đăng ký nhận thông báo kín đáo. Bật quyền hiển thị trong UsTwo Notify sau khi duyệt.")
                    } else {
                        Text("Cho phép thiết bị này đọc khoảnh khắc và chú thích được phép hiển thị trên Widget.")
                        Toggle("Cho phép thêm số ngày, vị trí và khoảng cách", isOn: $approveExtras)
                            .tint(UsTwoPaperPalette.wine)
                        Text("Vị trí và khoảng cách tuân theo quyền chia sẻ hiện tại.").font(.footnote).foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                    if let errorMessage {
                        UsTwoNoticeBanner(kind: .error, message: errorMessage)
                    }
                    UsTwoPrimaryButton("Cho phép", isLoading: isApproving) {
                        Task { await approveWidget(request, allowExtras: approveExtras) }
                    }
                    .disabled(isApproving || !env.matchesWidgetApproval(request))
                    .accessibilityIdentifier("widget.approval.allow")
                }
                .padding(20)
            }
            .navigationTitle(request.purpose == "notify" ? "Duyệt UsTwo Notify" : "Duyệt kết nối Widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { env.pendingWidgetApproval = nil }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .disabled(isApproving)
                }
            }
            .usTwoModalChrome()
        }
        .interactiveDismissDisabled(isApproving)
        .onAppear {
            approveExtras = false
            errorMessage = nil
        }
    }

    // MARK: - Tab 2: Thông báo trên iPhone & khi đóng app (N03–N06)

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
                TextField("Mã ghép", text: Binding(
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
                UsTwoKeyboard.dismiss()
                env.requestWidgetApproval(purpose: purpose, code: sanitizePairingCode(code.wrappedValue))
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
                let isExpired = grant.expiresAt <= env.clock.now
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("\(labelForType(grant.companionType)) · \(grant.deviceLabel)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            Text(isExpired ? "Hết hạn" : (grant.isActive ? "Đang hoạt động" : "Đã thu hồi"))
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
                        if grant.companionType == "widgetkit" || grant.companionType == "scriptable" {
                            Toggle("Cho phép số ngày, vị trí và khoảng cách", isOn: Binding(
                                get: { grant.allowExtras },
                                set: { allowed in Task { await setGrantExtras(grant, allowed: allowed) } }
                            ))
                            .font(.caption)
                            .tint(UsTwoPaperPalette.wine)
                            .disabled(updatingExtrasGrantIds.contains(grant.id) || !grant.isActive
                                || grant.expiresAt <= env.clock.now || !env.appLock.isUnlocked)
                            if updatingExtrasGrantIds.contains(grant.id) {
                                ProgressView().controlSize(.small)
                            }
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

    private func labelForType(_ type: String) -> String {
        switch type {
        case "widgetkit": return "Widget iPhone"
        case "scriptable": return "Scriptable"
        case "notify": return "UsTwo Notify"
        default: return type
        }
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

    private func setGrantExtras(_ grant: CompanionGrantDTO, allowed: Bool) async {
        guard !updatingExtrasGrantIds.contains(grant.id), env.appLock.isUnlocked,
              env.authRoute == .ready, let viewerId = env.activeUserId, let coupleId = env.couple?.id,
              grant.isActive, grant.expiresAt > env.clock.now else { return }
        updatingExtrasGrantIds.insert(grant.id)
        defer { updatingExtrasGrantIds.remove(grant.id) }
        do {
            try await env.gateway.setCompanionGrantExtras(grantId: grant.id, allowed: allowed)
            guard env.activeUserId == viewerId, env.couple?.id == coupleId else { return }
            await reloadGrants()
            env.reloadWidgetsIfEnabled()
            feedbackMessage = allowed
                ? "Đã bật vị trí và thông tin bổ sung cho thiết bị Widget này."
                : "Đã tắt vị trí và thông tin bổ sung cho thiết bị Widget này."
            errorMessage = nil
        } catch {
            errorMessage = "Chưa cập nhật được quyền vị trí của Widget. Hãy kiểm tra kết nối rồi thử lại."
            await reloadGrants()
        }
    }

    private func reloadVisibility() async {
        guard !savingVisibility, env.appLock.isUnlocked, let cid = env.couple?.id, let viewer = env.activeUserId else { return }
        do {
            let received = try await env.gateway.widgetVisibility(coupleId: cid, update: nil)
            guard !savingVisibility, env.couple?.id == cid, env.activeUserId == viewer else { return }
            widgetVisibility = received
        } catch {
            errorMessage = "Chưa tải được cài đặt Widget."
        }
    }

    private func saveVisibility(_ updated: WidgetVisibility) async {
        defer { savingVisibility = false }
        guard env.authRoute == .ready, env.appLock.isUnlocked, let cid = env.couple?.id, let viewer = env.activeUserId else { return }
        do {
            let confirmed = try await env.gateway.widgetVisibility(coupleId: cid, update: updated)
            guard env.couple?.id == cid, env.activeUserId == viewer else { return }
            widgetVisibility = confirmed
            env.sharingSettings.allowWidgetPhotos = confirmed.photos
            env.updateWidgetSnapshot()
            errorMessage = nil
        } catch {
            errorMessage = "Chưa lưu được lựa chọn Widget. Hãy kiểm tra kết nối và thử lại."
        }
    }

    private func approveWidget(_ request: WidgetApprovalRequest, allowExtras: Bool) async {
        guard !isApproving, env.pendingWidgetApproval == request, env.matchesWidgetApproval(request) else { return }
        isApproving = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isApproving = false }
        do {
            try await env.gateway.approveWidgetPairing(shortCode: request.code, expectedPurpose: request.purpose, allowExtras: allowExtras)
            guard env.matchesWidgetApproval(request), env.pendingWidgetApproval == request else { return }
            env.pendingWidgetApproval = nil
            widgetPairingCode = ""
            feedbackMessage = request.purpose == "scriptable"
                ? "Đã duyệt. Hãy mở Scriptable và chọn Kiểm tra sau duyệt."
                : request.purpose == "notify" ? "Đã duyệt. Hãy mở lại UsTwo Notify để hoàn tất đăng ký." : "Đã duyệt, hãy làm mới Widget."
            if request.purpose != "notify" { env.updateWidgetSnapshot() }
            UsTwoHaptics.success()
            await reloadGrants()
        } catch {
            guard env.pendingWidgetApproval == request else { return }
            errorMessage = error is WidgetPairingError || error is BackendError
                ? error.localizedDescription : "Chưa duyệt được Widget. Hãy kiểm tra kết nối và thử lại."
        }
    }

    private func revokeGrant(_ id: UUID) async {
        guard !revokingGrantIds.contains(id) else { return }
        revokingGrantIds.insert(id)
        defer { revokingGrantIds.remove(id) }
        do {
            try await env.gateway.revokeCompanionGrant(grantId: id)
            if grants.first(where: { $0.id == id })?.companionType != "notify" { env.updateWidgetSnapshot() }
            feedbackMessage = "Đã thu hồi kết nối trên máy chủ."
            errorMessage = nil
            await reloadGrants()
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa thu hồi được kết nối: \(error.localizedDescription)"
        }
    }
}
