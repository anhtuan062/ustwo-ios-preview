import SwiftUI
import UIKit

/// M09 — Ảnh trên widget & Báo khi có tin (U52)
/// - Exact M09 editorial layout: task-first ("Ảnh trên widget" / "Báo khi có tin"), centered rounded-square widget preview + "Xem trước",
///   "Hiện ảnh của <Partner>" toggle ("Chỉ hiện ảnh <Partner> cho phép."), "Cách hiển thị" (Widget iPhone / Scriptable),
///   "Hướng dẫn cài đặt >" sheet with 6-character pairing approval, and connected companion list with revoke.
public struct WidgetAndNotifySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var activeSection = 0 // 0 = Ảnh trên widget (M09), 1 = Báo khi có tin
    @State private var selectedDisplayMode = "widgetkit" // widgetkit | scriptable
    @State private var grants: [CompanionGrantDTO] = []
    @State private var showSetupGuide = false
    @State private var pairingCode = ""
    @State private var pairingPurpose = "widgetkit"
    @State private var isApproving = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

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
                VStack(alignment: .leading, spacing: 22) {
                    Text(activeSection == 0 ? "Ảnh trên widget" : "Báo khi có tin")
                        .font(UsTwoTheme.editorialDisplay(28))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Picker("Tiện ích", selection: $activeSection) {
                        Text("Ảnh trên widget").tag(0)
                        Text("Báo khi có tin").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if activeSection == 0 {
                        widgetPhotoSection(allowWidgetBinding: $bindableEnv.sharingSettings.allowWidgetPhotos)
                    } else {
                        notifyPushSection(previewBinding: $bindableEnv.sharingSettings.notifyPreview)
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSetupGuide) { setupAndPairingSheet }
        .onAppear {
            selectedDisplayMode = env.config.buildFlavor == .full ? "widgetkit" : "scriptable"
            pairingPurpose = selectedDisplayMode
        }
        .task { await reloadGrants() }
        .refreshable { await reloadGrants() }
    }

    // MARK: - M09 Ảnh trên widget

    private func widgetPhotoSection(allowWidgetBinding: Binding<Bool>) -> some View {
        let partner = env.partnerDisplayLabel
        let widgetGrants = grants.filter { $0.companionType == "widgetkit" || $0.companionType == "scriptable" }

        return VStack(alignment: .leading, spacing: 22) {
            // Centered rounded-square Widget Preview + "Xem trước" caption (Exact M09)
            VStack(spacing: 8) {
                ZStack {
                    if let m = eligiblePreviewMoment,
                       let data = m.localThumbnailData ?? env.mediaCache[m.mediaId],
                       let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 152, height: 152)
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
                        .frame(width: 152, height: 152)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(UsTwoTheme.divider, lineWidth: 1)
                )

                Text("Xem trước")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)

            // Toggle row: Hiện ảnh của <Partner> (Exact M09)
            VStack(alignment: .leading, spacing: 6) {
                Divider().overlay(UsTwoTheme.divider)
                Toggle(isOn: allowWidgetBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hiện ảnh của \(partner)")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Chỉ hiện ảnh \(partner) cho phép.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .tint(UsTwoTheme.accent)
                .padding(.vertical, 10)
                .onChange(of: env.sharingSettings.allowWidgetPhotos) { _, enabled in
                    Task { await saveSettingsToggle(allowWidget: enabled) }
                }
                Divider().overlay(UsTwoTheme.divider)
            }

            // "Cách hiển thị" selector: Widget iPhone / Scriptable (Exact M09)
            VStack(alignment: .leading, spacing: 6) {
                Text("Cách hiển thị")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .padding(.bottom, 4)

                Divider().overlay(UsTwoTheme.divider)

                displayModeRow(
                    code: "widgetkit",
                    title: "Widget iPhone",
                    subtitle: env.config.buildFlavor == .full ? "Hiển thị trực tiếp trên màn hình chính" : "Cần bản Full · Bản Core dùng Scriptable bên dưới"
                )
                Divider().overlay(UsTwoTheme.divider)

                displayModeRow(
                    code: "scriptable",
                    title: "Scriptable",
                    subtitle: "Hoạt động trên cả bản Core và Full"
                )
                Divider().overlay(UsTwoTheme.divider)

                Button {
                    pairingPurpose = selectedDisplayMode
                    showSetupGuide = true
                } label: {
                    HStack {
                        Text("Hướng dẫn cài đặt")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().overlay(UsTwoTheme.divider)
            }

            if !widgetGrants.isEmpty {
                connectedGrantsList(title: "Widget đang kết nối", items: widgetGrants)
            }
        }
    }

    private func displayModeRow(code: String, title: String, subtitle: String) -> some View {
        Button {
            selectedDisplayMode = code
            pairingPurpose = code
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer()
                if selectedDisplayMode == code {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Báo khi có tin (UsTwo Notify)

    private func notifyPushSection(previewBinding: Binding<Bool>) -> some View {
        let notifyGrants = grants.filter { $0.companionType == "notify" }

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Nhận thông báo khi đóng ứng dụng")
                    .font(UsTwoTheme.editorialTitle(20))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text("UsTwo Notify dùng Web Push trên màn hình chính iPhone để báo khi có tin nhắn hoặc ảnh mới mà không cần tài khoản Apple trả phí.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineSpacing(3)
            }
            .usTwoCard(cornerRadius: 14)

            VStack(spacing: 0) {
                Divider().overlay(UsTwoTheme.divider)
                Toggle("Hiện xem trước nội dung trong thông báo", isOn: previewBinding)
                    .tint(UsTwoTheme.accent)
                    .padding(.vertical, 12)
                    .onChange(of: env.sharingSettings.notifyPreview) { _, _ in
                        Task {
                            if let cid = env.couple?.id {
                                _ = try? await env.gateway.updateSharingSettings(coupleId: cid, settings: env.sharingSettings)
                            }
                        }
                    }
                Divider().overlay(UsTwoTheme.divider)
            }

            UsTwoPrimaryButton("Ghép nối UsTwo Notify bằng mã 6 ký tự") {
                pairingPurpose = "notify"
                showSetupGuide = true
            }

            if !notifyGrants.isEmpty {
                connectedGrantsList(title: "Thiết bị đang nhận thông báo", items: notifyGrants)
            }
        }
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

    // MARK: - Setup Guide & One-Time Pairing Sheet

    private var setupAndPairingSheet: some View {
        NavigationStack {
            Form {
                Section("Hướng dẫn nhanh") {
                    if pairingPurpose == "notify" {
                        Text("1. Mở trang UsTwo Notify bằng Safari trên iPhone này và chọn Thêm vào Màn hình chính.")
                        Text("2. Mở biểu tượng UsTwo Notify vừa thêm để lấy mã ghép 6 ký tự.")
                        Text("3. Nhập mã bên dưới để duyệt kết nối (mã hết hạn sau 5 phút).")
                    } else if pairingPurpose == "scriptable" {
                        Text("1. Mở ứng dụng Scriptable và thêm kịch bản UsTwoPhoto.js.")
                        Text("2. Chạy lần đầu để nhận mã ghép 6 ký tự trên màn hình.")
                        Text("3. Nhập mã bên dưới để cho phép Scriptable tải ảnh được duyệt.")
                    } else {
                        Text("1. Nhấn giữ Màn hình chính iPhone → bấm (+) → thêm Widget UsTwo.")
                        Text("2. Xem mã ghép 6 ký tự hiển thị trên Widget.")
                        Text("3. Nhập mã bên dưới rồi bấm \"Đã duyệt\" trên Widget.")
                    }
                }

                Section("Duyệt mã ghép 1 lần") {
                    Picker("Tiện ích", selection: $pairingPurpose) {
                        Text("Widget iPhone").tag("widgetkit")
                        Text("Scriptable").tag("scriptable")
                        Text("UsTwo Notify").tag("notify")
                    }

                    TextField("Nhập mã 6 ký tự (VD: A7K9M2)", text: $pairingCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())

                    UsTwoPrimaryButton("Duyệt kết nối", isLoading: isApproving) {
                        Task { await approveCode() }
                    }
                    .disabled(pairingCode.trimmingCharacters(in: .whitespaces).count < 6)
                }
            }
            .navigationTitle("Cài đặt & Ghép nối")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showSetupGuide = false } }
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
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count >= 6 else { return }
        isApproving = true
        errorMessage = nil
        defer { isApproving = false }
        do {
            try await env.gateway.approveCompanionPairing(shortCode: code, expectedPurpose: pairingPurpose)
            pairingCode = ""
            showSetupGuide = false
            feedbackMessage = "Đã duyệt \(labelForType(pairingPurpose)). Quay lại tiện ích và làm mới để hoàn tất."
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
