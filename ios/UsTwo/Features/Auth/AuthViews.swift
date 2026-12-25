import SwiftUI

public struct ConfigurationMissingView: View {
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(UsTwoTheme.accent)
                Text("Chưa cấu hình kết nối UsTwo")
                    .font(.title2.weight(.bold))
                Text("Bản cài đặt này chưa có địa chỉ Supabase hoặc publishable key trong ios/Config/Secrets.xcconfig. Ứng dụng không dùng dữ liệu giả trong cấu hình thật.")
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cách khắc phục:")
                        .font(.headline)
                    Text("1. Sao chép ios/Config/Secrets.xcconfig.example thành ios/Config/Secrets.xcconfig.")
                    Text("2. Điền USTWO_SUPABASE_URL và USTWO_SUPABASE_PUBLISHABLE_KEY.")
                    Text("3. Chạy lại scripts/generate-xcode-project.sh rồi build lại.")
                }
                .font(.subheadline)
                .usTwoCard()
            }
            .padding(24)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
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
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 32)
                VStack(spacing: 8) {
                    Image(systemName: "heart.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("UsTwo")
                        .font(.largeTitle.weight(.bold))
                    Text("Không gian riêng dành cho hai bạn")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                VStack(spacing: 14) {
                    TextField("Email tài khoản riêng", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))

                    SecureField("Mật khẩu", text: $password)
                        .textContentType(.password)
                        .padding(14)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))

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

                    UsTwoPrimaryButton("Đăng nhập", isLoading: isLoading) {
                        Task { await submitLogin() }
                    }

                    Button("Quên mật khẩu?") {
                        Task { await requestPasswordReset() }
                    }
                    .font(.subheadline)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .usTwoCard()

                Text("Tài khoản UsTwo được tạo riêng cho hai người. Không hỗ trợ tự đăng ký công khai.")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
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
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                .font(.system(size: 48))
                .foregroundStyle(UsTwoTheme.accent)
            Text("Chuyển sang iPhone này?")
                .font(.title2.weight(.bold))
            Text("Tài khoản của bạn hiện đang gắn với thiết bị \"\(existingDeviceName)\". Khi xác nhận thay thế, phiên đăng nhập và thông báo đẩy trên máy cũ sẽ bị thu hồi ngay lập tức.")
                .font(.body)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let lastSeenAt {
                Text("Hoạt động gần nhất: \(lastSeenAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
            }
            UsTwoPrimaryButton("Xác nhận đặt làm iPhone chính", isLoading: isSubmitting) {
                Task {
                    isSubmitting = true
                    defer { isSubmitting = false }
                    do {
                        try await env.confirmDeviceReplacement()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
            Button("Hủy và đăng xuất", role: .destructive) {
                Task { await env.signOut() }
            }
            .frame(minHeight: UsTwoTheme.minTouchSize)
            Spacer()
        }
        .padding(24)
        .background(UsTwoTheme.background.ignoresSafeArea())
    }
}

public struct PairConfirmationView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var displayName = ""
    @State private var isLoading = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "person.2.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(UsTwoTheme.accent)
                Text("Xác nhận ghép đôi")
                    .font(.title2.weight(.bold))

                if let couple = env.couple {
                    Text(couple.selfConfirmed
                         ? "Bạn đã xác nhận. Đang chờ \(couple.partnerDisplayName) đăng nhập và xác nhận trên iPhone của họ. Dữ liệu chung chỉ mở khi cả hai cùng đồng ý."
                         : "Xác nhận bạn muốn kết nối riêng tư với \(couple.partnerDisplayName) trong \"\(couple.relationshipName)\".")
                        .font(.body)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    if !couple.selfConfirmed {
                        TextField("Tên hiển thị của bạn", text: $displayName)
                            .padding(14)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))

                        UsTwoPrimaryButton("Xác nhận đúng người", systemImage: "checkmark.circle.fill", isLoading: isLoading) {
                            Task {
                                isLoading = true
                                defer { isLoading = false }
                                let finalName = displayName.trimmingCharacters(in: .whitespaces).isEmpty ? couple.selfDisplayName : displayName
                                try? await env.confirmPair(displayName: finalName, accept: true)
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
            .padding(24)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .onAppear {
            displayName = env.couple?.selfDisplayName ?? ""
        }
    }
}

public struct DisconnectedPairView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "link.badge.plus")
                .font(.system(size: 48))
                .foregroundStyle(UsTwoTheme.textSecondary)
            Text("Kết nối cặp đôi đang tạm ngắt")
                .font(.title3.weight(.bold))
            Text("Chia sẻ vị trí, tin nhắn mới, thư hẹn giờ và thông báo đã được khóa an toàn. Dữ liệu cũ không bị xóa tự động. Nếu cả hai muốn kết nối lại, cả hai cần xác nhận lại từ đầu.")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
            UsTwoPrimaryButton("Yêu cầu xác nhận kết nối lại") {
                Task {
                    try? await env.confirmPair(displayName: env.couple?.selfDisplayName ?? "Bạn", accept: true)
                }
            }
            Button("Đăng xuất", role: .destructive) {
                Task { await env.signOut() }
            }
            .frame(minHeight: UsTwoTheme.minTouchSize)
            Spacer()
        }
        .padding(24)
        .background(UsTwoTheme.background.ignoresSafeArea())
    }
}
