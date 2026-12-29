import Foundation

public struct CoupleInvitationSummary: Decodable, Equatable, Sendable {
    let id: UUID
    let emailHint: String
    let status: String
    let expiresAt: Date
    let resendAt: Date
}

public struct IncomingCoupleInvitation: Decodable, Equatable, Sendable {
    let id: UUID
    let email: String
    let inviterName: String
    let expiresAt: Date
    let requiresPassword: Bool
}

public struct OnboardingSnapshot: Decodable, Equatable, Sendable {
    let state: String
    let displayName: String
    let invitation: CoupleInvitationSummary?
    let couple: CoupleSummary?
    let inviteCreatedPair: Bool?
}

public protocol PrivateOnboardingGateway: Sendable {
    func verifiedSession() async throws -> AuthSessionInfo?
    func resolveAuthLink(token: String, invitation: UUID?, magicLink: Bool) async throws -> IncomingCoupleInvitation?
    func finishRecovery(password: String) async throws
    func discardTemporaryAuth() async
    func finishInvitationAccount(id: UUID, name: String, password: String?) async throws -> AuthSessionInfo
    func inspectInvitation(id: UUID) async throws -> IncomingCoupleInvitation
    func claimInvitation(id: UUID) async throws
    func onboardingSnapshot() async throws -> OnboardingSnapshot
    func sendInvitation(email: String?, replacing: UUID?) async throws
    func revokeInvitation(id: UUID) async throws
    func confirmPairVersion(coupleId: UUID, version: Int, displayName: String, accept: Bool) async throws
    func finishCoupleSetup(coupleId: UUID, version: Int) async throws
    func saveFirstCoupleFields(_ previous: CoupleSummary, name: String, date: Date?, label: String) async throws
    func cancelInvitedPair(coupleId: UUID, version: Int) async throws
}

enum OnboardingError: LocalizedError {
    case invitationUnavailable, linkUnavailable, deliveryUnavailable, anotherAccount, retry

    var errorDescription: String? {
        switch self {
        case .invitationUnavailable: return "Lời mời đã hết hạn, bị thu hồi hoặc dành cho tài khoản khác."
        case .linkUnavailable: return "Liên kết đã hết hạn hoặc đã dùng. Hãy yêu cầu liên kết mới."
        case .deliveryUnavailable: return "Máy chủ chưa xác nhận gửi email. Hãy kiểm tra trạng thái rồi thử lại."
        case .anotherAccount: return "Hãy đăng xuất tài khoản hiện tại trước khi mở liên kết này."
        case .retry: return "Chưa thể xác minh trạng thái. Hãy kiểm tra kết nối và thử lại."
        }
    }
}
