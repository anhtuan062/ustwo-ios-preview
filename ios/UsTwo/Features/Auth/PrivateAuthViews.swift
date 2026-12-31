import SwiftUI
import PhotosUI

private let authPaper = UsTwoPaperPalette.background
private let authWine = UsTwoPaperPalette.wine
private let authField = UsTwoPaperPalette.surface

private struct AuthPage<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 13) { content }
                .frame(maxWidth: 475).padding(.horizontal, 22).padding(.vertical, 14)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(authPaper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
    }
}

private struct AuthArt: View {
    var asset: String
    var width: CGFloat = 305
    var compact = false
    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, compact ? 140 : width)
            Image(asset).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .center)
        }
        .frame(height: compact ? 140 : width)
        .clipped().accessibilityHidden(true)
    }
}

private struct AuthHeading: View {
    let title: String
    var subtitle: String? = nil
    var wordmark = false
    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(wordmark ? .largeTitle : .title, design: .serif).weight(.bold))
                .foregroundStyle(authWine).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).foregroundStyle(UsTwoTheme.textSecondary) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

private struct AuthInputRow<Field: View>: View {
    let title: String
    let field: Field

    init(title: String, @ViewBuilder field: () -> Field) {
        self.title = title
        self.field = field()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoPaperPalette.ink)
            field
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(authField, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(UsTwoPaperPalette.inputBorder, lineWidth: 1))
        }
    }
}

private struct AuthPassword: View {
    let label: String
    let mode: UITextContentType
    @Binding var value: String
    @State private var revealed = false
    @Environment(\.scenePhase) private var phase
    @FocusState private var fieldFocused: Bool
    var onSubmit: (() -> Void)? = nil
    var body: some View {
        AuthInputRow(title: label) {
            HStack {
                Group {
                    if revealed { TextField(label, text: $value) }
                    else { SecureField(label, text: $value) }
                }
                .focused($fieldFocused).textContentType(mode).textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit { onSubmit?() }
                .accessibilityLabel(label)
                Button {
                    let wasFocused = fieldFocused
                    revealed.toggle()
                    if wasFocused { Task { @MainActor in fieldFocused = true } }
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye").foregroundStyle(authWine).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel(revealed ? "Ẩn \(label.lowercased())" : "Hiện \(label.lowercased())")
            }
        }
        .usTwoOnChange(of: phase) { _, current in if current != .active { revealed = false } }
    }
}

private struct AuthFeedback: View {
    var message: String?
    var success = false
    var body: some View {
        if let message {
            Text(message).font(.footnote).foregroundStyle(success ? UsTwoTheme.sage : UsTwoTheme.statusDanger)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct AuthSecondary: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(title, action: action).font(.callout.weight(.semibold)).foregroundStyle(authWine)
            .frame(minHeight: 44)
    }
}

public struct LoginView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var account = ""
    @State private var password = ""
    @State private var error: String?
    @State private var working = false
    @State private var server = false
    @State private var recovery = false
    @State private var invitationHelp = false
    @FocusState private var emailFocus: Bool

    public var body: some View {
        NavigationStack {
            AuthPage {
                AuthHeading(title: "UsTwo", wordmark: true)
                AuthArt(asset: "auth-swallows", width: 320, compact: emailFocus)
                AuthHeading(title: "Góc nhỏ của hai đứa")
                AuthInputRow(title: "Tài khoản hoặc email") {
                    TextField("1, 2 hoặc email", text: $account).textContentType(.username)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($emailFocus).submitLabel(.next).accessibilityLabel("Tài khoản hoặc email")
                }
                AuthPassword(label: "Mật khẩu", mode: .password, value: $password) { startLogin() }
                AuthFeedback(message: error ?? env.authNotice, success: error == nil && env.authNotice?.hasPrefix("Đã cập nhật") == true)
                if env.pendingInvitationID != nil {
                    AuthSecondary(title: "Hủy lời mời đang chờ") {
                        env.pendingInvitationID = nil
                        env.authNotice = nil
                        error = nil
                    }
                }
                AuthSecondary(title: "Quên mật khẩu?") { recovery = true }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                UsTwoPrimaryButton("Đăng nhập", isLoading: working) { startLogin() }
                    .disabled(working || account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                HStack(spacing: 6) {
                    Text("Có lời mời?")
                    AuthSecondary(title: "Đăng ký") { invitationHelp = true }
                }
            }
            .toolbar {
                #if !USTWO_PREVIEW
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { server = true } label: {
                            Image(systemName: "gearshape").foregroundStyle(authWine).frame(width: 44, height: 44)
                        }.accessibilityLabel("Máy chủ kết nối")
                    }
                #endif
            }
            .navigationDestination(isPresented: $recovery) {
                PasswordRecoveryRequestView(email: AuthInput.isEmail(account.trimmingCharacters(in: .whitespacesAndNewlines))
                    ? account.trimmingCharacters(in: .whitespacesAndNewlines) : "")
            }
            .navigationDestination(isPresented: $invitationHelp) {
                AuthPage {
                    AuthArt(asset: "auth-invitation", width: 205)
                    AuthHeading(title: "Đăng ký theo lời mời", subtitle: "Mở lời mời trong email để tạo tài khoản.")
                    AuthSecondary(title: "Quay lại đăng nhập") { invitationHelp = false }
                }
            }
            .sheet(isPresented: $server) { ServerConnectionSheet() }
        }
    }

