import SwiftUI
import UIKit

// MARK: - Warm Paper Shimmer & Skeleton Primitives (iOS 16.4+)

/// Editorial warm-paper shimmer sweep for skeleton loading states.
/// Respects Reduce Motion by falling back to a calm static fill.
public struct UsTwoShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool
    @State private var phase: CGFloat = -1.15

    public func body(content: Content) -> some View {
        content
            .overlay {
                if active && !reduceMotion {
                    GeometryReader { geo in
                        let width = max(geo.size.width, 120)
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: Color.white.opacity(0.62), location: 0.48),
                                .init(color: Color.white.opacity(0.18), location: 0.62),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: width * 0.85)
                        .offset(x: phase * width * 1.5)
                    }
                    .allowsHitTesting(false)
                    .mask(content)
                }
            }
            .onAppear {
                guard active && !reduceMotion else { return }
                phase = -1.15
                withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                    phase = 1.25
                }
            }
    }
}

public extension View {
    func usTwoShimmer(active: Bool = true) -> some View {
        modifier(UsTwoShimmerModifier(active: active))
    }
}

/// Reusable warm-paper skeleton rectangle that blends naturally with UsTwo's editorial surface palette.
public struct UsTwoSkeletonBlock: View {
    let cornerRadius: CGFloat
    let tint: Color

    public init(
        cornerRadius: CGFloat = 12,
        tint: Color = UsTwoPaperPalette.controlSurface
    ) {
        self.cornerRadius = cornerRadius
        self.tint = tint
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(tint)
            .usTwoShimmer()
    }
}

// MARK: - Animated Couple Avatar Launch Splash

