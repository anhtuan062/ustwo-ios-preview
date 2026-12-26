import SwiftUI
import UIKit

/// M09 / V8 — Ảnh trên Widget & Báo khi có tin (Hướng dẫn từng bước dễ hiểu trực tiếp trên màn hình)
public struct WidgetAndNotifySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.openURL) private var openURL
    @State private var activeSection = 0 // 0 = Ảnh trên widget, 1 = Báo khi có tin
    @State private var grants: [CompanionGrantDTO] = []
    @State private var pairingCode = ""
    @State private var pairingPurpose = "widgetkit"
    @State private var isApproving = false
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
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    Text(activeSection == 0 ? "Widget màn hình chính" : "Thông báo khi đóng app")
                        .font(UsTwoTheme.editorialDisplay(26))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Picker("Tiện ích", selection: $activeSection) {
                        Text("Widget iPhone").tag(0)
                        Text("Thông báo").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: activeSection) { _, newVal in
                        pairingPurpose = newVal == 0 ? "widgetkit" : "notify"
                    }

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
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .onAppear {
            pairingPurpose = activeSection == 0 ? "widgetkit" : "notify"
        }
        .task { await reloadGrants() }
        .refreshable { await reloadGrants() }
    }

    // MARK: - Tab 1: Widget iPhone (Hiển thị ảnh + trạng thái của người ấy)

    private func widgetPhotoSection(allowWidgetBinding: Binding<Bool>) -> some View {
        let partner = env.partnerDisplayLabel
        let partnerStatus = AppEnvironment.formatStatusDisplay(env.activePartnerStatus)
        let widgetGrants = grants.filter { $0.companionType == "widgetkit" || $0.companionType == "scriptable" }

        return VStack(alignment: .leading, spacing: 18) {
            // Live Widget Preview showing BOTH photo AND partner status badge
            VStack(spacing: 8) {
                ZStack {
                    if let m = eligiblePreviewMoment,
                       let data = m.localThumbnailData ?? env.mediaCache[m.mediaId],
                       let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 162, height: 162)
                            .clipped()
                    } else {
                        ZStack {
                            UsTwoTheme.surfaceElevated
                            VStack(spacing: 6) {
                                Image(systemName: "photo")
                                    .font(.title3)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Text(env.sharingSettings.allowWidgetPhotos ? "Chưa có ảnh mới" : "Đang ẩn ảnh")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        .frame(width: 162, height: 162)
                    }

                    // Partner live status pill at top-left of widget preview
                    if let partnerStatus {
                        VStack {
                            HStack {
                                Text(partnerStatus)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.52))
                                    .clipShape(Capsule())
                                Spacer()
                            }
                            Spacer()
                        }
                        .padding(8)
                    }
                }
                .frame(width: 162, height: 162)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(UsTwoTheme.divider, lineWidth: 1)
                )

                Text("Xem trước Widget (Ảnh + Trạng thái của \(partner))")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            .frame(maxWidth: .infinity)

            // Toggle row
            VStack(alignment: .leading, spacing: 6) {
                Divider().overlay(UsTwoTheme.divider)
                Toggle(isOn: allowWidgetBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hiện ảnh & trạng thái của \(partner)")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Tự động hiển thị khoảnh khắc mới nhất và trạng thái hiện tại.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .tint(UsTwoTheme.accent)
                .padding(.vertical, 8)
                .onChange(of: env.sharingSettings.allowWidgetPhotos) { _, enabled in
                    Task { await saveSettingsToggle(allowWidget: enabled) }
                }
                Divider().overlay(UsTwoTheme.divider)
            }

            // Step-by-step plain-Vietnamese setup card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Cách thêm Widget lên màn hình chính iPhone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }

                if env.config.buildFlavor != .full {
                    Text("Lưu ý: Bạn đang cài bản Core (không gồm Widget iPhone). Để dùng Widget trực tiếp, hãy cài file UsTwoFull.ipa qua iloader/SideStore.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.statusWarning)
                }

                guideStep(number: "1", text: "Ra Màn hình chính iPhone, nhấn giữ khoảng trống → bấm dấu (+) góc trên bên trái → tìm \"UsTwo\" và thêm 1 Widget duy nhất (cỡ Nhỏ 2×2 hoặc Vừa 4×2 đều hiện cả Ảnh, Bộ đếm ngày và Trạng thái).")
                guideStep(number: "2", text: "Nhấn giữ vào Widget UsTwo vừa thêm → chọn \"Sửa tiện ích\" → dán địa chỉ máy chủ bên dưới vào ô Địa chỉ máy chủ (URL).")

                if let urlStr = env.config.supabaseURL?.absoluteString, !urlStr.isEmpty {
                    Button {
                        UIPasteboard.general.string = urlStr
                        UsTwoHaptics.success()
                        feedbackMessage = "Đã sao chép địa chỉ máy chủ! Giờ nhấn giữ Widget → Sửa tiện ích → Dán."
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                            Text("Sao chép URL máy chủ: \(env.config.supabaseURL?.host() ?? urlStr)")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                guideStep(number: "3", text: "Chạm nút \"Lấy mã\" ngay trên Widget để hiện mã 6 ký tự → quay lại nhập mã vào ô bên dưới → bấm Duyệt, rồi chạm \"Đã duyệt\" trên Widget là xong!")
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            // Direct inline 6-character pairing approval box
            inlinePairingApprovalCard(
                title: "Nhập mã 6 ký tự từ Widget",
                purpose: "widgetkit"
            )

            if !widgetGrants.isEmpty {
                connectedGrantsList(title: "Widget đang kết nối", items: widgetGrants)
            }
        }
    }

    // MARK: - Tab 2: Thông báo trên iPhone & khi đóng app

    private func notifyPushSection(previewBinding: Binding<Bool>) -> some View {
        let notifyGrants = grants.filter { $0.companionType == "notify" }
        let localStatus = env.notificationService.authorizationStatus

        return VStack(alignment: .leading, spacing: 18) {
            // 1. Direct iOS Local Notification permission card (works 100% on Free Apple ID)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: localStatus == .authorized ? "bell.badge.fill" : "bell.fill")
                        .foregroundStyle(localStatus == .authorized ? UsTwoTheme.sage : UsTwoTheme.accent)
                    Text("Thông báo nhắc lịch trên iPhone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Spacer()
                    Text(localStatus == .authorized ? "Đã bật" : (localStatus == .denied ? "Đang tắt" : "Chưa bật"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(localStatus == .authorized ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                }

                Text("Cho phép UsTwo gửi thông báo nhắc lịch hẹn, sinh nhật và nhắc giờ thức dậy ngay trên iPhone (dùng miễn phí, không cần tài khoản Apple trả phí).")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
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
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(UsTwoTheme.accentSoft)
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

            // 2. Web Push (UsTwo Notify PWA) for closed-app push notifications on Free Apple ID
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "safari.fill")
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Nhận thông báo khi đóng app (UsTwo Notify)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }

                Text("Vì bản cài miễn phí qua iloader/SideStore bị Apple giới hạn Push APNs trả phí (99$/năm), hãy dùng UsTwo Notify (Web Push chính chủ của Safari iOS 16.4+, miễn phí 100%).")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineSpacing(2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Đường dẫn trang UsTwo Notify (HTTPS)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    TextField("https://anhtuan062.github.io/ustwo-ios-preview/", text: $notifySiteURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.footnote.monospaced())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(UsTwoTheme.background)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                        .onChange(of: notifySiteURL) { _, newVal in
                            UserDefaults.standard.set(newVal.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "ustwo.notify.site_url")
                        }
                }

                Button {
                    var trimmed = notifySiteURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        if let apiStr = env.config.supabaseURL?.absoluteString,
                           let encoded = apiStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                           !trimmed.contains("?api=") {
                            trimmed += (trimmed.contains("?") ? "&api=" : "?api=") + encoded
                        }
                        if let url = URL(string: trimmed) {
                            openURL(url)
                        } else {
                            errorMessage = "Đường dẫn UsTwo Notify chưa hợp lệ."
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                        Text("Mở UsTwo Notify bằng Safari")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(UsTwoTheme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                guideStep(number: "1", text: "Bấm nút trên để mở UsTwo Notify bằng Safari (địa chỉ máy chủ sẽ tự điền sẵn).")
                guideStep(number: "2", text: "Bấm nút Chia sẻ (ô vuông mũi tên lên) → chọn \"Thêm vào Màn hình chính\" → mở biểu tượng UsTwo Notify ngoài màn hình chính.")
                guideStep(number: "3", text: "Tạo mã 6 ký tự trên trang đó, nhập vào ô bên dưới rồi bấm Duyệt và bật thông báo.")
            }
            .usTwoCard(cornerRadius: 16, padding: 14)

            VStack(spacing: 0) {
                Divider().overlay(UsTwoTheme.divider)
                Toggle("Hiện nội dung tin nhắn trong thông báo", isOn: previewBinding)
                    .tint(UsTwoTheme.accent)
                    .padding(.vertical, 10)
                    .onChange(of: env.sharingSettings.notifyPreview) { _, _ in
                        Task {
                            if let cid = env.couple?.id {
                                _ = try? await env.gateway.updateSharingSettings(coupleId: cid, settings: env.sharingSettings)
                            }
                        }
                    }
                Divider().overlay(UsTwoTheme.divider)
            }

            inlinePairingApprovalCard(
                title: "Nhập mã 6 ký tự từ UsTwo Notify",
                purpose: "notify"
            )

            if !notifyGrants.isEmpty {
                connectedGrantsList(title: "Thiết bị đang nhận thông báo", items: notifyGrants)
            }
        }
    }

    private func guideStep(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(UsTwoTheme.onAccent)
                .frame(width: 22, height: 22)
                .background(UsTwoTheme.accent)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inlinePairingApprovalCard(title: String, purpose: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textPrimary)

            TextField("VD: A7K9M2", text: $pairingCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.title3.monospaced().weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(UsTwoTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

            UsTwoPrimaryButton("Duyệt kết nối", isLoading: isApproving) {
                pairingPurpose = purpose
                Task { await approveCode() }
            }
            .disabled(pairingCode.trimmingCharacters(in: .whitespaces).count < 6)
        }
        .usTwoCard(cornerRadius: 16, padding: 14)
    }

    private func connectedGrantsList(title: String, items: [CompanionGrantDTO]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)

            Divider().overlay(UsTwoTheme.divider)
            ForEach(items) { grant in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(labelForType(grant.companionType)) · \(grant.deviceLabel)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        if let used = grant.lastUsedAt {
                            Text("Cập nhật cuối: \(used.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        } else {
                            Text("Đã kết nối")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.sage)
                        }
                    }
                    Spacer()
                    Button("Thu hồi", role: .destructive) {
                        Task { await revokeGrant(grant.id) }
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.vertical, 8)
                Divider().overlay(UsTwoTheme.divider)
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
        grants = (try? await env.gateway.listCompanionGrants()) ?? []
    }

    private func saveSettingsToggle(allowWidget: Bool) async {
        guard let cid = env.couple?.id else { return }
        do {
            _ = try await env.gateway.updateSharingSettings(coupleId: cid, settings: env.sharingSettings)
            if !allowWidget { env.widgetStore.wipeAll() }
            env.updateWidgetSnapshot()
            errorMessage = nil
        } catch {
            errorMessage = "Chưa lưu được cài đặt widget: \(error.localizedDescription)"
        }
    }

    private func approveCode() async {
        UsTwoKeyboard.dismiss()
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count >= 6 else { return }
        isApproving = true
        errorMessage = nil
        defer { isApproving = false }
        do {
            try await env.gateway.approveCompanionPairing(shortCode: code, expectedPurpose: pairingPurpose)
            pairingCode = ""
            feedbackMessage = "Đã duyệt \(labelForType(pairingPurpose)) thành công! Quay lại màn hình chính và chạm \"Đã duyệt\" trên Widget."
            UsTwoHaptics.success()
            await reloadGrants()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func revokeGrant(_ id: UUID) async {
        do {
            try await env.gateway.revokeCompanionGrant(grantId: id)
            feedbackMessage = "Đã thu hồi kết nối trên máy chủ."
            await reloadGrants()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
