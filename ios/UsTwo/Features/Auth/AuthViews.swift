import SwiftUI

public struct ConfigurationMissingView: View {
    public var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    UsTwoIconBadge(systemName: "wrench.and.screwdriver.fill", tint: UsTwoTheme.accent, size: 56)
                    Text("Chưa cấu hình kết nối UsTwo")
                        .font(UsTwoTheme.editorialTitle(26))
                    Text("Bản cài đặt này chưa có địa chỉ Supabase hoặc publishable key trong ios/Config/Secrets.xcconfig. Ứng dụng không dùng dữ liệu giả trong cấu hình thật.")
                        .font(.body)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineSpacing(3)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cách khắc phục")
                            .font(.headline)
                        Text("1. Sao chép ios/Config/Secrets.xcconfig.example thành ios/Config/Secrets.xcconfig.")
                        Text("2. Điền USTWO_SUPABASE_URL và USTWO_SUPABASE_PUBLISHABLE_KEY.")
                        Text("3. Chạy lại scripts/generate-xcode-project.sh rồi build lại.")
                    }
                    .font(.subheadline)
                    .usTwoCard(cornerRadius: 22)
                }
                .padding(24)
            }
        }
    }
}

public struct LoginView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var resetSent = false

    public var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 26) {
                    Spacer(minLength: 28)

                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(UsTwoTheme.accentSoft)
                                .frame(width: 86, height: 86)
                            Image(systemName: "heart.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(UsTwoTheme.accentGradient)
                        }
                        Text("UsTwo")
                            .font(UsTwoTheme.editorialDisplay(38))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Không gian riêng tư dành trọn cho hai bạn")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    VStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("EMAIL TÀI KHOẢN")
                                .font(UsTwoTheme.sectionEyebrow)
                                .tracking(0.8)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            TextField("email@riengtu.vn", text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(14)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("MẬT KHẨU")
                                .font(UsTwoTheme.sectionEyebrow)
                                .tracking(0.8)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            SecureField("Nhập mật khẩu của bạn", text: $password)
                                .textContentType(.password)
                                .padding(14)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if resetSent {
                            Text("Đã gửi hướng dẫn đặt lại mật khẩu tới email của bạn.")
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusOnline)
                        }

                        UsTwoPrimaryButton("Đăng nhập vào UsTwo", systemImage: "arrow.right", isLoading: isLoading) {
                            Task { await submitLogin() }
                        }
                        .padding(.top, 4)

                        Button("Quên mật khẩu?") {
                            Task { await requestPasswordReset() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .usTwoCard(cornerRadius: UsTwoTheme.cornerLG, padding: 20)

                    Text("Tài khoản UsTwo được cấp riêng cho hai người. Không mở đăng ký công khai.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            }
        }
    }

    private func submitLogin() async {
        errorMessage = nil
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else {
            errorMessage = "Vui lòng nhập đầy đủ email và mật khẩu."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            try await env.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requestPasswordReset() async {
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "Nhập email trước để nhận liên kết khôi phục mật khẩu."
            return
        }
        do {
            try await env.gateway.sendPasswordReset(email: email.trimmingCharacters(in: .whitespaces))
            resetSent = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

public struct DeviceReplacementView: View {
    @Environment(AppEnvironment.self) private var env
    let existingDeviceName: String
    let lastSeenAt: Date?
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            VStack(spacing: 20) {
                Spacer()
                VStack(spacing: 16) {
                    UsTwoIconBadge(systemName: "iphone.gen3.radiowaves.left.and.right", tint: UsTwoTheme.accent, size: 64)
                    Text("Chuyển sang iPhone này?")
                        .font(UsTwoTheme.editorialTitle(24))
                    Text("Tài khoản của bạn đang gắn với \"\(existingDeviceName)\". Khi xác nhận thay thế, phiên đăng nhập và thông báo trên máy cũ sẽ bị thu hồi ngay lập tức.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                    if let lastSeenAt {
                        Text("Hoạt động gần nhất: \(lastSeenAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    UsTwoPrimaryButton("Đặt làm iPhone chính", isLoading: isSubmitting) {
                        Task {
                            isSubmitting = true
                            defer { isSubmitting = false }
                            do {
                                try await env.confirmDeviceReplacement()
                                UsTwoHaptics.success()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    }
                    Button("Hủy và đăng xuất", role: .destructive) {
                        Task { await env.signOut() }
                    }
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .usTwoCard(cornerRadius: UsTwoTheme.cornerLG, padding: 24)
                Spacer()
            }
            .padding(24)
        }
    }
}

public struct PairConfirmationView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var displayName = ""
    @State private var isLoading = false

    public var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 24)
                    VStack(spacing: 18) {
                        UsTwoIconBadge(systemName: "person.2.circle.fill", tint: UsTwoTheme.accent, size: 64)
                        Text("Xác nhận ghép đôi")
                            .font(UsTwoTheme.editorialTitle(26))

                        if let couple = env.couple {
                            Text(couple.selfConfirmed
                                 ? "Bạn đã xác nhận. Đang chờ \(couple.partnerDisplayName) đăng nhập và xác nhận trên iPhone của họ. Dữ liệu chung chỉ mở khi cả hai cùng đồng ý."
                                 : "Xác nhận bạn muốn kết nối riêng tư với \(couple.partnerDisplayName) trong \"\(couple.relationshipName)\".")
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(3)

                            if !couple.selfConfirmed {
                                TextField("Tên hiển thị của bạn", text: $displayName)
                                    .padding(14)
                                    .background(UsTwoTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))

                                UsTwoPrimaryButton("Xác nhận đúng người", systemImage: "checkmark.circle.fill", isLoading: isLoading) {
                                    Task {
                                        isLoading = true
                                        defer { isLoading = false }
                                        let finalName = displayName.trimmingCharacters(in: .whitespaces).isEmpty ? couple.selfDisplayName : displayName
                                        try? await env.confirmPair(displayName: finalName, accept: true)
                                        UsTwoHaptics.success()
                                    }
                                }

                                Button("Từ chối ghép đôi", role: .destructive) {
                                    Task { try? await env.confirmPair(displayName: couple.selfDisplayName, accept: false) }
                                }
                                .frame(minHeight: UsTwoTheme.minTouchSize)
                            } else {
                                UsTwoPrimaryButton("Kiểm tra lại trạng thái", systemImage: "arrow.clockwise") {
                                    Task { await env.verifyDeviceAndLoadCouple() }
                                }
                            }
                        }

                        Button("Đăng xuất") {
                            Task { await env.signOut() }
                        }
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .usTwoCard(cornerRadius: UsTwoTheme.cornerLG, padding: 24)
                }
                .padding(24)
            }
        }
        .onAppear {
            displayName = env.couple?.selfDisplayName ?? ""
        }
    }
}

public struct DisconnectedPairView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            VStack(spacing: 18) {
                Spacer()
                VStack(spacing: 16) {
                    UsTwoIconBadge(systemName: "link.badge.plus", tint: UsTwoTheme.textSecondary, size: 64)
                    Text("Kết nối cặp đôi đang tạm ngắt")
                        .font(UsTwoTheme.editorialTitle(22))
                        .multilineTextAlignment(.center)
                    Text("Chia sẻ vị trí, tin nhắn mới, thư hẹn giờ và thông báo đã được khóa an toàn. Dữ liệu cũ không bị xóa tự động.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                    UsTwoPrimaryButton("Yêu cầu xác nhận kết nối lại") {
                        Task {
                            try? await env.confirmPair(displayName: env.couple?.selfDisplayName ?? "Bạn", accept: true)
                        }
                    }
                    Button("Đăng xuất", role: .destructive) {
                        Task { await env.signOut() }
                    }
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .usTwoCard(cornerRadius: UsTwoTheme.cornerLG, padding: 24)
                Spacer()
            }
            .padding(24)
        }
    }
}
