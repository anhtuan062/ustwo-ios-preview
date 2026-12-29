import SwiftUI
import UIKit

struct NotifySettingsSection: View {
    @Environment(AppEnvironment.self) private var env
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
        case types = "Loại thông báo", hours = "Giờ yên lặng", devices = "Thiết bị đã kết nối", advanced = "Cài đặt nâng cao"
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
        .onChange(of: phase) { _, next in if next == .active { Task { await reload() } } }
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
                        case .types: typesPanel
                        case .hours: hoursPanel.environment(\.timeZone, timezone)
                        case .devices: devicesPanel
                        case .advanced: advancedPanel
                        }
                        feedback
                    }.padding(20)
                }
                .navigationTitle(item.rawValue).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Xong") { panel = nil } } }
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
                    })).labelsHidden()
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
            setting("Thư và quà", key: "notify_letters", value: preferences?.notifyLetters)
            setting("Địa điểm quen thuộc", key: "notify_places", value: preferences?.notifyPlaces)
            setting("Lịch và kỷ niệm", key: "notify_milestones", value: preferences?.notifyMilestones)
            setting("Ảnh đôi và trò chơi", key: "notify_fun", value: preferences?.notifyFun)
        }
    }

    private var hoursPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Bật giờ yên lặng", isOn: $quietOn)
            DatePicker("Bắt đầu", selection: $quietStart, displayedComponents: .hourAndMinute)
            DatePicker("Kết thúc", selection: $quietEnd, displayedComponents: .hourAndMinute)
            Text("Múi giờ của hai bạn · \(preferences?.timezone ?? "Asia/Ho_Chi_Minh"). Áp dụng cho thông báo gửi từ máy chủ. Hai giờ trùng nhau tạo khoảng yên lặng rỗng.").font(.footnote)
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
        VStack(alignment: .leading, spacing: 10) {
            Text("Trang UsTwo Notify (HTTPS)").font(.headline)
            TextField("Địa chỉ trang đã xuất bản", text: $siteInput).textInputAutocapitalization(.never).autocorrectionDisabled()
                .keyboardType(.URL).textContentType(.URL).textFieldStyle(.roundedBorder).frame(minHeight: 44)
            HStack {
                Button("Lưu địa chỉ") {
                    guard let url = validSite(siteInput) else { error = "Nhập địa chỉ HTTPS hợp lệ của trang Notify."; return }
                    UserDefaults.standard.set(url.absoluteString, forKey: siteKey)
                    error = nil
                }
                Spacer()
                Button("Về mặc định") { UserDefaults.standard.removeObject(forKey: siteKey); siteInput = builtSite }
            }.frame(minHeight: 44)
            if let url = env.config.supabaseURL {
                ShareLink(item: url.absoluteString) { Text("Chia sẻ máy chủ để ghép thủ công").frame(minHeight: 44) }
            }
            Divider()
            Text("Mã ghép từ UsTwo Notify").font(.headline)
            TextField("Mã 6 ký tự", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .onChange(of: code) { _, value in code = String(value.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6)) }
            Button("Dán mã") { if let pasted = UIPasteboard.general.string { code = pasted } }.frame(minHeight: 44)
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
