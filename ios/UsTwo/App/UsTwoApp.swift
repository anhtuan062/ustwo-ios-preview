import SwiftData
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

    private let modelContainer: ModelContainer
    @State private var env: AppEnvironment

    init() {
        let schema = Schema([OutboxItem.self, PendingLocationRevocation.self, SyncCursorState.self])
        #if USTWO_PREVIEW
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [config])
        self.modelContainer = container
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
            modelContext: container.mainContext,
            seenStore: MomentSeenStore(defaults: previewDefaults)
        )
        _env = State(initialValue: environment)
        #else
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        let container = (try? ModelContainer(for: schema, configurations: [config]))
            ?? (try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
        self.modelContainer = container
        let environment = AppEnvironment(modelContext: container.mainContext)
        _env = State(initialValue: environment)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env)
                .modelContainer(modelContainer)
                .tint(UsTwoTheme.accent)
                .onAppear {
                    appDelegate.environment = env
                    Task { await env.restoreSessionIfAvailable() }
                }
                .onOpenURL { url in
                    env.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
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
