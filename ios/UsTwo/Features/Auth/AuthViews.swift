import SwiftUI
import UIKit

/// U47 — Missing Config (clean user-facing screen in Release; developer steps only in DEBUG/PREVIEW)
public struct ConfigurationMissingView: View {
    @State private var copied = false

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(UsTwoTheme.accent)

                    Text("Bản cài này chưa kết nối được")
                        .font(UsTwoTheme.editorialDisplay(26))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Text("Ứng dụng chưa có thông tin máy chủ UsTwo để đăng nhập. Vui lòng liên hệ người gửi bản cài đặt.")
                        .font(.body)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineSpacing(4)

                    UsTwoPrimaryButton(copied ? "Đã sao chép mã lỗi" : "Sao chép mã lỗi", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = "USTWO_CONFIG_MISSING"
                        copied = true
                    }

                    #if DEBUG || USTWO_PREVIEW
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dành cho bản phát triển (Debug)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("1. Sao chép ios/Config/Secrets.xcconfig.example thành ios/Config/Secrets.xcconfig.")
                        Text("2. Điền USTWO_SUPABASE_URL và USTWO_SUPABASE_PUBLISHABLE_KEY.")
                        Text("3. Chạy scripts/generate-xcode-project.sh rồi build lại.")
                    }
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .usTwoCard(cornerRadius: 14)
                    #endif
                }
                .padding(24)
            }
        }
    }
}

/// U47 — Editorial Login View (Password visibility toggle, inline reset & error)
public struct LoginView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var resetStatusMessage: String?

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
                            Text("Email")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            TextField("email@riengtu.vn", text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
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
                }
                .padding(24)
            }
        }
    }

    private func submitLogin() async {
        errorMessage = nil
        resetStatusMessage = nil
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            errorMessage = "Vui lòng nhập đầy đủ email và mật khẩu."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            try await env.signIn(email: trimmedEmail, password: password)
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requestPasswordReset() async {
        errorMessage = nil
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty else {
            errorMessage = "Nhập email ở trên để nhận liên kết đặt lại mật khẩu."
            return
        }
        do {
            try await env.gateway.sendPasswordReset(email: trimmedEmail)
            resetStatusMessage = "Đã gửi liên kết đặt lại mật khẩu tới \(trimmedEmail)."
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
        }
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