    private func startLogin() {
        guard !working, !password.isEmpty, let email = AuthInput.emailForLogin(account) else {
            error = "Nhập tài khoản 1, 2 hoặc email hợp lệ."
            return
        }
        working = true
        error = nil
        UsTwoKeyboard.dismiss()
        Task {
            defer { working = false }
            do { try await env.signIn(email: email, password: password); password = "" }
            catch BackendError.unauthenticated { error = "Tài khoản hoặc mật khẩu chưa đúng." }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct PasswordRecoveryRequestView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State var email: String
    @State private var waiting = false
    @State private var sent = false
    @State private var error: String?
    @State private var next = Date.distantPast
    @FocusState private var emailFocus: Bool

    var body: some View {
        AuthPage {
            AuthArt(asset: "auth-recovery", width: 290, compact: emailFocus)
            AuthHeading(title: "Quên mật khẩu?", subtitle: "Nhập email của bạn để nhận liên kết đặt lại mật khẩu.")
            AuthInputRow(title: "Email") {
                TextField("Nhập email", text: $email).keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($emailFocus)
            }
            if sent {
                AuthFeedback(message: "Nếu email hợp lệ, bạn sẽ nhận được hướng dẫn đặt lại mật khẩu.", success: true)
            }
            AuthFeedback(message: error)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                UsTwoPrimaryButton(sent ? "Gửi lại liên kết" : "Gửi liên kết", isLoading: waiting) { send() }
                    .disabled(waiting || !AuthInput.isEmail(email.trimmingCharacters(in: .whitespacesAndNewlines)) || context.date < next)
            }
            Text("Tài khoản cũ dùng email nội bộ cần người quản trị hỗ trợ nếu không có hộp thư nhận.").font(.footnote)
                .foregroundStyle(UsTwoTheme.textSecondary)
            AuthSecondary(title: "Quay lại đăng nhập") { dismiss() }
        }
    }

    private func send() {
        guard !waiting, Date() >= next else { return }
        waiting = true
        error = nil
        emailFocus = false
        Task {
            defer { waiting = false }
            do {
                try await env.gateway.sendPasswordReset(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
                sent = true
                next = Date().addingTimeInterval(60)
            } catch BackendError.rateLimited {
                next = Date().addingTimeInterval(60)
                error = "Hãy chờ trước khi gửi lại liên kết."
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct AuthPasswordCompletionView: View {
    @EnvironmentObject private var env: AppEnvironment
    let invitation: IncomingCoupleInvitation?
    @State private var name = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var error: String?
    @State private var working = false

    private var needsPassword: Bool { invitation?.requiresPassword ?? true }

    var body: some View {
        AuthPage {
            AuthArt(asset: invitation == nil ? "auth-recovery" : "auth-invitation", width: invitation == nil ? 275 : 205)
            AuthHeading(title: invitation == nil ? "Đặt lại mật khẩu" : "Tạo tài khoản",
                subtitle: invitation.map { "Bạn đã mở lời mời của \($0.inviterName)." })
            if let invitation {
                Text(invitation.email).frame(maxWidth: .infinity, minHeight: 46)
                    .background(authField, in: RoundedRectangle(cornerRadius: 12)).accessibilityLabel("Email \(invitation.email)")
                AuthInputRow(title: "Tên hiển thị") { TextField("Tên hiển thị", text: $name).textContentType(.name) }
            }
            if needsPassword {
                AuthPassword(label: "Mật khẩu mới", mode: .newPassword, value: $password)
                AuthPassword(label: "Nhập lại mật khẩu", mode: .newPassword, value: $repeated)
                Text("Dùng ít nhất \(env.authMinimumPasswordLength) ký tự. Máy chủ kiểm tra chính sách mật khẩu của dự án.")
                    .font(.footnote).foregroundStyle(UsTwoTheme.textSecondary)
            }
            AuthFeedback(message: error)
            UsTwoPrimaryButton(invitation == nil ? "Cập nhật mật khẩu" : "Tạo tài khoản", isLoading: working) { submit() }
                .disabled(working)
            AuthSecondary(title: invitation == nil ? "Hủy và xin liên kết mới" : "Đã có tài khoản? Đăng nhập") {
                if let invitation { env.pendingInvitationID = invitation.id }
                Task {
                    await env.cancelTemporaryAuth()
                    if let invitation { env.pendingInvitationID = invitation.id }
                }
            }.disabled(working)
        }
    }

    private func submit() {
        guard !working else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let invitation, (!(1...60).contains(trimmed.count) || invitation.expiresAt <= env.clock.now) {
            error = invitation.expiresAt <= env.clock.now ? "Lời mời đã hết hạn." : "Tên hiển thị dài từ 1 đến 60 ký tự."
            return
        }
        if needsPassword && (password.count < env.authMinimumPasswordLength || password != repeated) {
            error = "Kiểm tra độ dài và nhập lại đúng mật khẩu."
            return
        }
        working = true
        error = nil
        UsTwoKeyboard.dismiss()
        Task {
            defer { working = false }
            do {
                if let invitation { try await env.createInvitedAccount(name: trimmed, password: needsPassword ? password : nil) }
                else { try await env.updateRecoveredPassword(password) }
                password = ""; repeated = ""
                UsTwoHaptics.success()
            } catch { self.error = error is BackendError || error is OnboardingError ? error.localizedDescription : "Máy chủ chưa chấp nhận mật khẩu hoặc liên kết. Hãy kiểm tra và thử lại." }
        }
    }
}

struct AuthRouteStatusView: View {
    @EnvironmentObject private var env: AppEnvironment
    var body: some View {
        AuthPage {
            AuthHeading(title: "UsTwo", wordmark: true)
            if env.authRoute == .booting || env.authRoute == .authCallback {
                ProgressView().padding()
                Text(env.authRoute == .booting ? "Đang xác minh phiên" : "Đang xác minh liên kết")
            } else {
                AuthHeading(title: env.authRoute == .notProvisioned ? "Chưa có vị trí ghép đôi" : "Chưa thể kết nối",
                    subtitle: env.authRoute == .notProvisioned ? "Tài khoản cần lời mời hợp lệ hoặc quyền mời từ quản trị viên." : env.authNotice)
                UsTwoPrimaryButton("Thử lại") {
                    env.authRoute = .authRetry
                    Task { await env.restoreSessionIfAvailable() }
                }
                AuthSecondary(title: "Đăng xuất") { Task { await env.signOut() } }
            }
        }
    }
}

struct InvitePartnerView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var phase
    @State private var address = ""
    @State private var changing = false
    @State private var busy = false
    @State private var error: String?
    @State private var revokeConfirm = false
    @State private var replaceConfirm = false
    @FocusState private var emailFocus: Bool

    var body: some View {
        AuthPage {
            AuthHeading(title: "UsTwo", wordmark: true)
            AuthArt(asset: "auth-invite-partner", width: 300, compact: emailFocus)
            if let pending = env.onboarding?.invitation, !changing {
                AuthHeading(title: "Đang chờ nhận lời mời", subtitle: pending.emailHint)
                Text("Hết hạn \(pending.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                if pending.status != "sent" {
                    AuthFeedback(message: pending.status == "failed" ? "Máy chủ chưa xác nhận gửi email." : "Đang chờ máy chủ xác nhận gửi email.")
                }
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    UsTwoPrimaryButton("Gửi lại", isLoading: busy) { send(nil, replacing: pending.id) }
                        .disabled(busy || context.date < pending.resendAt)
                }
                AuthSecondary(title: "Đổi email") { changing = true; address = "" }.disabled(busy)
                AuthSecondary(title: "Thu hồi lời mời") { revokeConfirm = true }.disabled(busy)
            } else {
                AuthHeading(title: "Mời người ấy", subtitle: "\(env.onboarding?.displayName ?? "Bạn") ơi, hãy nhập email của người bạn muốn ghép đôi.")
                AuthInputRow(title: "Email của người ấy") {
                    TextField("Nhập email", text: $address).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.emailAddress).textContentType(.emailAddress).focused($emailFocus)
                }
                UsTwoPrimaryButton("Gửi lời mời", isLoading: busy) {
                    if env.onboarding?.invitation != nil { replaceConfirm = true }
                    else { send(address.trimmingCharacters(in: .whitespacesAndNewlines), replacing: nil) }
                }.disabled(busy || !AuthInput.isEmail(address.trimmingCharacters(in: .whitespacesAndNewlines)))
                Text("Chỉ email này có thể dùng lời mời.").font(.footnote).foregroundStyle(UsTwoTheme.textSecondary)
                if changing { AuthSecondary(title: "Hủy đổi email") { changing = false } }
            }
            AuthFeedback(message: error ?? env.authNotice)
            if env.couple == nil {
                AuthSecondary(title: "Kiểm tra lại") { run { await env.refreshOnboarding() } }.disabled(busy)
            }
            AuthSecondary(title: "Đăng xuất") { Task { await env.signOut() } }.disabled(busy)
        }
        .task(id: phase) {
            guard phase == .active else { return }
            await pollOnboarding(env)
        }
        .confirmationDialog("Thu hồi lời mời này?", isPresented: $revokeConfirm, titleVisibility: .visible) {
            Button("Thu hồi", role: .destructive) {
                guard let id = env.onboarding?.invitation?.id else { return }
                run { try await env.revokeCoupleInvitation(id) }
            }
            Button("Hủy", role: .cancel) {}
        }
        .confirmationDialog("Thay email sẽ vô hiệu lời mời cũ.", isPresented: $replaceConfirm, titleVisibility: .visible) {
            Button("Gửi lời mời mới") { send(address.trimmingCharacters(in: .whitespacesAndNewlines), replacing: env.onboarding?.invitation?.id) }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func send(_ email: String?, replacing: UUID?) {
        emailFocus = false
        run { try await env.sendCoupleInvitation(email: email, existing: replacing); changing = false }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await action() } catch { self.error = error.localizedDescription }
        }
    }
}

@MainActor
private func pollOnboarding(_ env: AppEnvironment) async {
    for delay in [0, 5, 10, 20, 30, 45, 60] {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        if Task.isCancelled { return }
        await env.refreshOnboarding()
    }
    if !Task.isCancelled { env.authNotice = "Bạn có thể bấm Kiểm tra lại để xem trạng thái mới." }
}

private struct PairIdentity: View {
    @EnvironmentObject private var env: AppEnvironment
    let couple: CoupleSummary
    var body: some View {
        HStack(spacing: 13) {
            avatar(couple.selfDisplayName, data: env.resolvedSelfAvatarData)
            Image(systemName: "heart").foregroundStyle(authWine).accessibilityHidden(true)
            avatar(couple.partnerDisplayName, data: env.resolvedPartnerAvatarData)
        }
        .frame(maxWidth: .infinity)
        .background { AuthArt(asset: "auth-blossoms", width: 320).allowsHitTesting(false) }
    }

    private func avatar(_ name: String, data: Data?) -> some View {
        VStack(spacing: 5) {
            AvatarBadgeView(initials: String(name.prefix(1)), imageData: data, size: 84, accent: authWine,
                borderColor: UsTwoTheme.divider, borderWidth: 1)
            Text(name).font(.system(.body, design: .serif).weight(.semibold)).foregroundStyle(authWine).lineLimit(2)
        }.frame(maxWidth: 115)
    }
}

public struct PairConfirmationView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var phase
    @State private var displayName = ""
    @State private var busy = false
    @State private var reject = false
    @State private var error: String?

    public var body: some View {
        AuthPage {
            AuthHeading(title: "UsTwo", wordmark: true)
            if let couple = env.couple {
                switch env.authRoute {
                case .pairWaiting, .reconnectWaiting:
                    AuthArt(asset: "auth-waiting", width: 300)
                    AuthHeading(title: "Đang chờ \(couple.partnerDisplayName)", subtitle: "Bạn đã xác nhận ghép đôi.")
                    statusRow(couple.selfDisplayName, confirmed: couple.selfConfirmed)
                    Divider()
                    statusRow(couple.partnerDisplayName, confirmed: couple.partnerConfirmed)
                    UsTwoPrimaryButton("Kiểm tra lại", isLoading: busy) { run { await env.refreshOnboarding() } }
                case .pairDeclined, .reconnectDeclined:
                    AuthArt(asset: "auth-waiting", width: 275)
                    AuthHeading(title: "Lời ghép đôi đã bị từ chối", subtitle: "Hai người cần xác nhận riêng để mở dữ liệu chung.")
                    if env.authRoute == .reconnectDeclined {
                        UsTwoPrimaryButton("Yêu cầu kết nối lại", isLoading: busy) { decide(true) }
                    } else if env.onboarding?.inviteCreatedPair == true {
                        UsTwoPrimaryButton("Kết thúc lời mời", isLoading: busy) { run { try await env.dismissDeclinedPair() } }
                    }
                    AuthSecondary(title: "Kiểm tra lại") { Task { await env.refreshOnboarding() } }
                case .disconnected:
                    AuthArt(asset: "auth-waiting", width: 275)
                    AuthHeading(title: "Kết nối cặp đôi đang tạm ngắt",
                        subtitle: "Mỗi người phải xác nhận kết nối lại. Dữ liệu cũ vẫn theo quyền của phiên bản ghép trước.")
                    UsTwoPrimaryButton(couple.partnerConfirmed ? "Đồng ý kết nối lại" : "Yêu cầu kết nối lại", isLoading: busy) { decide(true) }
                    if couple.partnerConfirmed { AuthSecondary(title: "Từ chối kết nối lại") { reject = true } }
                    AuthSecondary(title: "Kiểm tra lại") { run { await env.refreshOnboarding() } }.disabled(busy)
                default:
                    PairIdentity(couple: couple)
                    AuthHeading(title: "Ghép đôi với \(couple.partnerDisplayName)?", subtitle: "Hãy kiểm tra đúng người trước khi xác nhận.")
                    AuthInputRow(title: "Tên hiển thị của bạn") {
                        TextField("Tên hiển thị", text: $displayName).textContentType(.name)
                    }
                    Text("Cả hai cần xác nhận để bắt đầu.").font(.footnote)
                    UsTwoPrimaryButton("Xác nhận ghép đôi", isLoading: busy) { decide(true) }
                        .disabled(!(1...60).contains(displayName.trimmingCharacters(in: .whitespacesAndNewlines).count))
                    AuthSecondary(title: "Không phải người này") { reject = true }
                    AuthSecondary(title: "Kiểm tra lại") { run { await env.refreshOnboarding() } }.disabled(busy)
                }
            }
            AuthFeedback(message: error ?? env.authNotice)
            if env.couple == nil {
                AuthSecondary(title: "Kiểm tra lại") { run { await env.refreshOnboarding() } }.disabled(busy)
            }
            AuthSecondary(title: "Đăng xuất") { Task { await env.signOut() } }.disabled(busy)
        }
        .onAppear { displayName = env.couple?.selfDisplayName ?? "" }
        .task(id: phase) { if phase == .active { await pollOnboarding(env) } }
        .confirmationDialog("Từ chối kết nối này?", isPresented: $reject, titleVisibility: .visible) {
            Button("Từ chối", role: .destructive) { decide(false) }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func statusRow(_ name: String, confirmed: Bool) -> some View {
        HStack {
            AvatarBadgeView(initials: String(name.prefix(1)), imageData: nil, size: 38, accent: authWine,
                borderColor: UsTwoTheme.divider, borderWidth: 1)
            Text(name).font(.body.weight(.semibold))
            Spacer()
            Label(confirmed ? "Đã xác nhận" : "Đang chờ", systemImage: confirmed ? "checkmark.circle.fill" : "clock")
                .foregroundStyle(confirmed ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
        }.frame(minHeight: 52)
    }

    private func decide(_ accept: Bool) {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = name.isEmpty ? env.couple?.selfDisplayName ?? "" : name
        run { try await env.confirmPair(displayName: final, accept: accept); if accept { UsTwoHaptics.success() } }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await action() } catch { self.error = error.localizedDescription }
        }
    }
}

struct CoupleConnectedView: View {
    @EnvironmentObject private var env: AppEnvironment
    var body: some View {
        AuthPage {
            AuthHeading(title: "UsTwo", wordmark: true)
            AuthArt(asset: "auth-swallows", width: 320)
            AuthHeading(title: "Hai bạn đã kết nối")
            if let couple = env.couple { PairIdentity(couple: couple) }
            UsTwoPrimaryButton("Thiết lập cùng nhau") { env.authRoute = .coupleSetup }
        }
    }
}

struct CoupleFirstSetupView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var avatar: PhotosPickerItem?
    @State private var cover: PhotosPickerItem?
    @State private var name = ""
    @State private var label = ""
    @State private var date = Date()
    @State private var hasDate = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        AuthPage {
            AuthHeading(title: "Thiết lập cùng nhau", subtitle: "Hai bạn có thể cập nhật các mục này sau trong Hai đứa.")
            AuthInputRow(title: "Tên chung") { TextField("Tên chung", text: $name) }
            Toggle("Đặt ngày bắt đầu", isOn: $hasDate).tint(authWine)
            if hasDate {
                DatePicker("Ngày bắt đầu", selection: $date, in: ...Date(), displayedComponents: .date)
                if let timezone = env.couple?.timezone,
                   let count = CoupleCalendarMath.loveDayCount(startDate: date, now: env.clock.now, timeZoneIdentifier: timezone) {
                    Text("\(count) \(CoupleCalendarMath.normalizedCounterLabel(label))").font(.footnote)
                }
            }
            AuthInputRow(title: "Nhãn bộ đếm") { TextField("Nhãn bộ đếm", text: $label) }
            PhotosPicker(selection: $avatar, matching: .images, preferredItemEncoding: .current) { Text(avatar == nil ? "Chọn ảnh đại diện của bạn" : "Đổi ảnh đại diện đã chọn") }
                .frame(minHeight: 44)
            PhotosPicker(selection: $cover, matching: .images, preferredItemEncoding: .current) { Text(cover == nil ? "Chọn ảnh bìa chung" : "Đổi ảnh bìa đã chọn") }
                .frame(minHeight: 44)
            AuthFeedback(message: error)
            if error != nil {
                AuthSecondary(title: "Tải lại bản mới") {
                    Task {
                        busy = true
                        defer { busy = false }
                        await env.refreshOnboarding()
                        syncSetupFieldsFromCouple()
                        error = nil
                    }
                }.disabled(busy)
            }
            UsTwoPrimaryButton("Lưu và bắt đầu", isLoading: busy) { complete(save: true) }
                .disabled(busy)
            AuthSecondary(title: "Để sau") { complete(save: false) }.disabled(busy)
        }
        .onAppear {
            syncSetupFieldsFromCouple()
        }
    }

    private func syncSetupFieldsFromCouple() {
        guard let c = env.couple else { return }
        name = c.relationshipName
        label = c.dayCounterLabel
        hasDate = c.startDate != nil
        date = c.startDate ?? env.clock.now
    }

    private func complete(save: Bool) {
        guard !busy, let c = env.couple else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if save && (!(1...80).contains(trimmed.count) || label.count > 40) {
            error = "Tên chung dài từ 1 đến 80 ký tự và nhãn bộ đếm tối đa 40 ký tự."
            return
        }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                if save {
                    if let avatar {
                        guard let data = try await avatar.loadTransferable(type: Data.self) else { throw OnboardingError.retry }
                        try await env.updateSelfAvatarMedia(imageData: data)
                        self.avatar = nil
                    }
                    if let cover {
                        guard let data = try await cover.loadTransferable(type: Data.self) else { throw OnboardingError.retry }
                        try await env.updateCoupleCoverMedia(imageData: data)
                        self.cover = nil
                    }
                    try await env.saveFirstCoupleFields(c, name: trimmed, date: hasDate ? date : nil, label: label)
                }
                try await env.completeCoupleSetup()
            } catch { self.error = error.localizedDescription }
        }
    }
}
