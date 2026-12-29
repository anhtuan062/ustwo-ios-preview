import Foundation
import LocalAuthentication
import Observation

/// Manages Face ID / Touch ID + system passcode fallback, App Switcher privacy curtain,
/// and defers widget/notification deep links until unlock completes (AC08).
@MainActor
@Observable
public final class AppLockManager {
    public private(set) var isLockEnabled: Bool
    public private(set) var isUnlocked: Bool
    public private(set) var isPrivacyCurtainVisible: Bool = false
    public private(set) var lastAuthError: String?
    public var pendingDeepLink: UsTwoDeepLink?

    private let store: SecureStoreProtocol
    private var isEvaluatingUnlock = false

    public init(store: SecureStoreProtocol) {
        self.store = store
        let enabled = store.getString(forKey: KeychainStore.Key.appLockEnabled) == "true"
        self.isLockEnabled = enabled
        self.isUnlocked = !enabled
    }

    public var biometryDisplayName: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "mật mã"
        }
    }

    public func setLockEnabled(_ enabled: Bool) {
        if enabled {
            let context = LAContext()
            var authError: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
                isLockEnabled = false
                isUnlocked = true
                lastAuthError = "iPhone chưa bật \(biometryDisplayName) hoặc mật mã màn hình nên không thể bật khóa ứng dụng."
                return
            }
        }
        lastAuthError = nil
        isLockEnabled = enabled
        try? store.setString(enabled ? "true" : "false", forKey: KeychainStore.Key.appLockEnabled)
        if !enabled {
            isUnlocked = true
        }
    }

    /// Requires real biometric/passcode verification when turning OFF an active app lock (S10).
    public func setLockEnabledWithAuthentication(_ enabled: Bool) async -> Bool {
        if enabled {
            setLockEnabled(true)
            return isLockEnabled
        }
        guard isLockEnabled else { return true }
        let context = LAContext()
        context.localizedFallbackTitle = "Dùng mật mã iPhone"
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            lastAuthError = "Xác thực không khả dụng. Khóa ứng dụng vẫn đang bật."
            return false
        }
        do {
            let verified = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Xác nhận danh tính để tắt khóa ứng dụng UsTwo"
            )
            if verified {
                setLockEnabled(false)
                return true
            }
            lastAuthError = "Xác thực không thành công."
            return false
        } catch let laError as LAError where laError.code == .userCancel || laError.code == .systemCancel || laError.code == .appCancel {
            lastAuthError = nil
            return false
        } catch {
            lastAuthError = "Chưa xác thực được danh tính. Khóa ứng dụng vẫn đang bật."
            return false
        }
    }

    public func handleScenePhaseBackgrounded() {
        isPrivacyCurtainVisible = true
        if isLockEnabled {
            isUnlocked = false
        }
    }

    public func coverForInactivity() {
        isPrivacyCurtainVisible = true
    }

    public func handleScenePhaseActive() {
        isPrivacyCurtainVisible = false
        if !isLockEnabled {
            isUnlocked = true
        }
    }

    public func enqueueDeepLink(_ link: UsTwoDeepLink) {
        pendingDeepLink = link
    }

    public func consumePendingDeepLinkIfUnlocked() -> UsTwoDeepLink? {
        guard isUnlocked, let link = pendingDeepLink else { return nil }
        pendingDeepLink = nil
        return link
    }

    /// Authenticate with biometrics or device passcode fallback (LAContext.deviceOwnerAuthentication).
    public func unlock(reason: String = "Mở khóa UsTwo để xem nội dung riêng tư của hai bạn") async -> Bool {
        guard isLockEnabled else {
            isUnlocked = true
            return true
        }
        guard !isEvaluatingUnlock else { return false }
        isEvaluatingUnlock = true
        defer { isEvaluatingUnlock = false }
        let context = LAContext()
        context.localizedFallbackTitle = "Dùng mật mã iPhone"
        var error: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastAuthError = "Thiết bị chưa bật Face ID hoặc mật mã màn hình."
            return false
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            isUnlocked = success
            lastAuthError = success ? nil : "Xác thực không thành công."
            return success
        } catch let authError as LAError where [.userCancel, .systemCancel, .appCancel, .notInteractive].contains(authError.code) {
            lastAuthError = nil
            return false
        } catch {
            lastAuthError = "Không thể mở khóa. Vui lòng thử lại."
            return false
        }
    }

    /// Standalone check for biometric-gated letters/notes.
    public func authenticateSensitiveContent(reason: String = "Xác nhận danh tính để mở nội dung riêng tư") async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true // Graceful fallback on simulators without passcode
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
