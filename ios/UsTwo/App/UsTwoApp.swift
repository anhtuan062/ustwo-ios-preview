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
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        let container = (try? ModelContainer(for: schema, configurations: [config]))
            ?? (try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
        self.modelContainer = container
        let environment = AppEnvironment(modelContext: container.mainContext)
        _env = State(initialValue: environment)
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
                    case .background, .inactive:
                        env.appLock.handleScenePhaseBackgrounded()
                    case .active:
                        env.appLock.handleScenePhaseActive()
                        if env.appLock.isUnlocked {
                            env.flushPendingDeepLinkAfterUnlock()
                            Task { await env.refreshDelta() }
                        }
                    @unknown default:
                        break
                    }
                }
        }
    }
}