/// Signature warm-paper launch splash replacing the default system spinner.
/// - When unlocked with cached avatars: two circular portraits glide together with a wine heart medallion.
/// - Fallback (first launch, logged out, or App Lock enabled): editorial swallow illustration + serif wordmark.
/// - Shows a delicate hairline progress sweep only if verification takes longer than 0.45s.
public struct UsTwoAnimatedSplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let coupleName: String?
    let selfName: String?
    let partnerName: String?
    let selfAvatarData: Data?
    let partnerAvatarData: Data?
    let isAuthCallback: Bool
    let showAvatars: Bool

    @State private var stageRevealed = false
    @State private var heartPopped = false
    @State private var wordmarkVisible = false
    @State private var showProgressTrack = false
    @State private var progressSweep: CGFloat = -0.55

    public init(
        coupleName: String? = nil,
        selfName: String? = nil,
        partnerName: String? = nil,
        selfAvatarData: Data? = nil,
        partnerAvatarData: Data? = nil,
        isAuthCallback: Bool = false,
        showAvatars: Bool = true
    ) {
        self.coupleName = coupleName
        self.selfName = selfName
        self.partnerName = partnerName
        self.selfAvatarData = selfAvatarData
        self.partnerAvatarData = partnerAvatarData
        self.isAuthCallback = isAuthCallback
        self.showAvatars = showAvatars
    }

    private var selfImage: UIImage? {
        guard showAvatars, let data = selfAvatarData else { return nil }
        return UIImage(data: data)
    }

    private var partnerImage: UIImage? {
        guard showAvatars, let data = partnerAvatarData else { return nil }
        return UIImage(data: data)
    }

    private var hasCachedCoupleDuo: Bool {
        showAvatars && (selfImage != nil || partnerImage != nil)
    }

    private var subtitleText: String {
        if isAuthCallback {
            return "Đang mở liên kết..."
        }
        if showAvatars, let name = coupleName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return "Không gian riêng của hai đứa"
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background
                .ignoresSafeArea()

            // Subtle warm radial glow behind the centerpiece
            RadialGradient(
                colors: [
                    UsTwoPaperPalette.wineSoft.opacity(0.68),
                    UsTwoPaperPalette.background.opacity(0.0)
                ],
                center: .center,
                startRadius: 12,
                endRadius: 210
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 22) {
                Spacer(minLength: 0)

                if hasCachedCoupleDuo {
                    coupleAvatarDuoCenterpiece
                } else {
                    editorialBrandCenterpiece
                }

                VStack(spacing: 6) {
                    Text("UsTwo")
                        .font(UsTwoTheme.editorialDisplay(36))
                        .tracking(0.5)
                        .foregroundStyle(UsTwoPaperPalette.ink)

                    Text(subtitleText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 36)
                }
                .opacity(wordmarkVisible ? 1 : 0)
                .offset(y: wordmarkVisible ? 0 : 8)

                // Hairline progress sweep revealed only when boot takes > 0.45s
                ZStack {
                    if showProgressTrack {
                        hairlineLoadingTrack
                            .transition(.opacity)
                    }
                }
                .frame(height: 22)
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(.bottom, 24)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isAuthCallback ? "UsTwo, đang mở liên kết" : "Đang mở UsTwo")
        .onAppear(perform: runEntranceAnimation)
        .task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? .none : .easeInOut(duration: 0.28)) {
                showProgressTrack = true
            }
            if !reduceMotion {
                progressSweep = -0.55
                withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                    progressSweep = 0.55
                }
            }
        }
    }

    private var coupleAvatarDuoCenterpiece: some View {
        ZStack {
            HStack(spacing: stageRevealed ? -18 : 26) {
                splashAvatarCircle(
                    image: selfImage,
                    initial: initialLetter(from: selfName, fallback: "B"),
                    rotation: stageRevealed ? -4 : -10
                )
                .opacity(stageRevealed ? 1 : 0)
                .scaleEffect(stageRevealed ? 1.0 : 0.84)

                splashAvatarCircle(
                    image: partnerImage,
                    initial: initialLetter(from: partnerName, fallback: "N"),
                    rotation: stageRevealed ? 4 : 10
                )
                .opacity(stageRevealed ? 1 : 0)
                .scaleEffect(stageRevealed ? 1.0 : 0.84)
            }

            // Wine heart medallion at the overlap center
            ZStack {
                Circle()
                    .fill(UsTwoPaperPalette.wine)
                    .frame(width: 28, height: 28)
                    .overlay(
                        Circle()
                            .stroke(UsTwoPaperPalette.background, lineWidth: 2.5)
                    )
                    .shadow(color: UsTwoPaperPalette.wine.opacity(0.24), radius: 6, y: 3)

                Image(systemName: "heart.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .offset(y: 26)
            .scaleEffect(heartPopped ? 1.0 : 0.3)
            .opacity(heartPopped ? 1 : 0)
        }
        .frame(height: 102)
    }

    private func splashAvatarCircle(image: UIImage?, initial: String, rotation: Double) -> some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    UsTwoPaperPalette.wineSoft
                    Text(initial)
                        .font(UsTwoTheme.editorialTitle(28))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
        }
        .frame(width: 78, height: 78)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(UsTwoPaperPalette.background, lineWidth: 3.5)
        )
        .overlay(
            Circle()
                .stroke(UsTwoPaperPalette.divider.opacity(0.9), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
        .rotationEffect(.degrees(rotation))
    }

    private var editorialBrandCenterpiece: some View {
        Group {
            if UIImage(named: "auth-swallows") != nil {
                Image("auth-swallows")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 224, height: 224)
                    .frame(height: 126)
                    .clipped()
            } else {
                ZStack {
                    Circle()
                        .fill(UsTwoPaperPalette.wineSoft)
                        .frame(width: 82, height: 82)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
        }
        .scaleEffect(stageRevealed ? 1.0 : 0.90)
        .opacity(stageRevealed ? 1 : 0)
        .offset(y: stageRevealed ? 0 : 8)
    }

    private var hairlineLoadingTrack: some View {
        Capsule(style: .continuous)
            .fill(UsTwoPaperPalette.divider)
            .frame(width: 96, height: 3)
            .overlay {
                Capsule(style: .continuous)
                    .fill(UsTwoPaperPalette.wine.opacity(0.82))
                    .frame(width: reduceMotion ? 44 : 34, height: 3)
                    .offset(x: reduceMotion ? 0 : progressSweep * 62)
            }
            .clipShape(Capsule(style: .continuous))
            .accessibilityHidden(true)
    }

    private func initialLetter(from raw: String?, fallback: String) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let first = trimmed.first {
            return String(first).uppercased()
        }
        return fallback
    }

    private func runEntranceAnimation() {
        if reduceMotion {
            stageRevealed = true
            heartPopped = true
            wordmarkVisible = true
            return
        }
        withAnimation(.spring(response: 0.56, dampingFraction: 0.78)) {
            stageRevealed = true
        }
        withAnimation(.spring(response: 0.44, dampingFraction: 0.68).delay(0.18)) {
            heartPopped = true
        }
        withAnimation(.easeOut(duration: 0.34).delay(0.14)) {
            wordmarkVisible = true
        }
    }
}

