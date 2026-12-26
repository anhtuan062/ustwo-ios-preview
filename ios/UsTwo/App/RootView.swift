import SwiftUI

public struct RootView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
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

            // Face ID / Passcode Lock overlay (blocks deep link navigation until unlocked, AC08)
            if env.authRoute == .ready && !env.appLock.isUnlocked {
                AppLockOverlayView()
            }

            // App Switcher privacy curtain
            if env.appLock.isPrivacyCurtainVisible {
                ZStack {
                    UsTwoAmbientBackground()
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(UsTwoTheme.accentSoft)
                                .frame(width: 88, height: 88)
                            Image(systemName: "heart.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(UsTwoTheme.accentGradient)
                        }
                        Text("UsTwo")
                            .font(UsTwoTheme.editorialDisplay(30))
                        Text("Không gian riêng tư")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }

            #if USTWO_PREVIEW
            PreviewFloatingOverlay()
            #endif
        }
        .tint(UsTwoTheme.accent)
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

/// Exact five-tab navigation shell required by Section 4 (no admin tabs, no dead buttons).
public struct MainFiveTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var env = env
        TabView(selection: $env.selectedTab) {
            HomeTabView()
                .tabItem { Label("Trang chủ", systemImage: "house.fill") }
                .tag(MainTab.home)

            MapTabView()
                .tabItem { Label("Bản đồ", systemImage: "map.fill") }
                .tag(MainTab.map)

            CaptureTabView()
                .tabItem { Label("Chụp", systemImage: "camera.circle.fill") }
                .tag(MainTab.capture)

            ChatTabView()
                .tabItem { Label("Trò chuyện", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(MainTab.chat)

            UsTabView()
                .tabItem { Label("Hai đứa", systemImage: "heart.text.square.fill") }
                .tag(MainTab.us)
        }
        .tint(UsTwoTheme.accent)
    }
}

private struct AppLockOverlayView: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        ZStack {
            UsTwoAmbientBackground()
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(UsTwoTheme.accentSoft)
                        .frame(width: 96, height: 96)
                    Image(systemName: "lock.heart.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(UsTwoTheme.accentGradient)
                }
                VStack(spacing: 6) {
                    Text("UsTwo đang được khóa")
                        .font(UsTwoTheme.editorialTitle(24))
                    Text("Xác thực bằng Face ID hoặc mật mã iPhone để mở không gian riêng của hai bạn.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                if let err = env.appLock.lastAuthError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }
                UsTwoPrimaryButton("Mở khóa bằng Face ID", systemImage: "faceid") {
                    Task {
                        if await env.appLock.unlock() {
                            env.flushPendingDeepLinkAfterUnlock()
                        }
                    }
                }
                .frame(maxWidth: 260)
            }
            .padding(28)
            .usTwoCard(cornerRadius: UsTwoTheme.cornerLG)
            .padding(24)
        }
        .task {
            if await env.appLock.unlock() {
                env.flushPendingDeepLinkAfterUnlock()
            }
        }
    }
}
