import SwiftUI
import UIKit

/// U47 — Missing Config / First-Time Server Setup (allows entering Supabase URL + Publishable key right on iPhone!)
public struct ConfigurationMissingView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var urlInput = ""
    @State private var keyInput = ""
    @State private var isTesting = false
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var isStatusSuccess = false
    @State private var copied = false

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("UsTwo")
                            .font(UsTwoTheme.editorialDisplay(34))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Kết nối máy chủ riêng")
                            .font(UsTwoTheme.editorialTitle(22))
                            .foregroundStyle(UsTwoTheme.accent)
                        Text("Dán Project URL và Publishable (anon) key từ dự án Supabase của hai bạn. Thông tin chỉ lưu an toàn trong Keychain trên chiếc iPhone này.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineSpacing(3)
                    }
                    .padding(.top, 20)

                    ServerConnectionFormBody(
                        urlInput: $urlInput,
                        keyInput: $keyInput,
                        isTesting: $isTesting,
                        isSaving: $isSaving,
                        statusMessage: $statusMessage,
                        isStatusSuccess: $isStatusSuccess,
                        saveButtonTitle: "Lưu & Mở đăng nhập",
                        onSaved: {}
                    )

                    HStack {
                        Spacer()
                        Button(copied ? "Đã sao chép mã: USTWO_CONFIG_MISSING" : "Sao chép mã hỗ trợ") {
                            UIPasteboard.general.string = "USTWO_CONFIG_MISSING"
                            copied = true
                        }
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                    }
                    .padding(.top, 4)
                }
                .padding(22)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .onAppear {
            if urlInput.isEmpty, let existing = env.config.supabaseURL?.absoluteString, !existing.contains("127.0.0.1") {
                urlInput = existing
            }
            if keyInput.isEmpty, !env.config.supabasePublishableKey.isEmpty {
                keyInput = env.config.supabasePublishableKey
            }
        }
    }
}
/// Reusable V6 server connection form shared between First-Time Setup, Login sheet & Settings -> Máy chủ kết nối.
public struct ServerConnectionFormBody: View {
    @Environment(AppEnvironment.self) private var env
    @Binding var urlInput: String
    @Binding var keyInput: String
    @Binding var isTesting: Bool
    @Binding var isSaving: Bool
    @Binding var statusMessage: String?
    @Binding var isStatusSuccess: Bool
    let saveButtonTitle: String
    let onSaved: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Supabase Project URL")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("https://xxxxx.supabase.co", text: $urlInput)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.callout)
                    .padding(.vertical, 8)
                Divider().overlay(UsTwoTheme.divider)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Publishable / anon key (KHÔNG dùng service_role)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("sb_publishable_... hoặc eyJhbGci...", text: $keyInput, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())
                    .lineLimit(2...5)
                    .padding(.vertical, 8)
                Divider().overlay(UsTwoTheme.divider)
            }

            if let statusMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isStatusSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isStatusSuccess ? UsTwoTheme.sage : UsTwoTheme.statusDanger)
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(isStatusSuccess ? UsTwoTheme.textPrimary : UsTwoTheme.statusDanger)
                }
            }

            Button {
                Task { await runTest() }
            } label: {
                HStack(spacing: 8) {
                    if isTesting {
                        ProgressView().tint(UsTwoTheme.accent)
                    } else {
                        Image(systemName: "network")
                    }
                    Text(isTesting ? "Đang kiểm tra kết nối..." : "Kiểm tra kết nối")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(UsTwoTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(UsTwoTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .disabled(isTesting || isSaving)

            UsTwoPrimaryButton(saveButtonTitle, isLoading: isSaving) {
                Task { await runSave() }
            }
        }
        .usTwoCard(cornerRadius: 16, padding: 18)
    }

    private func runTest() async {
        isTesting = true
        statusMessage = nil
        defer { isTesting = false }
        let res = await env.testServerConnection(urlString: urlInput, publishableKey: keyInput)
        isStatusSuccess = res.ok
        statusMessage = res.message
        if res.ok { UsTwoHaptics.success() }
    }

    private func runSave() async {
        isSaving = true
        statusMessage = nil
        defer { isSaving = false }
        do {
            try await env.saveRuntimeServerConfig(urlString: urlInput, publishableKey: keyInput)
            isStatusSuccess = true
            statusMessage = "Đã lưu cấu hình máy chủ an toàn vào Keychain."
            UsTwoHaptics.success()
            onSaved()
        } catch {
            isStatusSuccess = false
            statusMessage = error.localizedDescription
        }
    }
}

/// Modal sheet to inspect, test, switch, or clear the Supabase server URL & key without rebuilding the IPA.
public struct ServerConnectionSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var urlInput = ""
    @State private var keyInput = ""
    @State private var isTesting = false
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var isStatusSuccess = false

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Thay đổi máy chủ Supabase trực tiếp trên iPhone mà không cần build lại tệp IPA. Khi đổi sang dự án khác, phiên đăng nhập cũ sẽ tự đăng xuất an toàn.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineSpacing(3)

                        ServerConnectionFormBody(
                            urlInput: $urlInput,
                            keyInput: $keyInput,
                            isTesting: $isTesting,
                            isSaving: $isSaving,
                            statusMessage: $statusMessage,
                            isStatusSuccess: $isStatusSuccess,
                            saveButtonTitle: "Lưu máy chủ",
                            onSaved: { dismiss() }
                        )

                        if env.hasCustomServerOverride {
                            Button(role: .destructive) {
                                Task {
                                    await env.clearRuntimeServerConfig()
                                    dismiss()
                                }
                            } label: {
                                Text("Xóa cấu hình tùy chỉnh trên máy này")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Máy chủ kết nối")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .onAppear {
                if let current = env.config.supabaseURL?.absoluteString, !current.contains("127.0.0.1") {
                    urlInput = current
                }
                keyInput = env.config.supabasePublishableKey
            }
        }
    }
}

/// U48 — Device Replacement Confirmation
public struct DeviceReplacementView: View {
    @Environment(AppEnvironment.self) private var env
    let existingDeviceName: String
    let lastSeenAt: Date?
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "iphone")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(UsTwoTheme.accent)

                    Text("Chuyển sang iPhone này?")
                        .font(UsTwoTheme.editorialDisplay(26))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Text("Tài khoản của bạn đang hoạt động trên \"\(existingDeviceName)\". Khi xác nhận chuyển, phiên đăng nhập trên máy cũ sẽ bị thu hồi ngay.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineSpacing(4)

                    if let lastSeenAt {
                        Text("Hoạt động gần nhất: \(lastSeenAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    UsTwoPrimaryButton("Đặt làm iPhone chính", isLoading: isSubmitting) {
                        Task {
                            isSubmitting = true
                            errorMessage = nil
                            defer { isSubmitting = false }
                            do {
                                try await env.confirmDeviceReplacement()
                                UsTwoHaptics.success()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }

                    Button {
                        Task { await env.signOut() }
                    } label: {
                        Text("Hủy và đăng xuất")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                    }
                }
                .usTwoCard(cornerRadius: 16, padding: 22)
                Spacer()
            }
            .padding(24)
        }
    }
}
