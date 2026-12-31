import SwiftUI
import UIKit

struct NotifySettingsSection: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    let grants: [CompanionGrantDTO]
    let revoking: Set<UUID>
    let onRevoke: (CompanionGrantDTO) -> Void
    let onReload: () async -> Void
    @State private var preferences: NotifyPreferences?
    @State private var checked: [UUID: Bool] = [:]
    @State private var saving: Set<String> = []
    @State private var reloading = false
    @State private var error: String?
    @State private var panel: Panel?
    @State private var revokeAfterDismiss: CompanionGrantDTO?
    @State private var approvalAfterDismiss: String?
    @State private var siteInput = ""
    @State private var code = ""
    @State private var quietStart = Date()
    @State private var quietEnd = Date()
    @State private var quietOn = false

    private enum Panel: String, Identifiable {
        case guide = "Cách cài thông báo", types = "Loại thông báo", hours = "Giờ yên lặng", devices = "Thiết bị đã kết nối", advanced = "Cài đặt nâng cao"
        var id: String { rawValue }
    }

    private var builtSite: String { Bundle.main.object(forInfoDictionaryKey: "USTWO_NOTIFY_SITE_URL") as? String ?? "" }
    private var siteKey: String { "ustwo.notify.site.v2." + (env.config.supabaseURL?.absoluteString ?? "unconfigured") }
    private var site: URL? { validSite(UserDefaults.standard.string(forKey: siteKey) ?? builtSite) }
    private var gateway: NotifySettingsGateway? { env.gateway as? NotifySettingsGateway }
    private var timezone: TimeZone { TimeZone(identifier: preferences?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current }

    var body: some View {
        let hasRegistered = grants.contains {
            $0.companionType == "notify"
                && $0.isActive
                && $0.expiresAt > env.clock.now
                && checked[$0.id] == true
        }
        VStack(alignment: .leading, spacing: 14) {
            localRow
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("UsTwo Notify").font(.system(.title2, design: .serif).weight(.bold)).foregroundStyle(UsTwoPaperPalette.wine)
                    Text("Nhận tin nhắn và khoảnh khắc khi đóng ứng dụng.").font(.subheadline)
                }
                Spacer()
                Image(hasRegistered ? "notify-connected" : "notify-bell")
                    .resizable().interpolation(.high).scaledToFit().frame(width: 86, height: 86).accessibilityHidden(true)
            }
            UsTwoPrimaryButton(hasRegistered ? "Kiểm tra kết nối" : "Kết nối UsTwo Notify", isLoading: reloading) {
                if hasRegistered { panel = .devices; Task { await reload() } }
                else if let site { openURL(site) { if !$0 { error = "Chưa mở được trang UsTwo Notify." } } }
                else { open(.advanced) }
            }
            Button("Cách cài thông báo trên iPhone") { open(.guide) }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .frame(minHeight: 44)
            Divider()
            setting("Hiện tên người gửi", key: "notify_preview", value: preferences?.notifyPreview)
            Text("Áp dụng cho thông báo tin nhắn và khoảnh khắc. Nội dung trò chuyện vẫn được giữ kín.").font(.footnote)
            setting("Bật giao Web Push", key: "web_push_enabled", value: preferences?.webPushEnabled)
            ForEach([Panel.types, .hours, .devices, .advanced]) { item in
                Button { open(item) } label: {
                    HStack {
                        Text(item.rawValue)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).accessibilityHidden(true)
                    }.frame(minHeight: 52).foregroundStyle(UsTwoPaperPalette.textPrimary)
                }.buttonStyle(.plain).overlay(alignment: .bottom) { Divider() }
            }
            feedback
            if preferences == nil {
                Button("Tải lại cài đặt thông báo") { Task { await reload() } }.frame(minHeight: 44)
            }
        }
        .task { await reload() }
        .usTwoOnChange(of: phase) { _, next in if next == .active { Task { await reload() } } }
        .sheet(item: $panel, onDismiss: {
            if let code = approvalAfterDismiss {
                approvalAfterDismiss = nil
                env.requestWidgetApproval(purpose: "notify", code: code)
            } else if let grant = revokeAfterDismiss {
                revokeAfterDismiss = nil
                onRevoke(grant)
            }
        }) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch item {
                        case .guide: guidePanel
                        case .types: typesPanel
                        case .hours: hoursPanel.environment(\.timeZone, timezone)
                        case .devices: devicesPanel
                        case .advanced: advancedPanel
                        }
                        feedback
                    }.padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(item.rawValue).navigationBarTitleDisplayMode(.inline)
                .usTwoKeyboardDismissToolbar(label: "Ẩn")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Xong") { panel = nil }
                            .fontWeight(.semibold)
                            .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                }
                .usTwoModalChrome()
            }
        }
    }

    private var localRow: some View {
        let service = env.notificationService
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "calendar").foregroundStyle(UsTwoPaperPalette.wine).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nhắc lịch trên iPhone").font(.headline)
                    Text("Lịch hẹn, sinh nhật và kỷ niệm").font(.footnote)
                }
                Spacer()
                if service.canScheduleLocalReminders {
                    Toggle("Nhắc lịch trên iPhone", isOn: Binding(get: { service.localRemindersEnabled }, set: { value in
                        service.setLocalRemindersEnabled(value)
                        if value { Task { await env.refreshDelta() } }
                    }))
                    .labelsHidden()
                    .tint(UsTwoPaperPalette.wine)
                }
            }
            if service.authorizationStatus == .denied {
                Button("Mở Cài đặt iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.frame(minHeight: 44)
            } else if service.authorizationStatus == .notDetermined {
                Button("Bật quyền nhắc lịch") {
                    Task {
                        if await service.requestAuthorization() { service.setLocalRemindersEnabled(true); await env.refreshDelta() }
                    }
                }.frame(minHeight: 44)
            } else if !service.canScheduleLocalReminders {
                Text("iPhone đang giới hạn quyền thông báo.").font(.footnote)
            }
        }
    }

    private var guidePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("UsTwo Notify nhận tin nhắn và khoảnh khắc khi app không mở. Trên iPhone, hãy cài trang Notify lên Màn hình chính trước khi bật Web Push.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            guideStep("1", title: "Mở bằng Safari", detail: "Dùng Safari mở trang UsTwo Notify qua nút bên dưới. Web Push trên iPhone cần iOS 16.4 trở lên và trang được thêm vào Màn hình chính.")
            guideStep("2", title: "Thêm vào Màn hình chính", detail: "Trong Safari, chạm Chia sẻ → Thêm vào Màn hình chính. Sau đó mở UsTwo Notify từ biểu tượng vừa thêm; đừng bật quyền khi trang chỉ còn ở một thẻ Safari.")
            guideStep("3", title: "Ghép với UsTwo", detail: "Trong UsTwo Notify, chạm Kết nối UsTwo Notify rồi chọn Duyệt trong UsTwo. Xác nhận mã ghép trong app. Nếu liên kết không tự mở, vào Hai đứa → Widget & Thông báo → Thông báo → Cài đặt nâng cao để nhập mã.")
            guideStep("4", title: "Cho phép và kiểm tra", detail: "Trở lại biểu tượng UsTwo Notify, chạm Bật thông báo và chọn Cho phép. Có thể gửi thông báo thử tại màn hình Đã bật thông báo.")

            if let site {
                UsTwoPrimaryButton("Mở trang UsTwo Notify") {
                    openURL(site) { if !$0 { error = "Chưa mở được trang UsTwo Notify." } }
                }
            }

            Text("Trong màn hình này, bật Bật giao Web Push và chọn Loại thông báo muốn nhận; Giờ yên lặng có thể hoãn thông báo. Lặp lại các bước trên từng iPhone muốn nhận. Web Push không yêu cầu tài khoản Apple Developer trả phí. Nếu đã chặn quyền, vào Cài đặt iPhone → Thông báo → UsTwo Notify để bật lại.")
                .font(.footnote)
                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
            Text("Nhắc lịch cục bộ")
                .font(.headline)
                .foregroundStyle(UsTwoPaperPalette.wine)
            Text("Công tắc Nhắc lịch trên iPhone ở màn hình trước dùng quyền thông báo của ứng dụng để nhắc lịch hẹn, sinh nhật và ngày kỷ niệm. Nếu chưa cấp quyền, chạm Bật quyền nhắc lịch; nếu đã từ chối, mở Cài đặt iPhone từ cùng mục đó.")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func guideStep(_ number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(UsTwoPaperPalette.wine, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(UsTwoPaperPalette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setting(_ title: String, key: String, value: Bool?) -> some View {
        Toggle(title, isOn: Binding(get: { value ?? false }, set: { next in
            save([key: .enabled(next)])
        }))
        .frame(minHeight: 44).tint(UsTwoPaperPalette.wine).disabled(value == nil || saving.contains(key))
    }

    private var typesPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            setting("Tin nhắn và tin thoại", key: "notify_messages", value: preferences?.notifyMessages)
            setting("Khoảnh khắc", key: "notify_moments", value: preferences?.notifyMoments)
            setting("Địa điểm quen thuộc", key: "notify_places", value: preferences?.notifyPlaces)
            setting("Lịch và kỷ niệm", key: "notify_milestones", value: preferences?.notifyMilestones)
            setting("Ảnh đôi và trò chơi", key: "notify_fun", value: preferences?.notifyFun)
        }
    }

    private var hoursPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Bật giờ yên lặng", isOn: $quietOn)
                .tint(UsTwoPaperPalette.wine)
            DatePicker("Bắt đầu", selection: $quietStart, displayedComponents: .hourAndMinute)
                .tint(UsTwoPaperPalette.wine)
            DatePicker("Kết thúc", selection: $quietEnd, displayedComponents: .hourAndMinute)
                .tint(UsTwoPaperPalette.wine)
            Text("Múi giờ của hai bạn · \(preferences?.timezone ?? "Asia/Ho_Chi_Minh"). Áp dụng cho thông báo gửi từ máy chủ. Hai giờ trùng nhau tạo khoảng yên lặng rỗng.").font(.footnote).foregroundStyle(UsTwoPaperPalette.textSecondary)
            UsTwoPrimaryButton("Lưu giờ yên lặng", isLoading: saving.contains("quiet_enabled")) {
                save(["quiet_enabled": .enabled(quietOn), "quiet_start": .text(timeText(quietStart)), "quiet_end": .text(timeText(quietEnd))])
            }.disabled(preferences == nil || saving.contains("quiet_enabled"))
        }
    }

    private var devicesPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if grants.isEmpty { Text("Chưa có thiết bị UsTwo Notify đã liên kết.") }
            ForEach(grants) { grant in
                VStack(alignment: .leading, spacing: 5) {
                    Text(grant.deviceLabel).font(.headline)
                    Text(!grant.isActive ? "Đã thu hồi" :
                         grant.expiresAt <= env.clock.now ? "Quyền đã hết hạn" :
                         checked[grant.id] == true ? "Đã đăng ký Web Push" :
                         checked[grant.id] == false ? "Đã liên kết · cần đăng ký hoặc bật lại" : "Đã liên kết · chờ kiểm tra đăng ký")
                        .font(.footnote)
                    if let date = grant.lastUsedAt { Text("Lần dùng gần nhất · \(date.formatted())").font(.caption) }
                    Button("Thu hồi", role: .destructive) { revokeAfterDismiss = grant; panel = nil }
                        .frame(minHeight: 44).disabled(revoking.contains(grant.id))
                    Divider()
                }
            }
        }
    }

    private var advancedPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trang UsTwo Notify (HTTPS)").font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.ink)
            TextField("Địa chỉ trang đã xuất bản", text: $siteInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textContentType(.URL)
                .usTwoInputField()
            HStack {
                Button("Lưu địa chỉ") {
                    guard let url = validSite(siteInput) else { error = "Nhập địa chỉ HTTPS hợp lệ của trang Notify."; return }
                    UserDefaults.standard.set(url.absoluteString, forKey: siteKey)
                    error = nil
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
                Spacer()
                Button("Về mặc định") { UserDefaults.standard.removeObject(forKey: siteKey); siteInput = builtSite }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
            }.frame(minHeight: 44)
            if let url = env.config.supabaseURL {
                ShareLink(item: url.absoluteString) {
                    Text("Chia sẻ máy chủ để ghép thủ công")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(minHeight: 44)
                }
            }
            Divider().overlay(UsTwoPaperPalette.divider)
            Text("Mã ghép từ UsTwo Notify").font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.ink)
            TextField("Mã 6 ký tự", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.title3.monospaced().weight(.semibold))
                .usTwoInputField()
                .usTwoOnChange(of: code) { _, value in code = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6)) }
            Button("Dán mã") { if let pasted = UIPasteboard.general.string { code = pasted } }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .frame(minHeight: 44)
            UsTwoPrimaryButton("Kiểm tra và duyệt mã") { approvalAfterDismiss = code; code = ""; panel = nil }
                .disabled(!WidgetContract.isPairingCode(code))
        }
    }

    @ViewBuilder private var feedback: some View {
        if let error { Text(error).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger) }
    }

    private func open(_ item: Panel) {
        if item == .advanced { siteInput = site?.absoluteString ?? "" }
        if item == .hours {
            quietStart = timeDate(preferences?.quietStart ?? "22:00")
            quietEnd = timeDate(preferences?.quietEnd ?? "07:00")
            quietOn = preferences?.quietEnabled ?? false
        }
        if item == .devices { Task { await reload() } }
        panel = item
    }

    private func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timezone
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private func timeDate(_ value: String) -> Date {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        return calendar.date(bySettingHour: parts.first ?? 22, minute: parts.dropFirst().first ?? 0, second: 0, of: Date()) ?? Date()
    }

    private func validSite(_ raw: String) -> URL? {
        guard let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), parts.scheme == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { return nil }
        return parts.url
    }

    private func reload() async {
        guard !reloading else { return }
        reloading = true
        defer { reloading = false }
        await env.notificationService.refreshStatus()
        guard let gateway else {
            preferences = nil
            checked = [:]
            error = "Cài đặt UsTwo Notify chưa khả dụng trong bản này."
            return
        }
        let viewer = env.activeUserId
        do {
            async let remotePreferences = gateway.notifyPreferences(update: nil)
            async let devices = gateway.notifyDeviceStatus()
            let fresh = try await (remotePreferences, devices)
            guard env.activeUserId == viewer else { return }
            if saving.isEmpty { preferences = fresh.0 }
            checked = Dictionary(uniqueKeysWithValues: fresh.1.map { ($0.id, $0.registered) })
            error = nil
            await onReload()
        } catch {
            checked = [:]
            self.error = "Chưa xác minh được cài đặt UsTwo Notify."
        }
    }

    private func save(_ fields: [String: NotifySetting]) {
        guard let gateway, env.appLock.isUnlocked, saving.isDisjoint(with: fields.keys) else { return }
        saving.formUnion(fields.keys)
        let viewer = env.activeUserId
        Task {
            do {
                let updated = try await gateway.notifyPreferences(update: fields)
                saving.subtract(fields.keys)
                guard env.activeUserId == viewer else { return }
                preferences = updated
                env.sharingSettings.notifyPreview = updated.notifyPreview
                error = nil
                if saving.isEmpty {
                    let fresh = try await gateway.notifyPreferences(update: nil)
                    guard saving.isEmpty, env.activeUserId == viewer else { return }
                    preferences = fresh
                    env.sharingSettings.notifyPreview = fresh.notifyPreview
                }
            } catch {
                saving.subtract(fields.keys)
                guard env.activeUserId == viewer else { return }
                if saving.isEmpty, let fresh = try? await gateway.notifyPreferences(update: nil), env.activeUserId == viewer {
                    preferences = fresh
                    env.sharingSettings.notifyPreview = fresh.notifyPreview
                }
                self.error = "Chưa lưu được tùy chọn thông báo."
            }
        }
    }
}
