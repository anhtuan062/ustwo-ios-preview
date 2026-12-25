import SwiftUI

/// Hai đứa -> Cài đặt -> Widget và thông báo (Section 5.5 / HY01-HY12)
/// Displays 3 independent companion paths (WidgetKit, Scriptable, UsTwo Notify Web Push),
/// one-time pairing approval form, test guidance, last connection timestamp, and individual revoke buttons.
public struct WidgetAndNotifySettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var grants: [CompanionGrantDTO] = []
    @State private var pairingCode = ""
    @State private var selectedPurpose = "widgetkit"
    @State private var isApproving = false
    @State private var feedbackMessage: String?

    private let purposes = [
        ("widgetkit", "WidgetKit (Bản Full)"),
        ("scriptable", "Scriptable dự phòng"),
        ("notify", "UsTwo Notify (Web Push)")
    ]

    public var body: some View {
        Form {
            Section(header: Text("Trạng thái 3 đường miễn phí"), footer: Text("Phân biệt rõ: \"Đã đăng ký\" (có quyền đang hoạt động), \"Máy chủ đã gửi\" và \"Đã thấy trên iPhone\". Quyền phụ không thay thế phiên iPhone chính.")) {
                statusRow(
                    title: "1. WidgetKit trên màn hình chính",
                    subtitle: env.config.buildFlavor == .full
                        ? "Bản Full có nhúng WidgetKit tự tải ảnh qua HTTPS (không cần App Groups)."
                        : "Bản Core không nhúng extension — hãy dùng Scriptable bên dưới.",
                    activeGrant: grants.first(where: { $0.companionType == "widgetkit" })
                )
                statusRow(
                    title: "2. Scriptable (UsTwoPhoto.js)",
                    subtitle: "Chạy độc lập trên cả bản Core và Full bằng cùng API bảo mật.",
                    activeGrant: grants.first(where: { $0.companionType == "scriptable" })
                )
                statusRow(
                    title: "3. UsTwo Notify (Web Push PWA)",
                    subtitle: "Nhận thông báo khi đóng IPA mà không cần Apple Developer trả phí.",
                    activeGrant: grants.first(where: { $0.companionType == "notify" })
                )
            }

            Section(header: Text("Duyệt mã ghép 1 lần (hết hạn sau 5 phút)"), footer: Text("Mở WidgetKit, Scriptable hoặc UsTwo Notify trên chính iPhone này để lấy mã 6 ký tự, sau đó nhập vào đây để duyệt.")) {
                Picker("Loại tiện ích", selection: $selectedPurpose) {
                    ForEach(purposes, id: \.0) { key, label in Text(label).tag(key) }
                }
                TextField("Nhập mã 6 ký tự (VD: A7K9M2)", text: $pairingCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())

                UsTwoPrimaryButton("Duyệt liên kết này", systemImage: "checkmark.shield.fill", isLoading: isApproving) {
                    Task { await approveCode() }
                }
                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }

            Section("Các quyền phụ đang hoạt động") {
                if grants.isEmpty {
                    Text("Chưa có Widget hoặc UsTwo Notify nào được ghép trên tài khoản của bạn.")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    ForEach(grants) { grant in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(labelForType(grant.companionType)) • \(grant.deviceLabel)")
                                    .font(.subheadline.weight(.semibold))
                                if let used = grant.lastUsedAt {
                                    Text("Kết nối gần nhất: \(used.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                } else {
                                    Text("Đã đăng ký • chưa ghi nhận lượt tải gần đây")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            Spacer()
                            Button("Thu hồi", role: .destructive) {
                                Task { await revokeGrant(grant.id) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .navigationTitle("Widget & Thông báo")
        .task { await reloadGrants() }
        .refreshable { await reloadGrants() }
    }

    private func statusRow(title: String, subtitle: String, activeGrant: CompanionGrantDTO?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(activeGrant != nil ? "Đã đăng ký" : "Chưa ghép")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(activeGrant != nil ? UsTwoTheme.statusOnline : UsTwoTheme.textSecondary)
            }
            Text(subtitle).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
        }
        .padding(.vertical, 2)
    }

    private func labelForType(_ type: String) -> String {
        switch type {
        case "widgetkit": return "WidgetKit"
        case "scriptable": return "Scriptable"
        case "notify": return "UsTwo Notify"
        default: return type
        }
    }

    private func reloadGrants() async {
        grants = (try? await env.gateway.listCompanionGrants()) ?? []
    }

    private func approveCode() async {
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count >= 6 else {
            feedbackMessage = "Vui lòng nhập đủ mã 6 ký tự."
            return
        }
        isApproving = true
        defer { isApproving = false }
        do {
            try await env.gateway.approveCompanionPairing(shortCode: code, expectedPurpose: selectedPurpose)
            pairingCode = ""
            feedbackMessage = "Đã duyệt thành công! Quay lại \(labelForType(selectedPurpose)) và bấm làm mới để hoàn tất."
            await reloadGrants()
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }

    private func revokeGrant(_ id: UUID) async {
        try? await env.gateway.revokeCompanionGrant(grantId: id)
        feedbackMessage = "Đã thu hồi quyền trên máy chủ. Nếu là widget, hãy bấm làm mới hoặc xóa widget khỏi màn hình."
        await reloadGrants()
    }
}
