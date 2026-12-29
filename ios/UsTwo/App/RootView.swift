import SwiftUI

public struct RootView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        ZStack {
            Group {
                switch env.authRoute {
                case .booting, .authCallback, .authRetry, .notProvisioned:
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
                    if env.appLock.isUnlocked && !env.awaitingUnlockValidation { MainFiveTabView() }
                    else { UsTwoTheme.background.ignoresSafeArea() }
                }
            }
            // Lock overlay (Face ID or device passcode — U49 / AC08)
            if env.authRoute == .ready && (!env.appLock.isUnlocked || env.awaitingUnlockValidation) {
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
        .preferredColorScheme(env.authRoute == .ready && env.forceDarkMode ? .dark : .light)
        .tint(UsTwoTheme.accent)
        .onChange(of: env.appLock.isUnlocked) { _, unlocked in
            if !unlocked {
                env.voiceHaptic.stopAllPlayback()
                env.pendingWidgetApproval = nil
            }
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
    @Environment(AppEnvironment.self) private var env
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
        .onChange(of: scenePhase, initial: true) { _, phase in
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
