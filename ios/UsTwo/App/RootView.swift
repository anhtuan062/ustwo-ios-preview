import SwiftUI

public struct RootView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isLaunchSplashVisible = true
    @State private var launchSplashExiting = false
    @State private var hasCompletedLaunchSplash = false
    @State private var launchSplashStartedAt = Date()
    @State private var launchSplashTask: Task<Void, Never>?
    @State private var cachedSplashIdentity: CachedSplashIdentity?
    @State private var cachedSelfAvatarData: Data?
    @State private var cachedPartnerAvatarData: Data?

    private var shouldRenderLaunchSplashOverlay: Bool {
        isLaunchSplashVisible && !env.hidePreviewChromeForCapture
    }

    private var splashShowsCoupleIdentity: Bool {
        !env.appLock.isLockEnabled
    }

    public var body: some View {
        ZStack {
            Group {
                switch env.authRoute {
                case .booting:
                    if shouldRenderLaunchSplashOverlay {
                        UsTwoPaperPalette.background.ignoresSafeArea()
                    } else {
                        AuthRouteStatusView()
                    }
                case .authCallback, .authRetry, .notProvisioned:
                    AuthRouteStatusView()
                case .unconfigured:
                    ConfigurationMissingView()
                case .login:
                    LoginView()
                case .recovery:
                    AuthPasswordCompletionView(invitation: nil)
                case .invitationRegistration:
                    if let invitation = env.incomingInvitation {
                        AuthPasswordCompletionView(invitation: invitation)
                    } else {
                        AuthRouteStatusView()
                    }
                case .deviceReplacement(let existingName, let lastSeen):
                    DeviceReplacementView(existingDeviceName: existingName, lastSeenAt: lastSeen)
                case .invitePartner, .invitationWaiting:
                    InvitePartnerView()
                case .pairConfirmation, .pairWaiting, .pairDeclined, .reconnectWaiting, .reconnectDeclined, .disconnected:
                    PairConfirmationView()
                case .coupleConnected:
                    CoupleConnectedView()
                case .coupleSetup:
                    CoupleFirstSetupView()
                case .ready:
                    if env.appLock.isUnlocked && !env.awaitingUnlockValidation {
                        MainFiveTabView()
                            .scaleEffect(shouldRenderLaunchSplashOverlay && !launchSplashExiting && !reduceMotion ? 0.985 : 1.0)
                            .animation(reduceMotion ? .none : .easeOut(duration: 0.30), value: launchSplashExiting)
                    } else {
                        UsTwoTheme.background.ignoresSafeArea()
                    }
                }
            }

            // Cold-launch animated Couple Avatar Splash with smooth Zoom-Out + Fade handoff
            if shouldRenderLaunchSplashOverlay {
                UsTwoAnimatedSplashView(
                    coupleName: env.couple?.relationshipName ?? cachedSplashIdentity?.coupleName,
                    selfName: env.couple?.selfDisplayName ?? cachedSplashIdentity?.selfName,
                    partnerName: env.couple != nil ? env.partnerDisplayLabel : cachedSplashIdentity?.partnerName,
                    selfAvatarData: env.resolvedSelfAvatarData ?? cachedSelfAvatarData,
                    partnerAvatarData: env.resolvedPartnerAvatarData ?? cachedPartnerAvatarData,
                    isAuthCallback: env.authRoute == .authCallback,
                    showAvatars: splashShowsCoupleIdentity
                )
                .scaleEffect(launchSplashExiting && !reduceMotion ? 1.06 : 1.0)
                .opacity(launchSplashExiting ? 0.0 : 1.0)
                .allowsHitTesting(!launchSplashExiting)
                .zIndex(5)
            }

            // Lock overlay (Face ID or device passcode — U49 / AC08)
            if env.authRoute == .ready && (!env.appLock.isUnlocked || env.awaitingUnlockValidation) {
                AppLockOverlayView()
                    .zIndex(10)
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
                .zIndex(20)
            }

            #if USTWO_PREVIEW
            PreviewFloatingOverlay()
                .zIndex(30)
            #endif
        }
        .preferredColorScheme(env.authRoute == .ready && env.forceDarkMode ? .dark : .light)
        .tint(UsTwoTheme.accent)
        .onAppear {
            if env.hidePreviewChromeForCapture {
                isLaunchSplashVisible = false
                hasCompletedLaunchSplash = true
                return
            }
            launchSplashStartedAt = Date()
            if splashShowsCoupleIdentity {
                cachedSplashIdentity = env.splashCache.loadIdentity()
                cachedSelfAvatarData = env.splashCache.loadSelfAvatarData()
                cachedPartnerAvatarData = env.splashCache.loadPartnerAvatarData()
            }
            evaluateLaunchSplashDismissal()
        }
        .usTwoOnChange(of: env.authRoute) { _, _ in
            evaluateLaunchSplashDismissal()
        }
        .usTwoOnChange(of: env.hasCompletedInitialBootstrap) { _, _ in
            evaluateLaunchSplashDismissal()
        }
        .usTwoOnChange(of: env.appLock.isUnlocked) { _, unlocked in
            if !unlocked {
                env.voiceHaptic.stopAllPlayback()
                env.pendingWidgetApproval = nil
            }
            evaluateLaunchSplashDismissal()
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

    private func evaluateLaunchSplashDismissal() {
        guard isLaunchSplashVisible, !hasCompletedLaunchSplash, !launchSplashExiting else { return }

        switch env.authRoute {
        case .booting, .authCallback:
            return
        case .ready:
            if !env.appLock.isUnlocked || env.awaitingUnlockValidation {
                scheduleLaunchSplashDismissal(after: 0.18, exitDuration: 0.22)
                return
            }
            let elapsed = Date().timeIntervalSince(launchSplashStartedAt)
            let minimumDisplay: TimeInterval = reduceMotion ? 0.22 : 0.72
            let maximumWait: TimeInterval = reduceMotion ? 0.45 : 1.45

            if env.hasCompletedInitialBootstrap {
                let remaining = max(0, minimumDisplay - elapsed)
                scheduleLaunchSplashDismissal(after: remaining, exitDuration: reduceMotion ? 0.18 : 0.30)
            } else {
                let remainingCap = max(0, maximumWait - elapsed)
                scheduleLaunchSplashDismissal(after: remainingCap, exitDuration: reduceMotion ? 0.18 : 0.30)
            }
        default:
            let elapsed = Date().timeIntervalSince(launchSplashStartedAt)
            let minimumBrief: TimeInterval = reduceMotion ? 0.0 : 0.26
            scheduleLaunchSplashDismissal(after: max(0, minimumBrief - elapsed), exitDuration: 0.22)
        }
    }

    private func scheduleLaunchSplashDismissal(after delay: TimeInterval, exitDuration: TimeInterval) {
        launchSplashTask?.cancel()
        launchSplashTask = Task { @MainActor in
            if delay > 0.01 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled, isLaunchSplashVisible, !launchSplashExiting else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .easeOut(duration: exitDuration)) {
                launchSplashExiting = true
            }
            try? await Task.sleep(nanoseconds: UInt64((exitDuration + 0.04) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            isLaunchSplashVisible = false
            hasCompletedLaunchSplash = true
        }
    }
}

/// Five-tab navigation shell (V10):
/// Hôm nay -> Bản đồ -> Khoảnh khắc (Locket) -> Chat -> Hai đứa
public struct MainFiveTabView: View {
    @EnvironmentObject private var env: AppEnvironment

    public var body: some View {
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
                .badge(tabBadge(env.unseenPartnerMomentCount))
                .toolbarBackground(UsTwoTheme.background, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)

            ChatTabView()
                .tabItem {
                    Label("Chat", systemImage: "bubble.left")
                        .environment(\.symbolVariants, env.selectedTab == .chat ? .fill : .none)
                }
                .tag(MainTab.chat)
                .badge(tabBadge(env.unreadChatCount))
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

    private func tabBadge(_ count: Int) -> Text? {
        guard count > 0 else { return nil }
        return Text(count > 99 ? "99+" : "\(count)")
    }
}

private struct AppLockOverlayView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAuthenticating = false
    @State private var shouldAutoUnlock = true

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
                    Text("Xác thực bằng \(env.appLock.biometryDisplayName) hoặc mật mã iPhone để tiếp tục.")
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
                if let notice = env.authNotice {
                    Text(notice).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                }
                Button("Đăng xuất") { Task { await env.signOut() } }
                    .frame(minHeight: 44)
            }
            .padding(28)
        }
        .usTwoOnChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background {
                shouldAutoUnlock = true
            } else if phase == .active && shouldAutoUnlock {
                shouldAutoUnlock = false
                Task { await attemptUnlock() }
            }
        }
    }

    private func attemptUnlock() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let unlocked: Bool
        if env.appLock.isUnlocked {
            unlocked = true
        } else {
            unlocked = await env.appLock.unlock()
        }
        if unlocked {
            await env.finishUnlockOrBootstrap()
        }
    }
}
