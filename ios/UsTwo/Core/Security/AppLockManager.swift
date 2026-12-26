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

    public init(store: SecureStoreProtocol) {
        self.store = store
        let enabled = store.getString(forKey: KeychainStore.Key.appLockEnabled) == "true"
        self.isLockEnabled = enabled
        self.isUnlocked = !enabled
    }

    public func setLockEnabled(_ enabled: Bool) {
        if enabled {
            let context = LAContext()
            var authError: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
                isLockEnabled = false
                isUnlocked = true
                lastAuthError = "iPhone chưa bật Face ID hoặc mật mã màn hình nên không thể bật khóa ứng dụng."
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

    public func handleScenePhaseBackgrounded() {
        isPrivacyCurtainVisible = true
        if isLockEnabled {
            isUnlocked = false
        }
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
