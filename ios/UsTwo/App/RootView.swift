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
                UsTwoTheme.background
                    .ignoresSafeArea()
                    .overlay(
                        VStack(spacing: 10) {
                            Image(systemName: "heart.circle.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(UsTwoTheme.accent)
                            Text("UsTwo")
                                .font(.title2.weight(.semibold))
                        }
                    )
            }

            #if USTWO_PREVIEW
            PreviewFloatingOverlay()
            #endif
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
    }
}

private struct AppLockOverlayView: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.heart.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(UsTwoTheme.accent)
                Text("UsTwo đang được khóa")
                    .font(.title3.weight(.semibold))
                Text("Xác thực bằng Face ID hoặc mật mã iPhone để tiếp tục.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)
                if let err = env.appLock.lastAuthError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }
                UsTwoPrimaryButton("Mở khóa", systemImage: "faceid") {
                    Task {
                        if await env.appLock.unlock() {
                            env.flushPendingDeepLinkAfterUnlock()
                        }
                    }
                }
                .frame(maxWidth: 260)
            }
            .padding(32)
        }
        .task {
            if await env.appLock.unlock() {
                env.flushPendingDeepLinkAfterUnlock()
            }
        }
    }
}
