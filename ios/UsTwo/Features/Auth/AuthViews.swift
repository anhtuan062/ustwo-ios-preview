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

/// U47 — Editorial Login View (Password visibility toggle, inline reset, error & runtime server switch)
public struct LoginView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var resetStatusMessage: String?
    @State private var showServerSheet = false

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("UsTwo")
                            .font(UsTwoTheme.editorialDisplay(38))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Không gian riêng tư dành cho hai bạn.")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    .padding(.top, 36)

                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Tài khoản hoặc Email")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            TextField("1, 2 hoặc email@riengtu.vn", text: $email)
                                .textContentType(.username)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.next)
                                .font(.body)
                                .padding(.vertical, 10)
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Mật khẩu")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            HStack(spacing: 8) {
                                Group {
                                    if showPassword {
                                        TextField("Nhập mật khẩu", text: $password)
                                    } else {
                                        SecureField("Nhập mật khẩu", text: $password)
                                    }
                                }
                                .textContentType(.password)
                                .font(.body)
                                .padding(.vertical, 10)

                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .font(.subheadline)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                                }
                                .accessibilityLabel(showPassword ? "Ẩn mật khẩu" : "Hiện mật khẩu")
                            }
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        if let resetStatusMessage {
                            Text(resetStatusMessage)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.sage)
                        }

                        UsTwoPrimaryButton("Đăng nhập", isLoading: isLoading) {
                            UsTwoKeyboard.dismiss()
                            Task { await submitLogin() }
                        }
                        .padding(.top, 6)

                        HStack {
                            Spacer()
                            Button("Quên mật khẩu?") {
                                Task { await requestPasswordReset() }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                            Spacer()
                        }
                    }
                    .usTwoCard(cornerRadius: 16, padding: 20)

                    Text("Tài khoản UsTwo chỉ cấp riêng cho hai người, không mở đăng ký công khai.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    #if !USTWO_PREVIEW
                    HStack {
                        Spacer()
                        Button {
                            showServerSheet = true
                        } label: {
                            Label(
                                env.config.supabaseURL?.host() ?? "Đổi máy chủ kết nối",
                                systemImage: "server.rack"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    #endif
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .sheet(isPresented: $showServerSheet) {
            ServerConnectionSheet()
        }
    }

    private func submitLogin() async {
        errorMessage = nil
        resetStatusMessage = nil
        let rawInput = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty, !password.isEmpty else {
            errorMessage = "Vui lòng nhập đầy đủ tài khoản và mật khẩu."
            return
        }
        // Support short usernames (e.g. "1" -> "1@ustwo.app", "2" -> "2@ustwo.app")
        let normalizedEmail = rawInput.contains("@") ? rawInput : "\(rawInput.lowercased())@ustwo.app"
        isLoading = true
        defer { isLoading = false }
        do {
            try await env.signIn(email: normalizedEmail, password: password)
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requestPasswordReset() async {
        errorMessage = nil
        let rawInput = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else {
            errorMessage = "Nhập tài khoản hoặc email ở trên để nhận liên kết đặt lại mật khẩu."
            return
        }
        let normalizedEmail = rawInput.contains("@") ? rawInput : "\(rawInput.lowercased())@ustwo.app"
        do {
            try await env.gateway.sendPasswordReset(email: normalizedEmail)
            resetStatusMessage = "Đã gửi liên kết đặt lại mật khẩu tới \(normalizedEmail)."
        } catch {
            errorMessage = error.localizedDescription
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

/// U48 — Pair Confirmation with Partner Avatar, Auto-Refresh & Inline Error
public struct PairConfirmationView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var displayName = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 24)
                    VStack(spacing: 18) {
                        if let couple = env.couple {
                            AvatarBadgeView(
                                initials: String(couple.partnerDisplayName.prefix(1)),
                                size: 64,
                                accent: UsTwoTheme.peach
                            )

                            Text("Xác nhận ghép đôi")
                                .font(UsTwoTheme.editorialDisplay(26))
                                .foregroundStyle(UsTwoTheme.textPrimary)

                            Text(couple.selfConfirmed
                                 ? "Bạn đã xác nhận. Đang chờ \(couple.partnerDisplayName) đăng nhập và xác nhận trên iPhone của họ."
                                 : "Xác nhận bạn muốn kết nối riêng tư với \(couple.partnerDisplayName) trong \"\(couple.relationshipName)\".")
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                            }

                            if !couple.selfConfirmed {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Tên hiển thị của bạn")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    TextField("VD: An", text: $displayName)
                                        .font(.body)
                                        .padding(.vertical, 8)
                                    Divider().overlay(UsTwoTheme.divider)
                                }

                                UsTwoPrimaryButton("Đúng là \(couple.partnerDisplayName)", isLoading: isLoading) {
                                    Task { await submitConfirm(couple: couple, accept: true) }
                                }

                                Button("Không phải người này", role: .destructive) {
                                    Task { await submitConfirm(couple: couple, accept: false) }
                                }
                                .font(.subheadline)
                                .frame(minHeight: UsTwoTheme.minTouchSize)
                            } else {
                                UsTwoPrimaryButton("Kiểm tra lại trạng thái", isLoading: isLoading) {
                                    Task {
                                        isLoading = true
                                        await env.verifyDeviceAndLoadCouple()
                                        isLoading = false
                                    }
                                }
                            }
                        }

                        Button("Đăng xuất") {
                            Task { await env.signOut() }
                        }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .usTwoCard(cornerRadius: 16, padding: 24)
                }
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .onAppear {
            displayName = env.couple?.selfDisplayName ?? ""
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && env.couple?.selfConfirmed == true {
                Task { await env.verifyDeviceAndLoadCouple() }
            }
        }
    }

    private func submitConfirm(couple: CoupleSummary, accept: Bool) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let finalName = displayName.trimmingCharacters(in: .whitespaces).isEmpty ? couple.selfDisplayName : displayName.trimmingCharacters(in: .whitespaces)
        do {
            try await env.confirmPair(displayName: finalName, accept: accept)
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// U49 — Disconnected Pair State
public struct DisconnectedPairView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var isRequesting = false
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "link")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    Text("Kết nối cặp đôi đang tạm ngắt")
                        .font(UsTwoTheme.editorialDisplay(24))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Text("Vị trí, tin nhắn mới, thư hẹn giờ và thông báo đã được khóa an toàn. Ảnh kỷ niệm và nhật ký cũ không bị xóa tự động.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineSpacing(4)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    UsTwoPrimaryButton("Yêu cầu kết nối lại", isLoading: isRequesting) {
                        Task {
                            isRequesting = true
                            errorMessage = nil
                            defer { isRequesting = false }
                            do {
                                try await env.confirmPair(displayName: env.couple?.selfDisplayName ?? "Bạn", accept: true)
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }

                    Divider().overlay(UsTwoTheme.divider)

                    Button("Đăng xuất tài khoản") {
                        Task { await env.signOut() }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoTheme.statusDanger)
                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                }
                .usTwoCard(cornerRadius: 16, padding: 24)
                Spacer()
            }
            .padding(24)
        }
    }
}
