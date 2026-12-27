import SwiftUI

public struct RootView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var bindableEnv = env
        ZStack {
            Group {
                switch env.authRoute {
                case .unconfigured:
                    ConfigurationMissingView()
                case .login:
                    LoginView()
                case .deviceReplacement(let existingName, let lastSeen):
                    DeviceReplacementView(existingDeviceName: existingName, lastSeenAt: lastSeen)
                case .pairConfirmation:
                    PairConfirmationView()
                case .disconnected:
                    DisconnectedPairView()
                case .ready:
                    MainFiveTabView()
                }
            }

            // Full-screen Partner Screen-Takeover Interaction Overlay (above tabs, below AppLock)
            if env.authRoute == .ready, env.appLock.isUnlocked, let incomingTouch = env.incomingScreenTouch {
                PartnerScreenTouchOverlay(
                    touch: incomingTouch,
                    onDismiss: {
                        env.dismissIncomingScreenTouch()
                    },
                    onOpenNoteReply: {
                        env.openScreenTouchComposer(initialTab: 1)
                    }
                )
                .zIndex(50)
                .transition(.opacity)
            }

            // Lock overlay (Face ID or device passcode — U49 / AC08)
            if env.authRoute == .ready && !env.appLock.isUnlocked {
                AppLockOverlayView()
            }

            // App Switcher privacy curtain
            if env.appLock.isPrivacyCurtainVisible {
                ZStack {
                    UsTwoTheme.background.ignoresSafeArea()
                    VStack(spacing: 10) {
                        Image(systemName: "heart")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(UsTwoTheme.accent)
                        Text("UsTwo")
                            .font(UsTwoTheme.editorialDisplay(28))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                }
            }

            #if USTWO_PREVIEW
            PreviewFloatingOverlay()
            #endif
        }
        .preferredColorScheme(env.forceDarkMode ? .dark : nil)
        .tint(UsTwoTheme.accent)
        .onChange(of: env.appLock.isUnlocked) { _, unlocked in
            if !unlocked {
                env.voiceHaptic.stopAllPlayback()
            }
        }
        .sheet(isPresented: $bindableEnv.showScreenTouchComposer) {
            ScreenTouchComposerSheet(initialTab: env.screenTouchComposerInitialTab)
        }
        .alert("Thông báo", isPresented: Binding(
            get: { env.globalBannerMessage != nil },
            set: { if !$0 { env.globalBannerMessage = nil } }
        )) {
            Button("Đã hiểu", role: .cancel) { env.globalBannerMessage = nil }
        } message: {
            Text(env.globalBannerMessage ?? "")
        }
    }
}

/// Five-tab navigation shell (V10):
/// Hôm nay -> Bản đồ -> Khoảnh khắc (Locket) -> Chat -> Hai đứa
public struct MainFiveTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var env = env
        TabView(selection: $env.selectedTab) {
            HomeTabView()
                .tabItem {
                    Label("Hôm nay", systemImage: "sun.max")
                        .environment(\.symbolVariants, env.selectedTab == .home ? .fill : .none)
                }
                .tag(MainTab.home)
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)

            MapTabView()
                .tabItem {
                    Label("Bản đồ", systemImage: "map")
                        .environment(\.symbolVariants, env.selectedTab == .map ? .fill : .none)
                }
                .tag(MainTab.map)
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)

            CaptureTabView()
                .tabItem {
                    Label("Khoảnh khắc", systemImage: "camera")
                        .environment(\.symbolVariants, env.selectedTab == .capture ? .fill : .none)
                }
                .tag(MainTab.capture)
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)

            ChatTabView()
                .tabItem {
                    Label("Chat", systemImage: "bubble.left")
                        .environment(\.symbolVariants, env.selectedTab == .chat ? .fill : .none)
                }
                .tag(MainTab.chat)
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)

            UsTabView()
                .tabItem {
                    Label("Hai đứa", systemImage: "person.2")
                        .environment(\.symbolVariants, env.selectedTab == .us ? .fill : .none)
                }
                .tag(MainTab.us)
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        }
        .tint(UsTwoTheme.accent)
    }
}

private struct AppLockOverlayView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var isAuthenticating = false

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(UsTwoTheme.accent)
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text("UsTwo đang được khóa")
                        .font(UsTwoTheme.editorialTitle(24))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text("Xác thực bằng Face ID hoặc mật mã iPhone để tiếp tục.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                if let err = env.appLock.lastAuthError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .multilineTextAlignment(.center)
                }

                UsTwoPrimaryButton("Mở khóa", systemImage: "lock.open", isLoading: isAuthenticating) {
                    Task { await attemptUnlock() }
                }
                .frame(maxWidth: 240)
            }
            .padding(28)
        }
        .task {
            await attemptUnlock()
        }
    }

    private func attemptUnlock() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if await env.appLock.unlock() {
            env.flushPendingDeepLinkAfterUnlock()
        }
    }
}