// MARK: - Home Dashboard Warm-Paper Skeleton

/// Full-screen layout-matched skeleton for `HomeTabView` so data enters in one cohesive fade
/// rather than popping in piece-by-piece on slow connections.
public struct HomeDashboardSkeletonView: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Today header + clock pill
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    UsTwoSkeletonBlock(cornerRadius: 6)
                        .frame(width: 144, height: 12)
                    UsTwoSkeletonBlock(cornerRadius: 8)
                        .frame(width: 116, height: 26)
                }
                Spacer(minLength: 4)
                UsTwoSkeletonBlock(cornerRadius: 19, tint: UsTwoPaperPalette.wineSoft.opacity(0.85))
                    .frame(width: 82, height: 38)
            }

            // 2. Hero Couple Card (295pt cover + portrait duo + counter silhouette + weather strip)
            VStack(spacing: 10) {
                ZStack {
                    UsTwoSkeletonBlock(cornerRadius: 24)
                        .frame(height: 295)

                    HStack(spacing: 14) {
                        Circle()
                            .fill(UsTwoPaperPalette.background.opacity(0.72))
                            .frame(width: 62, height: 62)
                            .usTwoShimmer()

                        VStack(spacing: 8) {
                            UsTwoSkeletonBlock(cornerRadius: 8, tint: UsTwoPaperPalette.background.opacity(0.75))
                                .frame(width: 86, height: 34)
                            UsTwoSkeletonBlock(cornerRadius: 6, tint: UsTwoPaperPalette.background.opacity(0.68))
                                .frame(width: 104, height: 12)
                        }

                        Circle()
                            .fill(UsTwoPaperPalette.background.opacity(0.72))
                            .frame(width: 62, height: 62)
                            .usTwoShimmer()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                HStack(spacing: 8) {
                    UsTwoSkeletonBlock(cornerRadius: 14)
                        .frame(height: 44)
                    UsTwoSkeletonBlock(cornerRadius: 14)
                        .frame(height: 44)
                }
            }

            // 3. Upcoming activity highlight card
            HStack(spacing: 12) {
                UsTwoSkeletonBlock(cornerRadius: 14, tint: UsTwoPaperPalette.wineSoft.opacity(0.72))
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 7) {
                    UsTwoSkeletonBlock(cornerRadius: 5)
                        .frame(width: 92, height: 10)
                    UsTwoSkeletonBlock(cornerRadius: 6)
                        .frame(width: 168, height: 14)
                    UsTwoSkeletonBlock(cornerRadius: 5)
                        .frame(width: 124, height: 10)
                }
                Spacer(minLength: 0)
            }
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .background(UsTwoPaperPalette.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
            )

            // 4. Calendar header + 7-day strip + selected day card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    UsTwoSkeletonBlock(cornerRadius: 7)
                        .frame(width: 132, height: 22)
                    Spacer()
                    UsTwoSkeletonBlock(cornerRadius: 14)
                        .frame(width: 84, height: 30)
                }

                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { _ in
                        UsTwoSkeletonBlock(cornerRadius: 13)
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                    }
                }

                UsTwoSkeletonBlock(cornerRadius: 16)
                    .frame(height: 84)
            }

            // 5. Latest moment shortcut card
            HStack(spacing: 12) {
                UsTwoSkeletonBlock(cornerRadius: 14)
                    .frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 7) {
                    UsTwoSkeletonBlock(cornerRadius: 5)
                        .frame(width: 112, height: 11)
                    UsTwoSkeletonBlock(cornerRadius: 6)
                        .frame(width: 160, height: 14)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UsTwoPaperPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Đang chuẩn bị trang Hôm nay")
    }
}

/// Compact shimmer card replacing the plain text "Đang tải lịch" state during later refreshes.
public struct HomeAgendaSkeletonCard: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 12) {
            UsTwoSkeletonBlock(cornerRadius: 14, tint: UsTwoPaperPalette.wineSoft.opacity(0.72))
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 7) {
                UsTwoSkeletonBlock(cornerRadius: 5)
                    .frame(width: 96, height: 11)
                UsTwoSkeletonBlock(cornerRadius: 6)
                    .frame(width: 170, height: 13)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(UsTwoPaperPalette.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Đang tải lịch hai đứa")
    }
}
