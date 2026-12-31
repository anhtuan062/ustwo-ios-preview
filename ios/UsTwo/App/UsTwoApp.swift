import SwiftUI
import UIKit

final class UsTwoAppDelegate: NSObject, UIApplicationDelegate {
    weak var environment: AppEnvironment?

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in
            environment?.notificationService.handleRegisteredDeviceToken(deviceToken)
        }
    }
}

@main
struct UsTwoApp: App {
    @UIApplicationDelegateAdaptor(UsTwoAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var env: AppEnvironment

    init() {
        #if USTWO_PREVIEW
        let previewStore = PreviewWorldStore()
        let previewGateway = PreviewBackendGateway(store: previewStore)
        let memKeys = InMemorySecureStore()
        try? memKeys.setString(PreviewRole.an.userId.uuidString, forKey: KeychainStore.Key.userId)
        try? memKeys.setString("preview-token", forKey: KeychainStore.Key.accessToken)
        let previewDefaults = UserDefaults(suiteName: "ustwo.preview.\(UUID().uuidString)") ?? .standard
        let environment = AppEnvironment(
            config: AppConfig(
                supabaseURL: nil, supabasePublishableKey: "", buildFlavor: .core,
                appGroupIdentifier: nil, apnsEnvironment: "development",
                widgetsEnabled: false, apnsEnabled: false
            ),
            clock: previewStore.clock,
            secureStore: memKeys,
            gateway: previewGateway,
            syncStore: LocalSyncStore(inMemoryOnly: true),
            seenStore: MomentSeenStore(defaults: previewDefaults)
        )
        _env = StateObject(wrappedValue: environment)
        #else
        let environment = AppEnvironment(syncStore: LocalSyncStore(inMemoryOnly: false))
        _env = StateObject(wrappedValue: environment)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(env)
                .tint(UsTwoTheme.accent)
                .onAppear {
                    appDelegate.environment = env
                    Task { await env.restoreSessionIfAvailable() }
                }
                .onOpenURL { url in
                    env.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .inactive:
                        env.appLock.coverForInactivity()
                    case .background:
                        if env.appLock.isLockEnabled && env.authRoute == .ready { env.awaitingUnlockValidation = true }
                        env.appLock.handleScenePhaseBackgrounded()
                        env.voiceHaptic.stopAllPlayback()
                    case .active:
                        env.appLock.handleScenePhaseActive()
                        if env.appLock.isUnlocked {
                            Task {
                                await env.finishUnlockOrBootstrap()
                                await env.refreshOnboarding()
                                await env.refreshDelta()
                            }
                        }
                    @unknown default:
                        break
                    }
                }
        }
    }
}
