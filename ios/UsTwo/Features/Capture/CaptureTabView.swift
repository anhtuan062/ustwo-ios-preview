import AVFoundation
import AVKit
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct CaptureHeroFramePreferenceKey: PreferenceKey {
    static let defaultValue = CGRect.null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isNull { value = next }
    }
}

private struct PickedVideoTransferable: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let fileExtension = received.file.pathExtension.lowercased().isEmpty
                ? "mov"
                : received.file.pathExtension.lowercased()
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_pick_\(UUID().uuidString.lowercased()).\(fileExtension)")
            try FileManager.default.copyItem(at: received.file, to: copyURL)
            return Self(url: copyURL)
        }
    }
}

/// Looping inline AVPlayer preview for square-framed video review & playback (muted toggle, silent-switch playback, and lifecycle auto-pause).
public struct SquareVideoLoopView: View {
    @Environment(\.scenePhase) private var scenePhase
    let videoURL: URL
    let isMuted: Bool
    let isPlayingActive: Bool
    let onFirstFrameReady: (() -> Void)?
    @State private var player: AVPlayer?
    @State private var loopObserver: NSObjectProtocol?
    @State private var hasReportedFirstFrame = false

    public init(videoURL: URL, isMuted: Bool = false, isPlayingActive: Bool = true, onFirstFrameReady: (() -> Void)? = nil) {
        self.videoURL = videoURL
        self.isMuted = isMuted
        self.isPlayingActive = isPlayingActive
        self.onFirstFrameReady = onFirstFrameReady
    }

    public var body: some View {
        ZStack {
            Color.black
            if let player {
                SquareAVPlayerLayerView(player: player) {
                    guard !hasReportedFirstFrame else { return }
                    hasReportedFirstFrame = true
                    onFirstFrameReady?()
                }
            }
        }
        .onAppear {
            loadAndPlay(url: videoURL)
        }
        .onChange(of: videoURL) { _, newURL in
            loadAndPlay(url: newURL)
        }
        .onChange(of: isMuted) { _, muted in
            if !muted {
                configurePlaybackAudioSession()
            }
            player?.isMuted = muted
        }
        .onChange(of: isPlayingActive) { _, active in
            syncPlaybackState(active: active && scenePhase == .active)
        }
        .onChange(of: scenePhase) { _, phase in
            syncPlaybackState(active: isPlayingActive && phase == .active)
        }
        .onDisappear {
            teardownPlayer()
        }
    }

    private func configurePlaybackAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private func syncPlaybackState(active: Bool) {
        if active {
            if !isMuted { configurePlaybackAudioSession() }
            player?.play()
        } else {
            player?.pause()
        }
    }

    private func loadAndPlay(url: URL) {
        teardownPlayer()
        hasReportedFirstFrame = false
        if !isMuted {
            configurePlaybackAudioSession()
        }
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.isMuted = isMuted
        p.actionAtItemEnd = .none
        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            p.seek(to: .zero)
            p.play()
        }
        player = p
        if isPlayingActive && scenePhase == .active {
            p.play()
        }
    }

    private func teardownPlayer() {
        player?.pause()
        if let obs = loopObserver {
            NotificationCenter.default.removeObserver(obs)
            loopObserver = nil
        }
        player = nil
    }
}

private struct SquareAVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let onReadyForDisplay: () -> Void

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.onReadyForDisplay = onReadyForDisplay
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.contentsScale = UIScreen.main.scale
        view.observeReadyForDisplayIfNeeded()
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.onReadyForDisplay = onReadyForDisplay
        if uiView.playerLayer.player !== player {
            uiView.didSignalReady = false
            uiView.playerLayer.player = player
            uiView.observeReadyForDisplayIfNeeded(reset: true)
        }
    }

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var onReadyForDisplay: (() -> Void)?
        var didSignalReady = false
        private var readyObservation: NSKeyValueObservation?

        func observeReadyForDisplayIfNeeded(reset: Bool = false) {
            if reset {
                readyObservation?.invalidate()
                readyObservation = nil
            }
            guard readyObservation == nil else { return }
            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay, let self, !self.didSignalReady else { return }
                self.didSignalReady = true
                DispatchQueue.main.async { self.onReadyForDisplay?() }
            }
        }
    }
}

/// Tab 3: Khoảnh khắc — Locket-style Moments Feed + 1-Tap Full-Screen 1:1 Camera & Video (V10)
/// - Default opens directly into the Locket moments stream (1:1 rounded frame, filter All/Partner/Mine, 3-column history grid,
///   quick reply & emoji reactions, video autoplay with sound toggle, and a prominent Locket shutter button).
/// - Tapping the Locket shutter button (or opening Camera from Home or Chat) launches `LocketCameraModalView`
///   with exact 1:1 viewfinder framing, interactive library cropper, 0.5x–6x zoom, and 15s MP4 video capture.
private struct MomentHistorySection: Identifiable {
    let day: Date
    let title: String
    let moments: [MomentItem]
    var id: Date { day }
}

public struct CaptureTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase

    enum MomentFilter: String, CaseIterable, Identifiable {
        case all
        case partner
        case mine
        var id: String { rawValue }
        func label(partnerName: String) -> String {
            switch self {
            case .all: return "Tất cả"
            case .partner: return partnerName
            case .mine: return "Bạn"
            }
        }
    }

    @State private var filter: MomentFilter = .all
    @State private var isGridMode = false
    @State private var showCameraSheet = false
    @State private var fullScreenMoment: MomentItem?
    @StateObject private var momentVideoSession = MomentVideoPlaybackSession()
    @State private var pendingDeleteMoment: MomentItem?
    @State private var showPartnerDetailSheet = false
    @State private var showReactionPicker = false
    @State private var isSenderFilterMenuPresented = false
    @State private var isJumpingToUnseenMoment = false
    @State private var unseenJumpError: String?
    @State private var primaryVisibleFraction: CGFloat = 0
    @State private var expandedCaptionMomentId: UUID?
    @State private var feedInteractionRevision = 0
    @State private var isSendingReply = false
    @State private var inlineReplyError: String?
    @State private var replyToastText: String?
    @State private var replyToastClientId: String?
    @State private var burstEmoji: String?
    @State private var showBurstAnimation = false
    @State private var reactingMomentIds: Set<UUID> = []
    @State private var primaryImageLoadedMomentId: UUID?
    @State private var seenTickerTask: Task<Void, Never>?
    @State private var visibilityGate = MomentVisibilityGate(requiredSeconds: 1.0)
    @FocusState private var isReplyFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var feedTitleSize: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var captionTextSize: CGFloat = 16

    private let reactionChoices = ["❤️", "🥰", "😂", "😮", "🥺", "🔥"]

    private func moments(matching selection: MomentFilter) -> [MomentItem] {
        // Combine moments & partnerMoments deduplicated by id, newest first.
        // Preserve non-nil mediaKind / durationSeconds across sources so partner videos
        // are never downgraded when fetch_partner_moments_page omits media metadata.
        var byId: [UUID: MomentItem] = [:]
        for m in env.moments where m.recalledAt == nil { byId[m.id] = m }
        for m in env.partnerMoments where m.recalledAt == nil {
            byId[m.id] = m.mergingMediaMetadata(from: byId[m.id])
        }
        let all = byId.values.sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }

        switch selection {
        case .all:
            return all
        case .partner:
            return all.filter { $0.senderId != env.activeUserId }
        case .mine:
            return all.filter { $0.senderId == env.activeUserId }
        }
    }

    private func isVideoMoment(_ moment: MomentItem) -> Bool {
        if moment.isVideoMedia { return true }
        if let cached = env.mediaCache[moment.mediaId], CameraMediaProcessor.isMP4VideoData(cached) { return true }
        return false
    }

    private var filteredMoments: [MomentItem] { moments(matching: filter) }

    private var availableMomentIds: [UUID] {
        Array(Set((env.moments + env.partnerMoments).filter { $0.recalledAt == nil }.map(\.id)))
            .sorted { $0.uuidString < $1.uuidString }
    }

    private var oldestLoadedOwnMomentId: UUID? {
        guard let uid = env.activeUserId else { return nil }
        return env.moments
            .filter { $0.senderId == uid && $0.recalledAt == nil }
            .min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }?.id
    }

    private var historySections: [MomentHistorySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredMoments) { calendar.startOfDay(for: $0.createdAt) }
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMMM yyyy"

        return grouped.keys.sorted(by: >).map { day in
            let title: String
            if day == today {
                title = "Hôm nay"
            } else if day == yesterday {
                title = "Hôm qua"
            } else {
                title = formatter.string(from: day)
            }
            return MomentHistorySection(
                day: day,
                title: title,
                moments: (grouped[day] ?? []).sorted {
                    ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString)
                }
            )
        }
    }

    private var chronologicalMoments: [MomentItem] {
        filteredMoments.reversed()
    }

    private var selectedMoment: MomentItem? {
        if let id = env.selectedHomeMomentId,
           let match = filteredMoments.first(where: { $0.id == id }) {
            return match
        }
        return filteredMoments.first
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    locketTopBar
                        .padding(.horizontal, 16)
                        #if USTWO_PREVIEW
                        .padding(.top, env.hidePreviewChromeForCapture ? 8 : 42)
                        #else
                        .padding(.top, 8)
                        #endif
                        .padding(.bottom, 8)

                    if let unseenJumpError {
                        HStack(spacing: 8) {
                            Text(unseenJumpError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .lineLimit(2)
                            Spacer(minLength: 4)
                            Button("Thử lại") { jumpToOldestUnseenMoment() }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 6)
                    }

                    if isGridMode {
                        locketHistoryGrid
                    } else {
                        locketSingleCardFeed
                    }
                }
            }
            .overlay(alignment: .top) {
                if let replyToastText {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(UsTwoTheme.accent)
                        Text(replyToastText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if replyToastClientId != nil {
                            Button("Xem trong Chat") {
                                if let id = replyToastClientId,
                                   let message = env.messages.first(where: { $0.clientMessageId == id }) {
                                    env.focusedMessageId = message.id
                                }
                                env.selectedTab = .chat
                                self.replyToastText = nil
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                    .shadow(color: .black.opacity(0.08), radius: 12, y: 5)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .fullScreenCover(isPresented: $showCameraSheet) {
                LocketCameraModalView(onClose: {
                    showCameraSheet = false
                })
            }
            .fullScreenCover(item: $fullScreenMoment) { moment in
                MomentFullScreenView(
                    moment: moment,
                    navigationMoments: chronologicalMoments,
                    onMomentChange: { next in
                        env.selectedHomeMomentId = next.id
                        fullScreenMoment = next
                    },
                    videoSession: momentVideoSession
                )
            }
            .sheet(isPresented: $showPartnerDetailSheet) {
                PartnerProfileSheet(
                    onShowAll: {
                        showPartnerDetailSheet = false
                        filter = .partner
                        isGridMode = true
                    },
                    onSelectMoment: { moment in
                        env.selectedHomeMomentId = moment.id
                        showPartnerDetailSheet = false
                        filter = .partner
                        isGridMode = false
                    }
                )
            }
            .confirmationDialog(
                "Thu hồi khoảnh khắc?",
                isPresented: Binding(
                    get: { pendingDeleteMoment != nil },
                    set: { if !$0 { pendingDeleteMoment = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Thu hồi", role: .destructive) {
                    if let target = pendingDeleteMoment {
                        pendingDeleteMoment = nil
                        Task {
                            do {
                                try await env.deleteMoment(target)
                                UsTwoHaptics.success()
                            } catch {
                                inlineReplyError = "Chưa thu hồi được khoảnh khắc: \(error.localizedDescription)"
                            }
                        }
                    }
                }
                Button("Hủy", role: .cancel) { pendingDeleteMoment = nil }
            } message: {
                Text(pendingDeleteMoment.map(isVideoMoment) == true
                    ? "Video này sẽ không còn xuất hiện trong Khoảnh khắc và Album của hai bạn."
                    : "Ảnh này sẽ không còn xuất hiện trong Khoảnh khắc và Album của hai bạn.")
            }
            .onAppear {
                if env.selectedHomeMomentId == nil {
                    env.selectedHomeMomentId = filteredMoments.first?.id
                }
                consumePendingCameraLaunchIfNeeded()
                consumeLinkedMomentIfNeeded()
                restartSeenLoop()
            }
            .onDisappear {
                isReplyFocused = false
                UsTwoKeyboard.dismiss()
                stopSeenLoop()
            }
            .onChange(of: env.pendingOpenCameraSheet) { _, shouldOpen in
                if shouldOpen {
                    consumePendingCameraLaunchIfNeeded()
                }
            }
            .onChange(of: env.activeUserId) { _, _ in
                momentVideoSession.invalidate()
                fullScreenMoment = nil
            }
            .onChange(of: env.couple?.id) { _, _ in
                momentVideoSession.invalidate()
                fullScreenMoment = nil
            }
            .onChange(of: env.couple?.pairVersion) { _, _ in
                momentVideoSession.invalidate()
                fullScreenMoment = nil
                visibilityGate.reset()
                primaryImageLoadedMomentId = nil
            }
            .onChange(of: env.selectedTab) { _, tab in
                showReactionPicker = false
                if tab == .capture {
                    consumePendingCameraLaunchIfNeeded()
                    consumeLinkedMomentIfNeeded()
                    restartSeenLoop()
                } else {
                    feedInteractionRevision &+= 1
                    stopSeenLoop()
                }
            }
            .onChange(of: availableMomentIds) { _, ids in
                if let playingMomentId = momentVideoSession.momentId, !ids.contains(playingMomentId) {
                    if let mediaId = momentVideoSession.mediaId {
                        env.purgeMomentMediaCache(mediaId: mediaId)
                    }
                    momentVideoSession.invalidate(momentId: playingMomentId)
                }
                if let openMoment = fullScreenMoment, !ids.contains(openMoment.id) {
                    fullScreenMoment = nil
                }
            }
            .onChange(of: env.selectedHomeMomentId) { _, newId in
                feedInteractionRevision &+= 1
                primaryImageLoadedMomentId = nil
                unseenJumpError = nil
                visibilityGate.reset()
            }
            .onChange(of: env.focusedMomentId) { _, _ in consumeLinkedMomentIfNeeded() }
            .onChange(of: selectedMoment?.mediaId) { _, mediaId in
                if momentVideoSession.mediaId != mediaId {
                    momentVideoSession.invalidate()
                    primaryImageLoadedMomentId = nil
                }
            }
            .onChange(of: env.appLock.isUnlocked) { _, unlocked in
                guard !unlocked else { return }
                fullScreenMoment = nil
                let mediaId = momentVideoSession.mediaId
                momentVideoSession.invalidate()
                if let mediaId { env.purgeMomentMediaCache(mediaId: mediaId) }
                primaryImageLoadedMomentId = nil
            }
            .onChange(of: isReplyFocused) { _, focused in
                if focused {
                    feedInteractionRevision &+= 1
                    visibilityGate.reset()
                }
            }
        }
    }

    private func consumePendingCameraLaunchIfNeeded() {
        if env.pendingOpenCameraSheet {
            feedInteractionRevision &+= 1
            env.pendingOpenCameraSheet = false
            showCameraSheet = true
        }
    }

    // MARK: - C01/C02 feed header, sender filter and unseen navigation

    private func consumeLinkedMomentIfNeeded() {
        guard env.selectedTab == .capture, env.appLock.isUnlocked, let id = env.focusedMomentId,
              let moment = moments(matching: .all).first(where: { $0.id == id && $0.recalledAt == nil }) else { return }
        env.focusedMomentId = nil
        filter = .all
        isGridMode = false
        showCameraSheet = false
        showPartnerDetailSheet = false
        env.selectedHomeMomentId = id
        fullScreenMoment = moment
    }

    private var locketTopBar: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text("Khoảnh khắc")
                    .font(.system(size: feedTitleSize, weight: .bold, design: .serif))
                    .foregroundStyle(UsTwoTheme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 8)

                Button {
                    UsTwoHaptics.light()
                    isReplyFocused = false
                    UsTwoKeyboard.dismiss()
                    showReactionPicker = false
                    if !isGridMode {
                        visibilityGate.reset()
                        primaryVisibleFraction = 0
                    }
                    feedInteractionRevision &+= 1
                    withAnimation(.easeInOut(duration: 0.18)) { isGridMode.toggle() }
                } label: {
                    Image(systemName: isGridMode ? "rectangle.portrait" : "square.grid.2x2")
                        .font(.system(size: 23, weight: .regular))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isGridMode ? "Xem từng khoảnh khắc" : "Xem lưới khoảnh khắc")
            }

            HStack(spacing: 8) {
                Button {
                    UsTwoHaptics.light()
                    isReplyFocused = false
                    UsTwoKeyboard.dismiss()
                    isSenderFilterMenuPresented = true
                    feedInteractionRevision &+= 1
                } label: {
                    HStack(spacing: 6) {
                        Text(filter.label(partnerName: env.partnerDisplayLabel))
                            .font(.system(.headline, design: .serif).weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lọc khoảnh khắc: \(filter.label(partnerName: env.partnerDisplayLabel))")
                .accessibilityIdentifier("moment_sender_filter_button")
                .popover(isPresented: $isSenderFilterMenuPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                    senderFilterPopover
                        .presentationCompactAdaptation(.popover)
                }

                Spacer(minLength: 8)

                if env.unseenPartnerMomentCount > 0 {
                    Button { jumpToOldestUnseenMoment() } label: {
                        HStack(spacing: 6) {
                            if isJumpingToUnseenMoment || env.isLoadingPartnerMomentsPage {
                                ProgressView().controlSize(.mini).tint(UsTwoTheme.accent)
                            }
                            Text(env.unseenPartnerMomentCount > 99 ? "99+ chưa xem" : "\(env.unseenPartnerMomentCount) chưa xem")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isJumpingToUnseenMoment || env.isLoadingPartnerMomentsPage)
                    .accessibilityIdentifier("capture_unseen_button")
                    .accessibilityLabel("\(env.unseenPartnerMomentCount) khoảnh khắc chưa xem. Chạm để xem khoảnh khắc cũ nhất.")
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .animation(.easeInOut(duration: 0.18), value: env.unseenPartnerMomentCount)
                }
            }
        }
        .zIndex(5)
    }

    private var senderFilterPopover: some View {
        VStack(spacing: 0) {
            ForEach(MomentFilter.allCases) { option in
                Button {
                    UsTwoHaptics.light()
                    setMomentFilter(option)
                    isSenderFilterMenuPresented = false
                } label: {
                    HStack(spacing: 10) {
                        if option == .partner {
                            AvatarBadgeView(initials: String(env.partnerDisplayLabel.prefix(1)), imageData: env.resolvedPartnerAvatarData, size: 30, accent: UsTwoTheme.accent, borderColor: UsTwoTheme.divider, borderWidth: 1)
                        } else if option == .mine {
                            AvatarBadgeView(initials: String(env.selfDisplayLabel.prefix(1)), imageData: env.resolvedSelfAvatarData, size: 30, accent: UsTwoTheme.accent, borderColor: UsTwoTheme.divider, borderWidth: 1)
                        }
                        Text(option.label(partnerName: env.partnerDisplayLabel))
                            .font(.body.weight(filter == option ? .semibold : .regular))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 10)
                        if filter == option {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .accessibilityIdentifier("moment_filter_option_\(option.rawValue)")
                .accessibilityLabel(option.label(partnerName: env.partnerDisplayLabel))
                .accessibilityValue(filter == option ? "Đang chọn" : "")
                if option != .mine {
                    Rectangle().fill(UsTwoTheme.divider.opacity(0.6)).frame(height: 0.5)
                }
            }
        }
        .frame(width: 190)
        .background(UsTwoTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lọc khoảnh khắc theo người gửi")
    }

    private func setMomentFilter(_ selection: MomentFilter) {
        let matching = moments(matching: selection)
        let currentId = env.selectedHomeMomentId
        showReactionPicker = false
        feedInteractionRevision &+= 1
        withAnimation(.easeInOut(duration: 0.18)) { filter = selection }
        if let currentId, matching.contains(where: { $0.id == currentId }) { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            env.selectedHomeMomentId = matching.first?.id
        }
        primaryImageLoadedMomentId = nil
        visibilityGate.reset()
    }

    private func jumpToOldestUnseenMoment() {
        guard !isJumpingToUnseenMoment, !env.isLoadingPartnerMomentsPage else { return }
        UsTwoHaptics.light()
        isReplyFocused = false
        UsTwoKeyboard.dismiss()
        showReactionPicker = false
        isSenderFilterMenuPresented = false
        unseenJumpError = nil
        filter = .all
        isGridMode = false
        feedInteractionRevision &+= 1
        let selectionWhenStarted = env.selectedHomeMomentId
        let interactionRevisionWhenStarted = feedInteractionRevision
        isJumpingToUnseenMoment = true
        Task { @MainActor in
            let targetId = await env.jumpToOldestUnseenPartnerMoment()
            guard !Task.isCancelled else { isJumpingToUnseenMoment = false; return }
            if let targetId {
                if env.selectedHomeMomentId == selectionWhenStarted,
                   feedInteractionRevision == interactionRevisionWhenStarted {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        env.selectedHomeMomentId = targetId
                    }
                }
            } else {
                unseenJumpError = env.partnerMomentHistoryLoadError ?? "Chưa tìm thấy khoảnh khắc chưa xem. Hãy thử lại."
            }
            isJumpingToUnseenMoment = false
        }
    }

    // MARK: - Locket Single-Card Feed (1:1 Frame + Quick Reply + Floating Locket Shutter)

    @ViewBuilder
    private var locketSingleCardFeed: some View {
        if let moment = selectedMoment {
            GeometryReader { outerGeo in
                let availableW = max(260, outerGeo.size.width - 28)
                let heroSide = min(availableW, max(260, outerGeo.size.height * 0.56))

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        locketHeroCard(moment: moment, side: heroSide)
                        locketAuthorRow(for: moment)

                        locketCaption(for: moment)

                        if let inlineReplyError {
                            Text(inlineReplyError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        // 4. Chronological Film-Strip
                        locketFilmStrip(selectedId: moment.id)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
                .coordinateSpace(name: "captureMomentFeed")
                .onPreferenceChange(CaptureHeroFramePreferenceKey.self) { frame in
                    guard !frame.isNull else {
                        primaryVisibleFraction = 0
                        return
                    }
                    let viewport = CGRect(origin: .zero, size: outerGeo.size)
                    let visibleArea = frame.intersection(viewport)
                    let totalArea = max(frame.width * frame.height, 1)
                    primaryVisibleFraction = visibleArea.isNull ? 0 : min(1, (visibleArea.width * visibleArea.height) / totalArea)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await env.refreshDelta()
                }
                .overlay {
                    if showReactionPicker {
                        GeometryReader { pickerGeometry in
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation(.easeOut(duration: 0.14)) { showReactionPicker = false }
                                }
                                .accessibilityHidden(true)
                            reactionPicker(for: moment)
                                .position(
                                    x: pickerGeometry.size.width / 2,
                                    y: max(34, pickerGeometry.size.height - 34)
                                )
                        }
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    locketBottomDock(for: moment)
                }
            }
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    UsTwoEmptyStateView(
                        icon: "camera.aperture",
                        artworkKind: .album,
                        title: "Khoảnh khắc đầu tiên",
                        subtitle: "Chụp một tấm ảnh để bắt đầu album của hai đứa.",
                        actionTitle: "Chụp ảnh"
                    ) {
                        showCameraSheet = true
                    }
                    .padding(.top, 56)
                }
                .padding(.horizontal, 20)
            }
            .refreshable {
                await env.refreshDelta()
            }
        }
    }

    @ViewBuilder
    private func locketHeroCard(moment: MomentItem, side: CGFloat) -> some View {
        let reactions = (env.momentReactions[moment.id] ?? [:])
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map(\.value)

        let isVideo = isVideoMoment(moment)
        let media = Group {
            if isVideo {
                MomentInlineVideoView(
                    moment: moment,
                    session: momentVideoSession,
                    isActive: env.selectedTab == .capture && !isGridMode && fullScreenMoment == nil && !showCameraSheet
                        && primaryVisibleFraction >= 0.60 && scenePhase == .active && env.appLock.isUnlocked,
                    onFirstFrameReady: { primaryImageLoadedMomentId = moment.id },
                    onOpenFullScreen: {
                        feedInteractionRevision &+= 1
                        fullScreenMoment = moment
                    },
                    onDoubleTap: { Task { await sendMomentReaction("❤️", for: moment) } },
                    onSwipe: { stepMoment(delta: $0) }
                )
                .frame(width: side, height: side)
            } else {
                MomentImageView(
                    moment: moment,
                    contentMode: .fill,
                    autoplayVideo: false,
                    isVideoActive: false,
                    requiresFullResolutionForLoad: true
                ) { loaded in
                    if loaded {
                        primaryImageLoadedMomentId = moment.id
                    } else if primaryImageLoadedMomentId == moment.id {
                        primaryImageLoadedMomentId = nil
                    }
                }
                .frame(width: side, height: side)
                .contentShape(Rectangle())
                .gesture(
                    TapGesture(count: 2)
                        .exclusively(before: TapGesture(count: 1))
                        .onEnded { result in
                            switch result {
                            case .first: Task { await sendMomentReaction("❤️", for: moment) }
                            case .second:
                                feedInteractionRevision &+= 1
                                fullScreenMoment = moment
                            @unknown default: break
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 36, coordinateSpace: .local)
                        .onEnded { val in
                            guard abs(val.translation.width) > abs(val.translation.height) * 1.2 else { return }
                            stepMoment(delta: val.translation.width < 0 ? 1 : -1)
                        }
                )
            }
        }

        ZStack {
            media

            if !reactions.isEmpty {
                VStack {
                    HStack {
                        Spacer()
                        Text(reactions.joined(separator: " "))
                            .font(.system(size: 16))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    }
                    .padding(12)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if showBurstAnimation, let emoji = burstEmoji {
                Text(emoji)
                    .font(.system(size: 74))
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Khoảnh khắc của \(moment.senderId == env.activeUserId ? "Bạn" : env.partnerDisplayLabel), \(momentTimestamp(moment.createdAt))")
        .accessibilityHint(isVideo
            ? "Nút phát, tua và âm thanh nằm trong video. Chạm ngoài điều khiển để xem toàn màn hình."
            : "Chạm để xem toàn màn hình, chạm hai lần để thả tim, vuốt ngang để chuyển khoảnh khắc")
        .accessibilityAddTraits(.isButton)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: CaptureHeroFramePreferenceKey.self, value: geometry.frame(in: .named("captureMomentFeed")))
            }
        }
    }

    private func locketAuthorRow(for moment: MomentItem) -> some View {
        let isMine = moment.senderId == env.activeUserId
        let senderName = isMine ? "Bạn" : env.partnerDisplayLabel
        let avatarData = isMine ? env.resolvedSelfAvatarData : env.resolvedPartnerAvatarData

        return HStack(spacing: 10) {
            Button {
                if !isMine {
                    feedInteractionRevision &+= 1
                    showReactionPicker = false
                    showPartnerDetailSheet = true
                }
            } label: {
                HStack(spacing: 10) {
                    AvatarBadgeView(
                        initials: String(senderName.prefix(1)),
                        imageData: avatarData,
                        size: 40,
                        accent: UsTwoTheme.accent,
                        borderColor: UsTwoTheme.divider,
                        borderWidth: 1
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(senderName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                        Text(momentTimestamp(moment.createdAt))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(senderName), \(momentTimestamp(moment.createdAt))\(isMine ? "" : ". Xem hồ sơ")")

            Spacer()

            Menu {
                if isMine {
                    Button(role: .destructive) {
                        UsTwoHaptics.light()
                        pendingDeleteMoment = moment
                    } label: {
                        Label("Thu hồi khoảnh khắc", systemImage: "arrow.uturn.backward")
                    }
                } else {
                    Button {
                        UsTwoHaptics.light()
                        env.navigateToUs(.albumAndMemoryMap)
                    } label: {
                        Label("Xem trong Album", systemImage: "photo.on.rectangle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Tùy chọn khoảnh khắc")
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func locketCaption(for moment: MomentItem) -> some View {
        if let styled = StyledCaption.parse(moment.caption) {
            let hasExplicitStyle = moment.caption?.hasPrefix("[style:") == true
            let hexUpper = styled.colorHex.uppercased()
            let isLowContrastOnLight = hexUpper == "#FFFFFF" || hexUpper == "#FCEBD5" || hexUpper == "#FFE066" || hexUpper == "#B8F2E6" || hexUpper == "#FFFDF9"
            let isExpanded = expandedCaptionMomentId == moment.id
            VStack(alignment: .leading, spacing: 3) {
                Text(styled.text)
                    .font(hasExplicitStyle ? styled.fontStyle.swiftUIFont(size: captionTextSize) : .system(size: captionTextSize))
                    .foregroundStyle((hasExplicitStyle && !isLowContrastOnLight) ? styled.color : UsTwoTheme.textPrimary)
                    .lineLimit(isExpanded ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Chú thích: \(styled.text)")
                if styled.text.count > 110 || styled.text.contains("\n") {
                    Button(isExpanded ? "Thu gọn" : "Xem thêm") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            expandedCaptionMomentId = isExpanded ? nil : moment.id
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(.horizontal, 3)
        }
    }

    private func locketFilmStrip(selectedId: UUID) -> some View {
        let items = chronologicalMoments
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(items) { item in
                        let isSelected = item.id == selectedId
                        let isUnseen = item.senderId != env.activeUserId && !env.seenMomentIds.contains(item.id)
                        Button {
                            UsTwoHaptics.light()
                            feedInteractionRevision &+= 1
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                env.selectedHomeMomentId = item.id
                            }
                            inlineReplyError = nil
                            showReactionPicker = false
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                MomentImageView(moment: item, contentMode: .fill, autoplayVideo: false, allowsRemoteLoad: true)
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(alignment: .bottomLeading) {
                                        if isVideoMoment(item) {
                                            Image(systemName: "video.fill")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 3)
                                                .background(.black.opacity(0.6), in: Capsule())
                                                .padding(3)
                                        }
                                    }
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .stroke(isSelected ? UsTwoTheme.accent : Color.clear, lineWidth: 2.5)
                                    )

                                if isUnseen {
                                    Circle()
                                        .fill(UsTwoTheme.accentSoft)
                                        .frame(width: 12, height: 12)
                                        .overlay(Circle().fill(UsTwoTheme.accent).frame(width: 5, height: 5))
                                        .overlay(Circle().stroke(UsTwoTheme.background, lineWidth: 1))
                                        .offset(x: 1, y: -1)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Khoảnh khắc, \(momentTimestamp(item.createdAt))")
                        .accessibilityValue(isUnseen ? "Chưa xem" : (isSelected ? "Đang chọn" : "Đã xem"))
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 2)
            }
            .onAppear { proxy.scrollTo(selectedId, anchor: .center) }
            .onChange(of: selectedId) { _, newId in
                withAnimation(UsTwoTheme.quickAnimation) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private func locketBottomDock(for moment: MomentItem) -> some View {
        let isPartnerMoment = moment.senderId != env.activeUserId
        let draftBinding = Binding<String>(
            get: { env.draftRepliesByMomentId[moment.id] ?? "" },
            set: { env.draftRepliesByMomentId[moment.id] = $0 }
        )
        let canSend = !draftBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSendingReply

        return VStack(spacing: 10) {
            if isPartnerMoment {
                HStack(spacing: 8) {
                    let myReaction = env.activeUserId.flatMap { env.momentReactions[moment.id]?[$0] }
                    Group {
                        if let myReaction, myReaction != "❤️" {
                            Text(myReaction).font(.system(size: 24))
                        } else {
                            Image(systemName: myReaction == "❤️" ? "heart.fill" : "heart")
                                .font(.system(size: 24, weight: .regular))
                                .foregroundStyle(myReaction == "❤️" ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                        }
                    }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.4)
                                .exclusively(before: TapGesture())
                                .onEnded { result in
                                    switch result {
                                    case .first(_):
                                        feedInteractionRevision &+= 1
                                        UsTwoHaptics.light()
                                        isReplyFocused = false
                                        UsTwoKeyboard.dismiss()
                                        withAnimation(.spring(response: 0.2, dampingFraction: 0.82)) {
                                            showReactionPicker = true
                                        }
                                    case .second(_):
                                        UsTwoHaptics.light()
                                        Task { await sendMomentReaction("❤️", for: moment) }
                                    }
                                }
                        )
                        .accessibilityElement()
                        .accessibilityLabel("Thả tim")
                        .accessibilityHint("Chạm để thả tim, nhấn giữ để chọn cảm xúc khác")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { Task { await sendMomentReaction("❤️", for: moment) } }
                        .accessibilityAction(named: Text("Chọn cảm xúc")) {
                            withAnimation(.spring(response: 0.2, dampingFraction: 0.82)) {
                                showReactionPicker = true
                            }
                        }

                    HStack(spacing: 4) {
                        TextField("Trả lời \(env.partnerDisplayLabel)…", text: draftBinding, axis: .vertical)
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1...3)
                            .focused($isReplyFocused)
                            .submitLabel(.send)
                            .onSubmit {
                                if canSend { Task { await sendInlineReply(for: moment) } }
                            }

                        if isSendingReply {
                            ProgressView()
                                .controlSize(.small)
                                .tint(UsTwoTheme.accent)
                                .frame(width: 26, height: 26)
                        } else if canSend {
                            Button {
                                Task { await sendInlineReply(for: moment) }
                            } label: {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .frame(minHeight: 44)
                    .background(UsTwoTheme.surface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))

                    // Locket Circular Shutter Button right beside reply pill
                    locketCaptureButton(size: 48)
                }
            } else {
                // Viewing own moment -> centered prominent Locket Shutter Button
                HStack {
                    Spacer()
                    locketCaptureButton(size: 62)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(UsTwoTheme.background)
    }

    private func reactionPicker(for moment: MomentItem) -> some View {
        HStack(spacing: 0) {
            ForEach(reactionChoices, id: \.self) { emoji in
                Button {
                    withAnimation(.easeOut(duration: 0.14)) { showReactionPicker = false }
                    UsTwoHaptics.light()
                    Task { await sendMomentReaction(emoji, for: moment) }
                } label: {
                    Text(emoji)
                        .font(.system(size: 29))
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gửi cảm xúc \(emoji)")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(UsTwoTheme.surfaceElevated, in: Capsule())
        .overlay(Capsule().stroke(UsTwoTheme.divider.opacity(0.7), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chọn cảm xúc")
    }

    // MARK: - Locket 3-Column History Grid

    private var locketHistoryGrid: some View {
        let items = filteredMoments
        let cols = [
            GridItem(.flexible(), spacing: 6),
            GridItem(.flexible(), spacing: 6),
            GridItem(.flexible(), spacing: 6)
        ]

        return ZStack(alignment: .bottom) {
            if items.isEmpty {
                ScrollView {
                    UsTwoEmptyStateView(
                        icon: "photo.on.rectangle",
                        title: filter == .all ? "Chưa có khoảnh khắc nào" : (filter == .mine ? "Bạn chưa đăng khoảnh khắc" : "Người ấy chưa đăng khoảnh khắc"),
                        subtitle: filter == .all
                            ? "Chụp một tấm ảnh để lưu lại kỷ niệm của hai đứa."
                            : (filter == .mine ? "Chụp ảnh đầu tiên để lưu lại khoảnh khắc của bạn." : "Chọn Tất cả để xem những khoảnh khắc của hai bạn.")
                    )
                    .padding(.top, 60)
                    if filter == .partner {
                        Button("Xem tất cả") { filter = .all }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity)
                    } else if filter == .mine {
                        Button("Chụp ảnh đầu tiên") {
                            UsTwoHaptics.medium()
                            feedInteractionRevision &+= 1
                            showCameraSheet = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(maxWidth: .infinity)
                    }
                    if filter != .partner && env.ownMomentHistoryLoadError != nil {
                        Button("Thử tải lại") { Task { await env.loadMoreOwnMoments() } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity)
                    } else if filter != .mine && env.partnerMomentHistoryLoadError != nil {
                        Button("Thử tải lại") { Task { await env.loadMorePartnerMoments() } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(historySections) { section in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(section.title)
                                        .font(.headline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .padding(.horizontal, 1)

                                    LazyVGrid(columns: cols, spacing: 6) {
                                        ForEach(section.moments) { item in
                                            locketHistoryMomentTile(item)
                                        }
                                    }
                                }
                            }
                            if filter != .mine && env.hasMorePartnerMoments {
                                if env.isLoadingPartnerMomentsPage {
                                    ProgressView()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                } else if env.partnerMomentHistoryLoadError != nil {
                                    Button("Tải thêm khoảnh khắc") {
                                        Task { await env.loadMorePartnerMoments() }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                }
                            }
                            if filter != .partner && env.hasMoreOwnMoments {
                                if env.isLoadingOwnMomentsPage {
                                    ProgressView()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                } else if env.ownMomentHistoryLoadError != nil {
                                    Button("Tải thêm khoảnh khắc của bạn") {
                                        Task { await env.loadMoreOwnMoments() }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                        .padding(.bottom, 96)
                    }
                    .onAppear {
                        if let selected = env.selectedHomeMomentId, items.contains(where: { $0.id == selected }) {
                            proxy.scrollTo(selected, anchor: .center)
                        }
                    }
                    .onChange(of: filter) { _, _ in
                        guard let firstId = historySections.first?.moments.first?.id else { return }
                        withAnimation(UsTwoTheme.quickAnimation) { proxy.scrollTo(firstId, anchor: .top) }
                    }
                    .refreshable { await env.refreshDelta() }
                }
            }
            // Floating Locket Capture Button over History Grid
            locketCaptureButton(size: 64)
                .padding(.bottom, 16)
        }
        .task(id: filter) {
            guard filter != .partner,
                  !filteredMoments.contains(where: { $0.senderId == env.activeUserId }),
                  env.hasMoreOwnMoments else { return }
            await env.loadMoreOwnMoments()
        }
    }

    private func locketHistoryMomentTile(_ item: MomentItem) -> some View {
        let isUnseen = item.senderId != env.activeUserId && !env.seenMomentIds.contains(item.id)
        return Button {
            UsTwoHaptics.light()
            env.selectedHomeMomentId = item.id
            withAnimation(UsTwoTheme.quickAnimation) { isGridMode = false }
        } label: {
            ZStack(alignment: .topTrailing) {
                MomentImageView(moment: item, contentMode: .fill, autoplayVideo: false)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if isVideoMoment(item) {
                    HStack(spacing: 4) {
                        Image(systemName: "video.fill")
                            .font(.system(size: 9, weight: .bold))
                        if let duration = item.durationSeconds {
                            Text(videoDurationLabel(duration))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.55), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(6)
                }
                if isUnseen {
                    Circle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .padding(6)
                }
                if item.id == env.selectedHomeMomentId {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(UsTwoTheme.accent, lineWidth: 2)
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .id(item.id)
        .accessibilityLabel("Khoảnh khắc, \(momentTimestamp(item.createdAt))\(isUnseen ? ", chưa xem" : "")")
        .onAppear {
            if filter != .mine,
               item.id == env.partnerMoments.last?.id,
               env.hasMorePartnerMoments,
               !env.isLoadingPartnerMomentsPage,
               env.partnerMomentHistoryLoadError == nil {
                Task { await env.loadMorePartnerMoments() }
            }
            if item.id == oldestLoadedOwnMomentId,
               env.hasMoreOwnMoments,
               !env.isLoadingOwnMomentsPage,
               env.ownMomentHistoryLoadError == nil {
                Task { await env.loadMoreOwnMoments() }
            }
        }
    }

    private func locketCaptureButton(size: CGFloat) -> some View {
        Button {
            UsTwoHaptics.medium()
            feedInteractionRevision &+= 1
            showReactionPicker = false
            isReplyFocused = false
            UsTwoKeyboard.dismiss()
            showCameraSheet = true
        } label: {
            ZStack {
                Circle()
                    .fill(UsTwoTheme.accent)
                    .frame(width: size, height: size)
                Image(systemName: "camera.fill")
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.onAccent)
            }
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .accessibilityLabel("Chụp ảnh hoặc quay video mới")
    }

    // MARK: - Feed Helpers & Seen Tracking

    private func stepMoment(delta: Int) {
        let items = chronologicalMoments
        guard let current = selectedMoment,
              let idx = items.firstIndex(where: { $0.id == current.id }) else { return }
        let nextIdx = idx + delta
        guard items.indices.contains(nextIdx) else { return }
        UsTwoHaptics.light()
        feedInteractionRevision &+= 1
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            env.selectedHomeMomentId = items[nextIdx].id
        }
        inlineReplyError = nil
        showReactionPicker = false
        showBurstAnimation = false
        burstEmoji = nil
    }

    private func restartSeenLoop() {
        seenTickerTask?.cancel()
        seenTickerTask = Task { @MainActor in
            while !Task.isCancelled {
                if let target = selectedMoment, target.senderId != env.activeUserId {
                    let isLoaded = primaryImageLoadedMomentId == target.id
                    if let qualifiedId = visibilityGate.evaluate(
                        momentId: target.id,
                        imageLoaded: isLoaded,
                        isPrimaryOrFullScreen: env.selectedTab == .capture && !isGridMode && !showCameraSheet && fullScreenMoment == nil,
                        appActive: scenePhase == .active,
                        isUnlocked: env.appLock.isUnlocked,
                        isObscuredBySheet: showPartnerDetailSheet || showReactionPicker || isSenderFilterMenuPresented || isReplyFocused,
                        visibleFraction: primaryVisibleFraction,
                        now: Date()
                    ), !env.seenMomentIds.contains(qualifiedId) {
                        await env.commitMomentSeen(qualifiedId)
                    }
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    private func stopSeenLoop() {
        seenTickerTask?.cancel()
        seenTickerTask = nil
        visibilityGate.reset()
    }

    private func momentTimestamp(_ date: Date) -> String {
        let calendar = Calendar.current
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "vi_VN")
        timeFormatter.timeZone = .current
        timeFormatter.dateFormat = "HH:mm"
        let time = timeFormatter.string(from: date)
        if calendar.isDateInToday(date) { return time }
        if calendar.isDateInYesterday(date) { return "Hôm qua · \(time)" }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "vi_VN")
        dateFormatter.timeZone = .current
        let currentYear = calendar.component(.year, from: Date())
        let momentYear = calendar.component(.year, from: date)
        dateFormatter.dateFormat = momentYear == currentYear ? "d 'thg' M" : "d 'thg' M, yyyy"
        return "\(dateFormatter.string(from: date)) · \(time)"
    }

    private func videoDurationLabel(_ duration: Double) -> String {
        let seconds = max(0, Int(duration.rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func sendMomentReaction(_ emoji: String, for moment: MomentItem) async {
        guard !reactingMomentIds.contains(moment.id) else { return }
        reactingMomentIds.insert(moment.id)
        defer { reactingMomentIds.remove(moment.id) }
        burstEmoji = emoji
        withAnimation(.spring(response: 0.32, dampingFraction: 0.58)) {
            showBurstAnimation = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.25)) {
                showBurstAnimation = false
            }
        }

        do {
            try await env.reactToMoment(moment, emoji: emoji)
            if let couple = env.couple, let linkedMsgId = await env.resolveLinkedMessageId(for: moment) {
                try? await env.gateway.reactToMessage(coupleId: couple.id, messageId: linkedMsgId, emoji: emoji)
            }
            UsTwoHaptics.success()
        } catch {
            inlineReplyError = "Chưa gửi được cảm xúc: \(error.localizedDescription)"
        }
    }

    private func sendInlineReply(for moment: MomentItem) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let rawDraft = env.draftRepliesByMomentId[moment.id] ?? ""
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSendingReply = true
        inlineReplyError = nil
        isReplyFocused = false
        UsTwoKeyboard.dismiss()
        defer { isSendingReply = false }

        let replyTargetMsgId = await env.resolveLinkedMessageId(for: moment)
        if let thumb = moment.localThumbnailData, env.mediaThumbnailCache[moment.mediaId] == nil {
            env.mediaThumbnailCache[moment.mediaId] = thumb
        }
        let messageBody = MomentReplyPayload.encode(
            momentId: moment.id,
            mediaId: moment.mediaId,
            isVideo: isVideoMoment(moment),
            momentSenderId: moment.senderId,
            replyText: trimmed
        )

        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "text",
            body: messageBody,
            replyTo: replyTargetMsgId
        )
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        switch outcome {
        case .confirmed:
            UsTwoHaptics.success()
            if env.draftRepliesByMomentId[moment.id] == rawDraft {
                env.draftRepliesByMomentId.removeValue(forKey: moment.id)
            }
            await env.refreshDelta()
            showReplyToast("Đã gửi trả lời khoảnh khắc.", clientId: outbox.clientId)
        case .queuedOffline:
            if env.draftRepliesByMomentId[moment.id] == rawDraft {
                env.draftRepliesByMomentId.removeValue(forKey: moment.id)
            }
            showReplyToast("Đã lưu trả lời — sẽ gửi khi có mạng.", clientId: outbox.clientId)
        case .failed(let msg):
            inlineReplyError = "Chưa gửi được: \(msg)"
        }
    }

    private func showReplyToast(_ text: String, clientId: String) {
        replyToastText = text
        replyToastClientId = clientId
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard replyToastClientId == clientId else { return }
            withAnimation(UsTwoTheme.quickAnimation) {
                replyToastText = nil
                replyToastClientId = nil
            }
        }
    }
}

/// Full-Screen Locket 1:1 Camera & Video Capture Modal (opened from Locket Shutter button or Chat/Home quick camera).
private struct LocketCameraModalView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveCameraController()
    let onClose: () -> Void

    @State private var capturedData: Data?
    @State private var capturedVideoURL: URL?
    @State private var capturedVideoData: Data?
    @State private var capturedVideoDuration: Double = 0
    @State private var importedVideoSourceURL: URL?
    @State private var importedTrimStart = 0.0
    @State private var importedTrimEnd = 0.0
    @State private var showVideoTrimEditor = false
    @State private var isProcessingVideo = false
    @State private var captureMode: CaptureMediaMode = .photo
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var caption = ""
    @State private var captionFontStyle: CaptionFontStyle = .sans
    @State private var captionColorHex: String = "#FFFFFF"
    @State private var selectedFilter: PhotoFilterPreset = .original
    @State private var filteredPreviewImage: UIImage?
    @State private var latestLibraryThumbnail: UIImage?
    @State private var screenFlashActive = false
    @State private var cropScale: CGFloat = 1.0
    @State private var cropBaseScale: CGFloat = 1.0
    @State private var cropOffset: CGSize = .zero
    @State private var cropBaseOffset: CGSize = .zero
    @State private var cropViewportSide: CGFloat = 340
    @State private var isAdjustingCrop = false
    @State private var isPreviewVideoMuted = false
    @State private var allowWidget = true // Default ON for moments (user preference: always show on widget, no toggle clutter)
    @State private var timerSeconds = 0
    @State private var countdownRemaining = 0
    @State private var countdownTask: Task<Void, Never>?
    @AppStorage("ustwo.capture.showThirdsGrid") private var showGridLines = false
    @State private var quickVideoWasStarted = false
    @State private var isQuickVideoCapture = false
    @State private var didRecognizeLongPress = false
    @State private var pinchStartZoom: CGFloat? = nil
    @State private var focusIndicatorPoint: CGPoint? = nil
    @State private var showExposureSlider = false
    @State private var focusHideTask: Task<Void, Never>?

    @State private var isSending = false
    @State private var pendingClientId: String?
    @State private var deliveryStatusText: String?
    @State private var sendError: String?
    @State private var isQueuedOfflineNotice = false
    @FocusState private var isCaptionFocused: Bool

    enum CaptureMediaMode: String, CaseIterable, Identifiable {
        case photo
        case video
        var id: String { rawValue }
        var labelVi: String { self == .photo ? "Ảnh" : "Video" }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let vidURL = capturedVideoURL, let vidData = capturedVideoData {
                    reviewAndSendVideoView(videoURL: vidURL, mp4Data: vidData)
                } else if let rawData = capturedData, let uiImage = UIImage(data: rawData) {
                    reviewAndSendView(image: uiImage, rawData: rawData)
                } else {
                    cameraViewfinderView
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .navigationDestination(isPresented: $showVideoTrimEditor) {
                if let sourceURL = importedVideoSourceURL {
                    VideoTrimEditorView(
                        sourceURL: sourceURL,
                        initialStartTime: importedTrimEnd > importedTrimStart ? importedTrimStart : nil,
                        initialEndTime: importedTrimEnd > importedTrimStart ? importedTrimEnd : nil,
                        onComplete: { processed, selection in
                            installTrimmedVideo(processed, selection: selection)
                        }
                    )
                } else {
                    EmptyView()
                }
            }
            .onAppear {
                allowWidget = true
                loadLatestLibraryThumbnail()
                if capturedData == nil && capturedVideoURL == nil {
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: showVideoTrimEditor) { _, isShowing in
                if !isShowing && capturedVideoURL == nil && capturedData == nil {
                    releaseImportedVideoSource()
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    cancelCountdown()
                    camera.stop()
                } else if env.selectedTab == .capture && capturedData == nil && capturedVideoURL == nil && !showVideoTrimEditor && env.appLock.isUnlocked {
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: env.appLock.isUnlocked) { _, unlocked in
                if !unlocked {
                    cancelCountdown()
                    camera.stop()
                } else if env.selectedTab == .capture && scenePhase == .active && capturedData == nil && capturedVideoURL == nil && !showVideoTrimEditor {
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                cancelCountdown()
                Task {
                    let isVideoItem = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
                    if isVideoItem {
                        await importLibraryVideo(item)
                    } else {
                        await importLibraryPhoto(item)
                    }
                    selectedPhotoItem = nil
                }
            }
        }
        .onDisappear {
            cancelCountdown()
            screenFlashActive = false
            camera.stop()
            if let capturedVideoURL { try? FileManager.default.removeItem(at: capturedVideoURL) }
            releaseImportedVideoSource()
        }
    }

    // MARK: - C10–C12 Light Camera

    private var cameraViewfinderView: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top camera bar: Close · Flash · Ảnh/Video Menu · Timer
                HStack(spacing: 6) {
                    Button {
                        UsTwoHaptics.light()
                        cancelCountdown()
                        camera.stop()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                    .disabled(camera.isRecordingVideo || isProcessingVideo)
                    .accessibilityLabel("Đóng máy ảnh")

                    Button {
                        UsTwoHaptics.light()
                        camera.cycleFlashMode()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: flashIconName)
                                .font(.system(size: 18, weight: .regular))
                            if camera.flashMode == .auto {
                                Text("Auto")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                        .foregroundStyle(camera.flashMode == .on ? UsTwoTheme.accent : (camera.flashMode == .auto ? UsTwoTheme.accent : UsTwoTheme.textPrimary))
                        .frame(minWidth: 40, minHeight: UsTwoTheme.minTouchSize)
                    }
                    .disabled(captureMode == .video || camera.isStartingVideo || camera.isRecordingVideo || camera.isCapturingPhoto || countdownRemaining > 0 || isProcessingVideo)
                    .accessibilityLabel(flashAccessibilityLabel)

                    Spacer()

                    Menu {
                        Button {
                            showGridLines.toggle()
                        } label: {
                            Label(showGridLines ? "Ẩn lưới 1/3" : "Hiện lưới 1/3", systemImage: "grid")
                        }
                        Button {
                            onClose()
                            env.navigateToUs(.duoPhoto)
                        } label: {
                            Label("Ảnh đôi mỗi ngày", systemImage: "rectangle.split.2x1")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Khoảnh khắc · \(captureMode == .photo ? "Ảnh 1:1" : "Video 15s")")
                                .font(.system(size: 14.5, weight: .semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Máy ảnh Khoảnh khắc và lối tắt Ảnh đôi")

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        if timerSeconds == 0 {
                            timerSeconds = 3
                        } else if timerSeconds == 3 {
                            timerSeconds = 10
                        } else {
                            timerSeconds = 0
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "timer")
                                .font(.system(size: 19, weight: .regular))
                            if timerSeconds > 0 {
                                Text("\(timerSeconds)s")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                        .foregroundStyle(timerSeconds > 0 ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                        .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(timerSeconds == 0 ? "Bật hẹn giờ chụp" : "Hẹn giờ \(timerSeconds) giây")
                    .disabled(captureMode == .video || camera.isStartingVideo || camera.isRecordingVideo || camera.isCapturingPhoto)
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 6 : 40)
                #else
                .padding(.top, 6)
                #endif

                Spacer(minLength: 8)

                // Exact 1:1 square Locket-style viewfinder — what you frame inside this box is 100% what gets uploaded!
                ZStack(alignment: .bottom) {
                    if camera.isCameraReady || camera.isSwitchingCamera {
                        CameraPreviewRepresentable(
                            session: camera.session,
                            onTapFocus: { devicePoint, viewPoint in
                                UsTwoHaptics.light()
                                camera.focusAndExpose(at: devicePoint)
                                showFocusReticle(at: viewPoint)
                            },
                            onDoubleTapFlip: {
                                guard countdownRemaining == 0,
                                      !camera.isSwitchingCamera,
                                      !camera.isStartingVideo,
                                      !camera.isRecordingVideo,
                                      !camera.isCapturingPhoto,
                                      !isProcessingVideo else { return }
                                UsTwoHaptics.light()
                                camera.flipCamera()
                            }
                        )
                    } else if isPreviewSimulatorFallbackAllowed {
                        previewSimulatedViewfinder
                    } else {
                        cameraFallbackSurface
                    }

                    if showGridLines {
                        RuleOfThirdsGridOverlay()
                            .allowsHitTesting(false)
                    }

                    // Live recording timer badge at top-center of square viewfinder
                    if camera.isRecordingVideo {
                        VStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 8, height: 8)
                                Text(String(format: "00:%02d / 00:%02d", Int(camera.videoRecordingSeconds), Int(camera.maxVideoDurationSeconds)))
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.62))
                            .clipShape(Capsule())
                            .padding(.top, 12)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }

                    if isProcessingVideo {
                        ZStack {
                            Color.black.opacity(0.65)
                            VStack(spacing: 10) {
                                ProgressView().tint(.white)
                                Text("Đang xử lý video...")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white)
                            }
                        }
                    }

                    // Animated Tap-to-Focus reticle
                    if let pt = focusIndicatorPoint {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.yellow, lineWidth: 1.8)
                            .frame(width: 68, height: 68)
                            .position(pt)
                            .transition(.scale(scale: 1.25).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }

                    if countdownRemaining > 0 {
                        VStack(spacing: 12) {
                            Text("\(countdownRemaining)")
                                .font(.system(size: 76, weight: .regular, design: .serif))
                                .foregroundStyle(.white)
                            Button("Hủy") {
                                cancelCountdown()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.6))
                            .clipShape(Capsule())
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // Bottom viewfinder controls: Exposure slider (on tap focus) + Multi-lens Zoom pill bar (0.5× · 1× · 2× · 3×)
                    if camera.isCameraReady || isPreviewSimulatorFallbackAllowed {
                        VStack(spacing: 10) {
                            if showExposureSlider {
                                HStack(spacing: 8) {
                                    Image(systemName: "sun.min")
                                        .font(.caption)
                                        .foregroundStyle(.yellow.opacity(0.85))
                                    Slider(
                                        value: Binding(
                                            get: { Double(camera.exposureBias) },
                                            set: { newVal in
                                                camera.setExposureBias(Float(newVal))
                                                scheduleFocusReticleHide()
                                            }
                                        ),
                                        in: Double(camera.minExposureBias)...Double(camera.maxExposureBias)
                                    )
                                    .tint(.yellow)
                                    .frame(width: 150)
                                    Image(systemName: "sun.max.fill")
                                        .font(.caption)
                                        .foregroundStyle(.yellow)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.58))
                                .clipShape(Capsule())
                                .transition(.opacity)
                            }

                            HStack(spacing: 6) {
                                ForEach(camera.quickZoomPresets, id: \.self) { preset in
                                    let isActive = isZoomPresetActive(preset)
                                    Button {
                                        UsTwoHaptics.light()
                                        camera.setDisplayZoom(preset, ramp: true)
                                    } label: {
                                        Text(isActive ? formatZoomLabel(camera.currentDisplayZoom) : formatZoomPreset(preset))
                                            .font(.system(size: isActive ? 12.5 : 12, weight: isActive ? .bold : .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(isActive ? .yellow : .white.opacity(0.92))
                                            .frame(minWidth: 34, minHeight: 34)
                                            .padding(.horizontal, isActive ? 4 : 0)
                                            .background(isActive ? Color.black.opacity(0.75) : Color.clear)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Mức zoom \(formatZoomPreset(preset))")
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.7))
                        }
                        .padding(.bottom, 12)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(camera.isRecordingVideo ? Color.red.opacity(0.85) : Color.white.opacity(0.22), lineWidth: camera.isRecordingVideo ? 2.5 : 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            let base = pinchStartZoom ?? camera.currentDisplayZoom
                            if pinchStartZoom == nil { pinchStartZoom = base }
                            camera.setDisplayZoom(base * scale, ramp: false)
                        }
                        .onEnded { _ in
                            pinchStartZoom = nil
                        }
                )
                .padding(.horizontal, 12)

                if let sendError, capturedData == nil, capturedVideoURL == nil {
                    Text(sendError)
                        .font(.caption)
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.45))
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                }

                Spacer(minLength: 10)

                // Photo / Video mode switcher pill directly above shutter
                HStack(spacing: 4) {
                    ForEach(CaptureMediaMode.allCases) { mode in
                        let active = captureMode == mode
                        Button {
                            guard !camera.isRecordingVideo, !camera.isStartingVideo, !camera.isSwitchingCamera else { return }
                            UsTwoHaptics.light()
                            withAnimation(.easeInOut(duration: 0.16)) {
                                captureMode = mode
                            }
                        } label: {
                            Text(mode.labelVi)
                                .font(.system(size: 13.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary.opacity(0.8))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .background(active ? UsTwoTheme.accent : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(UsTwoTheme.surfaceElevated)
                .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                .clipShape(Capsule())
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height),
                                  !camera.isRecordingVideo,
                                  !camera.isStartingVideo,
                                  !isProcessingVideo,
                                  countdownRemaining == 0 else { return }
                            let nextMode: CaptureMediaMode = value.translation.width < 0 ? .video : .photo
                            guard captureMode != nextMode else { return }
                            UsTwoHaptics.light()
                            withAnimation(.easeInOut(duration: 0.16)) { captureMode = nextMode }
                        }
                )
                .padding(.bottom, 14)

                // Bottom V6 Shutter Dock: Gallery (Photos + Videos) · 76pt Shutter (Photo / Record Video) · Flip Camera
                HStack {
                    if camera.isRecordingVideo {
                        Color.clear.frame(width: 56, height: 56)
                    } else {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .any(of: [.images, .videos])) {
                            lastPhotoThumb
                                .frame(width: 50, height: 50)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(UsTwoTheme.divider, lineWidth: 1)
                                )
                        }
                        .disabled(isProcessingVideo)
                        .frame(width: 56, height: 56)
                        .accessibilityLabel("Chọn ảnh hoặc video từ thư viện")
                    }

                    Spacer()

                    Button {
                        UsTwoHaptics.medium()
                        if countdownRemaining > 0 {
                            cancelCountdown()
                        } else if quickVideoWasStarted {
                            quickVideoWasStarted = false
                            didRecognizeLongPress = false
                            stopQuickVideoWhenReady()
                        } else if didRecognizeLongPress {
                            didRecognizeLongPress = false
                        } else if captureMode == .video {
                            toggleVideoRecording()
                        } else {
                            triggerCaptureWithTimer()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(captureMode == .video ? Color.gray.opacity(0.30) : UsTwoTheme.accent, lineWidth: 3.4)
                                .frame(width: 76, height: 76)
                            if camera.isRecordingVideo {
                                Circle()
                                    .trim(from: 0, to: min(camera.videoRecordingSeconds / camera.maxVideoDurationSeconds, 1))
                                    .stroke(Color.red, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 76, height: 76)
                            }
                            if captureMode == .video {
                                if camera.isRecordingVideo {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.red)
                                        .frame(width: 30, height: 30)
                                } else {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 60, height: 60)
                                }
                            } else {
                                Circle()
                                    .fill(UsTwoTheme.accent)
                                    .frame(width: 62, height: 62)
                            }
                        }
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(isProcessingVideo
                        || (camera.isStartingVideo && !quickVideoWasStarted)
                        || camera.isCapturingPhoto
                        || (!camera.isCameraReady && !isPreviewSimulatorFallbackAllowed))
                    .opacity((camera.isCameraReady || isPreviewSimulatorFallbackAllowed) ? 1.0 : 0.4)
                    .accessibilityLabel(countdownRemaining > 0 ? "Hủy đếm ngược" : (captureMode == .video ? (camera.isRecordingVideo ? "Dừng quay video" : "Quay video") : "Chụp ảnh"))
                    .accessibilityHint(countdownRemaining > 0 ? "Chạm để hủy hẹn giờ chụp" : "Chạm để chụp; nhấn giữ để quay video nhanh")
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.35)
                            .onEnded { _ in
                                guard captureMode == .photo, countdownRemaining == 0 else { return }
                                didRecognizeLongPress = true
                                startQuickVideo()
                            }
                    )

                    Spacer()

                    if camera.isRecordingVideo {
                        Color.clear.frame(width: 48, height: 48)
                    } else {
                        Button {
                            UsTwoHaptics.light()
                            camera.flipCamera()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(width: 48, height: 48)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(Circle())
                        }
                        .disabled(!camera.isCameraReady || camera.isSwitchingCamera || camera.isStartingVideo || camera.isCapturingPhoto || countdownRemaining > 0 || isProcessingVideo)
                        .opacity(camera.isCameraHardwareAvailable ? 1.0 : 0.45)
                        .accessibilityLabel("Đổi camera trước sau")
                    }
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 18)
            }

            if !camera.isCameraReady && !camera.isSwitchingCamera && !isPreviewSimulatorFallbackAllowed {
                cameraPermissionScreen
                    .zIndex(10)
                    .transition(.opacity)
            }

            if screenFlashActive {
                Color(red: 1.0, green: 0.97, blue: 0.91)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(.light)
    }

    private var isPreviewSimulatorFallbackAllowed: Bool {
        #if USTWO_PREVIEW
        return true
        #else
        return false
        #endif
    }

    private var cameraPermissionScreen: some View {
        let title: String
        let detail: String
        switch camera.availabilityState {
        case .checking, .notDetermined:
            title = "Đang kiểm tra quyền máy ảnh"
            detail = "Bạn vẫn có thể chọn ảnh hoặc video từ thư viện để đăng vào Khoảnh khắc."
        case .denied:
            title = "Chưa bật quyền máy ảnh"
            detail = "Bạn vẫn có thể chọn ảnh hoặc video từ thư viện để đăng vào Khoảnh khắc."
        case .restricted:
            title = "Máy ảnh đang bị giới hạn"
            detail = "Thiết lập trên thiết bị đang giới hạn quyền dùng máy ảnh. Bạn vẫn có thể chọn từ thư viện."
        case .unavailable:
            title = "Máy ảnh không khả dụng"
            detail = "Thiết bị hiện không có máy ảnh dùng được. Bạn vẫn có thể chọn từ thư viện."
        case .interrupted:
            title = "Máy ảnh đang tạm dừng"
            detail = "Đóng ứng dụng đang dùng máy ảnh rồi thử mở lại."
        case .configurationFailed:
            title = "Không mở được máy ảnh"
            detail = camera.captureError ?? "Hãy thử mở lại máy ảnh hoặc chọn nội dung từ thư viện."
        case .authorized:
            title = "Đang mở máy ảnh"
            detail = camera.captureError ?? "Bạn vẫn có thể chọn nội dung từ thư viện."
        }

        return ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button {
                        UsTwoHaptics.light()
                        camera.stop()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Đóng máy ảnh")
                    Spacer()
                    Text("Máy ảnh")
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(UsTwoTheme.accent)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Spacer(minLength: 20)

                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(UsTwoTheme.surfaceElevated)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(.white, lineWidth: 8)
                                .padding(5)
                        }
                        .overlay {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 78, weight: .ultraLight))
                                .foregroundStyle(UsTwoTheme.accent.opacity(0.7))
                        }
                        .frame(width: 226, height: 212)
                        .rotationEffect(.degrees(6))
                        .shadow(color: .black.opacity(0.12), radius: 18, y: 9)

                    Image(systemName: "camera.fill")
                        .font(.system(size: 52, weight: .regular))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 98, height: 84)
                        .background(UsTwoTheme.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(UsTwoTheme.accent, lineWidth: 3))
                        .rotationEffect(.degrees(-4))
                        .offset(x: -34, y: 16)

                    Image(systemName: "lock.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .frame(width: 48, height: 48)
                        .background(UsTwoTheme.accent, in: Circle())
                        .overlay(Circle().stroke(UsTwoTheme.background, lineWidth: 4))
                        .offset(x: 58, y: 19)
                }
                .frame(height: 250)
                .accessibilityHidden(true)

                Text(title)
                    .font(.system(size: 31, weight: .bold, design: .serif))
                    .foregroundStyle(UsTwoTheme.accent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 20)

                Text(detail)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 30)
                    .padding(.top, 12)

                Spacer(minLength: 22)

                PhotosPicker(selection: $selectedPhotoItem, matching: .any(of: [.images, .videos])) {
                    Label("Chọn từ thư viện", systemImage: "photo.on.rectangle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(UsTwoTheme.accent, in: Capsule())
                }
                .accessibilityHint("Chọn ảnh hoặc video để đăng vào Khoảnh khắc")
                .padding(.horizontal, 22)

                if camera.availabilityState == .denied || camera.availabilityState == .restricted {
                    Button {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    } label: {
                        Label("Mở Cài đặt", systemImage: "arrow.up.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(minHeight: 48)
                    }
                    .padding(.top, 8)
                } else if camera.availabilityState == .interrupted || camera.availabilityState == .configurationFailed {
                    Button("Thử mở lại") { Task { await camera.checkAndStart() } }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: 48)
                        .padding(.top, 8)
                } else {
                    Spacer().frame(height: 12)
                }
            }
            .padding(.bottom, 22)
        }
        .preferredColorScheme(.light)
    }

    private var lastPhotoThumb: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(UsTwoTheme.surfaceElevated)
            .overlay {
                if let latestLibraryThumbnail {
                    Image(uiImage: latestLibraryThumbnail)
                        .resizable()
                        .scaledToFill()
                        .clipped()
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
    }

    private func loadLatestLibraryThumbnail() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            latestLibraryThumbnail = nil
            return
        }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: .image, options: fetchOptions).firstObject else {
            latestLibraryThumbnail = nil
            return
        }

        let requestOptions = PHImageRequestOptions()
        requestOptions.deliveryMode = .highQualityFormat
        requestOptions.resizeMode = .fast
        requestOptions.isNetworkAccessAllowed = false
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 128, height: 128),
            contentMode: .aspectFill,
            options: requestOptions
        ) { image, info in
            guard let image,
                  info?[PHImageCancelledKey] as? Bool != true,
                  info?[PHImageErrorKey] == nil else { return }
            Task { @MainActor in latestLibraryThumbnail = image }
        }
    }

    private var previewSimulatedViewfinder: some View {
        Color(white: 0.08)
            .overlay {
                #if USTWO_PREVIEW
                if let catData = PreviewAssetFactory.cameraViewfinderCatData(),
                   let img = UIImage(data: catData) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(max(1.0, camera.currentDisplayZoom))
                }
                #endif
            }
            .clipped()
    }

    private var cameraFallbackSurface: some View {
        let title: String
        let detail: String
        switch camera.availabilityState {
        case .checking, .notDetermined:
            title = "Đang kiểm tra máy ảnh"
            detail = "Bạn vẫn có thể chọn ảnh hoặc video trong thư viện."
        case .denied:
            title = "Chưa bật quyền máy ảnh"
            detail = "Cho phép UsTwo dùng máy ảnh trong Cài đặt, hoặc chọn ảnh và video từ thư viện."
        case .restricted:
            title = "Máy ảnh bị giới hạn"
            detail = "Thiết lập trên thiết bị đang giới hạn quyền dùng máy ảnh. Bạn vẫn có thể chọn từ thư viện."
        case .unavailable:
            title = "Máy ảnh không khả dụng"
            detail = "Thiết bị hiện không có máy ảnh dùng được. Bạn vẫn có thể chọn từ thư viện."
        case .interrupted:
            title = "Máy ảnh đang tạm dừng"
            detail = "Đóng ứng dụng đang dùng máy ảnh rồi thử mở lại."
        case .configurationFailed:
            title = "Không mở được máy ảnh"
            detail = camera.captureError ?? "Hãy thử khởi động lại máy ảnh hoặc chọn nội dung từ thư viện."
        case .authorized:
            title = "Đang mở máy ảnh"
            detail = camera.captureError ?? "Bạn vẫn có thể chọn ảnh hoặc video trong thư viện."
        }

        return ZStack {
            UsTwoTheme.background
            VStack(spacing: 12) {
                Image(systemName: camera.availabilityState == .denied || camera.availabilityState == .restricted ? "camera.badge.ellipsis" : "camera")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(UsTwoTheme.accent)
                Text(title)
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(UsTwoTheme.accent)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 22)

                PhotosPicker(selection: $selectedPhotoItem, matching: .any(of: [.images, .videos])) {
                    Label("Chọn từ thư viện", systemImage: "photo.on.rectangle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 48)
                        .background(UsTwoTheme.accent, in: Capsule())
                }
                .accessibilityHint("Chọn ảnh hoặc video để gửi vào Khoảnh khắc")

                if camera.availabilityState == .denied || camera.availabilityState == .restricted {
                    Button("Mở Cài đặt") {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: 44)
                } else if camera.availabilityState == .interrupted || camera.availabilityState == .configurationFailed {
                    Button("Thử mở lại") { Task { await camera.checkAndStart() } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: 44)
                }
            }
            .padding(18)
        }
    }

    // MARK: - M07 Review & Send Screen (V6 Paper Palette)

    private func reviewAndSendView(image: UIImage, rawData: Data) -> some View {
        let partnerName = env.partnerDisplayLabel

        return ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button {
                        UsTwoHaptics.light()
                        resetAfterCancelOrDiscard()
                    } label: {
                        Text("Chụp lại")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .disabled(isSending || isQueuedOfflineNotice)

                    Spacer()

                    Text("Gửi ảnh")
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        if let rotated = rotateImage90Degrees(rawData) {
                            capturedData = rotated
                            filteredPreviewImage = nil
                            selectedFilter = .original
                            resetCropState()
                            pendingClientId = nil
                        }
                    } label: {
                        Image(systemName: "rotate.right")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .disabled(isSending)
                    .accessibilityLabel("Xoay ảnh 90 độ")
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 8 : 42)
                #else
                .padding(.top, 8)
                #endif

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        // Exact 1:1 WYSIWYG square interactive cropper — computed dimensions match `cropSquareInteractive` 1:1.
                        let previewUIImage = filteredPreviewImage ?? image
                        let imgW = max(previewUIImage.size.width, 1)
                        let imgH = max(previewUIImage.size.height, 1)
                        let minZoomForFit = min(imgW, imgH) / max(imgW, imgH)
                        let isNonSquare = abs(imgW - imgH) / max(imgW, imgH) > 0.02
                        VStack(spacing: 8) {
                            GeometryReader { geo in
                                let side = max(geo.size.width, 1)
                                let fillScale = max(side / imgW, side / imgH)
                                let drawW = imgW * fillScale * cropScale
                                let drawH = imgH * fillScale * cropScale

                                ZStack(alignment: .bottom) {
                                    Color.black
                                        .frame(width: side, height: side)
                                        .overlay {
                                            Image(uiImage: previewUIImage)
                                                .resizable()
                                                .interpolation(.high)
                                                .frame(width: drawW, height: drawH)
                                                .offset(cropOffset)
                                        }
                                        .clipped()

                                    if isAdjustingCrop {
                                        RuleOfThirdsGridOverlay()
                                            .allowsHitTesting(false)
                                    }

                                    if !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(caption)
                                            .font(captionFontStyle.swiftUIFont(size: 21))
                                            .foregroundStyle(StyledCaption.colorFromHex(captionColorHex))
                                            .multilineTextAlignment(.center)
                                            .lineLimit(4)
                                            .shadow(color: .black.opacity(0.75), radius: 6, x: 0, y: 2)
                                            .padding(.horizontal, 20)
                                            .padding(.bottom, 16)
                                            .allowsHitTesting(false)
                                    }
                                }
                                .frame(width: side, height: side)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                                        .stroke(UsTwoTheme.divider, lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture()
                                        .onChanged { val in
                                            isAdjustingCrop = true
                                            let proposed = CGSize(
                                                width: cropBaseOffset.width + val.translation.width,
                                                height: cropBaseOffset.height + val.translation.height
                                            )
                                            cropOffset = clampCropOffset(proposed, image: previewUIImage, scale: cropScale, viewportSide: side)
                                        }
                                        .onEnded { _ in
                                            cropBaseOffset = cropOffset
                                            isAdjustingCrop = false
                                        }
                                )
                                .simultaneousGesture(
                                    MagnificationGesture()
                                        .onChanged { val in
                                            isAdjustingCrop = true
                                            let nextScale = min(max(minZoomForFit, cropBaseScale * val), 4.0)
                                            cropScale = nextScale
                                            cropOffset = clampCropOffset(cropOffset, image: previewUIImage, scale: nextScale, viewportSide: side)
                                        }
                                        .onEnded { _ in
                                            cropBaseScale = cropScale
                                            cropBaseOffset = cropOffset
                                            isAdjustingCrop = false
                                        }
                                )
                                .onAppear { cropViewportSide = side }
                                .onChange(of: side) { _, newSide in cropViewportSide = newSide }
                            }
                            .aspectRatio(1, contentMode: .fit)

                            HStack(spacing: 10) {
                                Image(systemName: "crop")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Text("Chỉnh khung 1:1 — ảnh tải lên giống hệt xem trước")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if isNonSquare {
                                    let isCurrentlyFit = cropScale < 0.99
                                    Button(isCurrentlyFit ? "Lấp đầy" : "Toàn ảnh") {
                                        UsTwoHaptics.light()
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            cropScale = isCurrentlyFit ? 1.0 : minZoomForFit
                                            cropBaseScale = cropScale
                                            cropOffset = .zero
                                            cropBaseOffset = .zero
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                }
                                if abs(cropScale - 1.0) > 0.01 || abs(cropOffset.width) > 1 || abs(cropOffset.height) > 1 {
                                    Button("Đặt lại") {
                                        withAnimation(.easeOut(duration: 0.18)) { resetCropState() }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                        }

                        // Subtle on-device Photo Filter strip (Gốc · Ấm áp · Trong trẻo · Đen trắng)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(PhotoFilterPreset.allCases) { preset in
                                    let active = selectedFilter == preset
                                    Button {
                                        UsTwoHaptics.light()
                                        selectedFilter = preset
                                        filteredPreviewImage = (preset == .original)
                                            ? nil
                                            : CameraMediaProcessor.applyFilter(preset, to: image)
                                    } label: {
                                        Text(preset.labelVi)
                                            .font(.caption.weight(active ? .semibold : .medium))
                                            .foregroundStyle(active ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 7)
                                            .background(active ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // Underlined caption input
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Viết lời nhắn hiển thị phía dưới ảnh…", text: $caption)
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .focused($isCaptionFocused)
                                    .submitLabel(.done)
                                    .onSubmit { isCaptionFocused = false }
                                Image(systemName: "pencil")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        // Font & Color picker for photo text
                        captionStylePicker

                        Text("Có thể hiện trên Widget")
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        if let deliveryStatusText {
                            HStack(spacing: 8) {
                                Image(systemName: isQueuedOfflineNotice ? "clock" : "checkmark.circle")
                                    .foregroundStyle(isQueuedOfflineNotice ? UsTwoTheme.statusWarning : UsTwoTheme.sage)
                                Text(deliveryStatusText)
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let sendError {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Chưa gửi được: \(sendError)")
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                Button("Thử gửi lại") {
                                    Task { await sendProcessedPhoto(rawData: rawData) }
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider().overlay(UsTwoTheme.divider)
                if isQueuedOfflineNotice {
                    UsTwoPrimaryButton("Đã lưu chờ mạng · Quay lại", action: {
                        finishAndNavigateAfterSend()
                    })
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                } else {
                    UsTwoPrimaryButton(
                        "Gửi cho \(partnerName)",
                        isLoading: isSending
                    ) {
                        Task { await sendProcessedPhoto(rawData: rawData) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .background(UsTwoTheme.background)
        }
    }

    // MARK: - Actions

    private func triggerCaptureWithTimer() {
        cancelCountdown()
        countdownTask = Task {
            if timerSeconds > 0 {
                for sec in stride(from: timerSeconds, through: 1, by: -1) {
                    if Task.isCancelled { return }
                    countdownRemaining = sec
                    try? await Task.sleep(for: .seconds(1))
                }
                if Task.isCancelled { return }
                countdownRemaining = 0
            }

            if camera.isCameraReady {
                let shouldScreenFlash = camera.isUsingFrontCamera && camera.flashMode == .on
                if shouldScreenFlash {
                    withAnimation(.easeOut(duration: 0.08)) { screenFlashActive = true }
                    try? await Task.sleep(for: .milliseconds(140))
                }
                let photoData = Task.isCancelled ? nil : await camera.capturePhoto()
                if shouldScreenFlash {
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(.easeOut(duration: 0.12)) { screenFlashActive = false }
                }
                guard !Task.isCancelled else { return }
                guard let data = photoData else {
                    sendError = "Không thể chụp ảnh. Hãy thử lại."
                    return
                }
                // Crop camera photo to exact 1:1 square matching what the user framed in the square viewfinder
                capturedData = CameraMediaProcessor.cropToSquare(imageData: data) ?? data
                selectedFilter = .original
                filteredPreviewImage = nil
                resetCropState()
                pendingClientId = nil
                sendError = nil
                isQueuedOfflineNotice = false
                camera.stop()
            } else {
                #if USTWO_PREVIEW
                capturedData = PreviewAssetFactory.cameraViewfinderCatData()
                    ?? PreviewAssetFactory.makeSamplePhoto(index: 3, title: "Khoảnh khắc mới", isLandscape: false)
                selectedFilter = .original
                filteredPreviewImage = nil
                resetCropState()
                pendingClientId = nil
                sendError = nil
                isQueuedOfflineNotice = false
                #endif
            }
        }
    }

    private func toggleVideoRecording() {
        if camera.isRecordingVideo {
            camera.stopVideoRecording()
            return
        }
        Task {
            sendError = nil
            guard let rawURL = await camera.startVideoRecording() else {
                if isQuickVideoCapture {
                    quickVideoWasStarted = false
                    isQuickVideoCapture = false
                    captureMode = .photo
                }
                return
            }
            isProcessingVideo = true
            camera.stop()
            guard let processed = await CameraMediaProcessor.processVideo(inputURL: rawURL, maxDurationSeconds: 15.0) else {
                try? FileManager.default.removeItem(at: rawURL)
                sendError = "Không thể lưu video. Vui lòng thử quay lại."
                await camera.checkAndStart()
                isProcessingVideo = false
                if isQuickVideoCapture {
                    quickVideoWasStarted = false
                    isQuickVideoCapture = false
                    captureMode = .photo
                }
                return
            }
            try? FileManager.default.removeItem(at: rawURL)
            let previewURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_prev_\(UUID().uuidString.lowercased()).mp4")
            do {
                try processed.mp4Data.write(to: previewURL, options: .atomic)
                capturedVideoURL = previewURL
                capturedVideoData = processed.mp4Data
                capturedVideoDuration = processed.durationSeconds
                capturedData = nil
                pendingClientId = nil
                isQueuedOfflineNotice = false
            } catch {
                try? FileManager.default.removeItem(at: previewURL)
                sendError = "Không thể lưu bản xem trước video. Hãy thử lại."
                await camera.checkAndStart()
            }
            isProcessingVideo = false
            if isQuickVideoCapture {
                quickVideoWasStarted = false
                isQuickVideoCapture = false
                captureMode = .photo
            }
        }
    }

    private func startQuickVideo() {
        guard captureMode == .photo,
              !quickVideoWasStarted,
              !isProcessingVideo,
              countdownRemaining == 0,
              camera.isAuthorized,
              camera.isCameraHardwareAvailable else { return }
        // If iOS still needs to show a microphone prompt, do not begin a recording
        // after the user's finger has already lifted. Video-only recording remains available.
        guard AVCaptureDevice.authorizationStatus(for: .audio) != .notDetermined else {
            sendError = "Mở chế độ Video trước để cấp quyền micro, rồi thử quay nhanh lại."
            return
        }
        quickVideoWasStarted = true
        isQuickVideoCapture = true
        captureMode = .video
        toggleVideoRecording()
    }

    private func stopQuickVideoWhenReady() {
        Task { @MainActor in
            for _ in 0..<20 {
                if camera.isRecordingVideo || camera.isStartingVideo {
                    camera.stopVideoRecording()
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            if camera.isRecordingVideo { camera.stopVideoRecording() }
        }
    }

    private func resetCropState() {
        cropScale = 1.0
        cropBaseScale = 1.0
        cropOffset = .zero
        cropBaseOffset = .zero
        isAdjustingCrop = false
    }

    private func clampCropOffset(_ proposed: CGSize, image: UIImage, scale: CGFloat, viewportSide: CGFloat) -> CGSize {
        guard viewportSide > 0, image.size.width > 0, image.size.height > 0 else { return .zero }
        let baseScale = max(viewportSide / image.size.width, viewportSide / image.size.height)
        let renderedW = image.size.width * baseScale * scale
        let renderedH = image.size.height * baseScale * scale
        let maxX = max(0, (renderedW - viewportSide) / 2)
        let maxY = max(0, (renderedH - viewportSide) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    // MARK: - Video Review & Send Screen (1:1 Square Loop Preview + Caption)

    private func reviewAndSendVideoView(videoURL: URL, mp4Data: Data) -> some View {
        let partnerName = env.partnerDisplayLabel

        return ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button {
                        UsTwoHaptics.light()
                        resetAfterCancelOrDiscard()
                    } label: {
                        Text("Quay lại")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .disabled(isSending || isQueuedOfflineNotice)

                    Spacer()

                    Text("Gửi video")
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Spacer()

                    if importedVideoSourceURL != nil {
                        Button {
                            showVideoTrimEditor = true
                        } label: {
                            Image(systemName: "scissors")
                                .font(.body)
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                        }
                        .accessibilityLabel("Cắt lại video từ thư viện")
                        .disabled(isSending || isQueuedOfflineNotice)
                    }

                    Button {
                        UsTwoHaptics.light()
                        isPreviewVideoMuted.toggle()
                    } label: {
                        Image(systemName: isPreviewVideoMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(isPreviewVideoMuted ? "Bật tiếng" : "Tắt tiếng")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ZStack(alignment: .bottom) {
                            SquareVideoLoopView(
                                videoURL: videoURL,
                                isMuted: isPreviewVideoMuted,
                                isPlayingActive: !showVideoTrimEditor && scenePhase == .active
                            )
                                .aspectRatio(1, contentMode: .fit)

                            VStack {
                                HStack {
                                    Label(String(format: "%.0fs", max(1, capturedVideoDuration.rounded())), systemImage: "video.fill")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.black.opacity(0.55))
                                        .clipShape(Capsule())
                                    Spacer()
                                }
                                .padding(12)
                                Spacer()
                            }
                            .allowsHitTesting(false)

                            if !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(caption)
                                    .font(captionFontStyle.swiftUIFont(size: 21))
                                    .foregroundStyle(StyledCaption.colorFromHex(captionColorHex))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(4)
                                    .shadow(color: .black.opacity(0.75), radius: 6, x: 0, y: 2)
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 16)
                                    .allowsHitTesting(false)
                            }
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(UsTwoTheme.divider, lineWidth: 1)
                        )

                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Viết lời nhắn hiển thị phía dưới video", text: $caption)
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .focused($isCaptionFocused)
                                    .submitLabel(.done)
                                    .onSubmit { isCaptionFocused = false }
                                Image(systemName: "pencil")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        // Font & Color picker for video text (identical to photo review)
                        captionStylePicker

                        Text("Có thể hiện trên Widget")
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        if let deliveryStatusText {
                            HStack(spacing: 8) {
                                Image(systemName: isQueuedOfflineNotice ? "clock" : "checkmark.circle")
                                    .foregroundStyle(isQueuedOfflineNotice ? UsTwoTheme.statusWarning : UsTwoTheme.sage)
                                Text(deliveryStatusText)
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let sendError {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Chưa gửi được: \(sendError)")
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                Button("Thử gửi lại") {
                                    Task { await sendProcessedVideo(mp4Data: mp4Data) }
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider().overlay(UsTwoTheme.divider)
                if isQueuedOfflineNotice {
                    UsTwoPrimaryButton("Đã lưu chờ mạng · Quay lại", action: {
                        finishAndNavigateAfterSend()
                    })
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                } else {
                    UsTwoPrimaryButton("Gửi video cho \(partnerName)", isLoading: isSending) {
                        Task { await sendProcessedVideo(mp4Data: mp4Data) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .background(UsTwoTheme.background)
        }
    }

    private var captionStylePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CaptionFontStyle.allCases) { style in
                        Button {
                            UsTwoHaptics.light()
                            captionFontStyle = style
                        } label: {
                            Text(style.labelVi)
                                .font(style.swiftUIFont(size: 13))
                                .foregroundStyle(captionFontStyle == style ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(captionFontStyle == style ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 12) {
                ForEach(StyledCaption.paletteHexes, id: \.self) { hex in
                    Button {
                        UsTwoHaptics.light()
                        captionColorHex = hex
                    } label: {
                        Circle()
                            .fill(StyledCaption.colorFromHex(hex))
                            .frame(width: 26, height: 26)
                            .overlay(
                                Circle().stroke(
                                    captionColorHex == hex ? UsTwoTheme.accent : UsTwoTheme.divider,
                                    lineWidth: captionColorHex == hex ? 2.5 : 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
    }

    private func importLibraryVideo(_ item: PhotosPickerItem) async {
        isProcessingVideo = true
        sendError = nil
        camera.stop()
        var newlyCopiedSource: URL?
        do {
            guard let picked = try await item.loadTransferable(type: PickedVideoTransferable.self) else {
                throw BackendError.serverError("Thư viện không trả về tệp video.")
            }
            newlyCopiedSource = picked.url
            guard let duration = await CameraMediaProcessor.videoDurationSeconds(inputURL: picked.url) else {
                throw BackendError.serverError("Không đọc được video. Hãy tải video về máy rồi thử lại.")
            }

            if let previousSource = importedVideoSourceURL, previousSource != picked.url {
                try? FileManager.default.removeItem(at: previousSource)
            }
            importedVideoSourceURL = picked.url
            newlyCopiedSource = nil
            importedTrimStart = 0
            importedTrimEnd = min(duration, 15)

            if duration > 15.0 {
                isProcessingVideo = false
                showVideoTrimEditor = true
                return
            }

            guard let processed = await CameraMediaProcessor.processVideo(inputURL: picked.url, maxDurationSeconds: 15) else {
                throw BackendError.serverError("Không thể xử lý video. Hãy thử chọn tệp khác.")
            }
            let selection = CameraMediaProcessor.VideoTrimSelection(sourceDuration: duration, startTime: 0, endTime: duration)
            installTrimmedVideo(processed, selection: selection)
        } catch is CancellationError {
            if let newlyCopiedSource { try? FileManager.default.removeItem(at: newlyCopiedSource) }
            if importedVideoSourceURL == nil { Task { await camera.checkAndStart() } }
        } catch {
            if let newlyCopiedSource { try? FileManager.default.removeItem(at: newlyCopiedSource) }
            sendError = error.localizedDescription
            Task { await camera.checkAndStart() }
        }
        isProcessingVideo = false
    }

    private func importLibraryPhoto(_ item: PhotosPickerItem) async {
        camera.stop()
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                throw BackendError.serverError("Ảnh không có dữ liệu. Hãy chọn lại ảnh.")
            }
            guard UIImage(data: data) != nil else {
                throw BackendError.serverError("Không đọc được ảnh. Hãy tải ảnh về máy rồi thử lại.")
            }
            capturedData = data
            if let capturedVideoURL { try? FileManager.default.removeItem(at: capturedVideoURL) }
            capturedVideoURL = nil
            capturedVideoData = nil
            capturedVideoDuration = 0
            releaseImportedVideoSource()
            selectedFilter = .original
            filteredPreviewImage = nil
            resetCropState()
            pendingClientId = nil
            sendError = nil
            deliveryStatusText = nil
            isQueuedOfflineNotice = false
        } catch is CancellationError {
            Task { await camera.checkAndStart() }
        } catch {
            sendError = error.localizedDescription
            Task { await camera.checkAndStart() }
        }
    }

    private func installTrimmedVideo(
        _ processed: CameraMediaProcessor.ProcessedVideo,
        selection: CameraMediaProcessor.VideoTrimSelection
    ) {
        let nextURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_prev_\(UUID().uuidString.lowercased()).mp4")
        do {
            try processed.mp4Data.write(to: nextURL, options: .atomic)
            let previousPreview = capturedVideoURL
            capturedVideoURL = nextURL
            capturedVideoData = processed.mp4Data
            capturedVideoDuration = processed.durationSeconds
            capturedData = nil
            importedTrimStart = selection.startTime
            importedTrimEnd = selection.endTime
            pendingClientId = nil
            sendError = nil
            deliveryStatusText = nil
            isQueuedOfflineNotice = false
            camera.stop()
            UsTwoHaptics.success()
            if let previousPreview, previousPreview != nextURL {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(650))
                    try? FileManager.default.removeItem(at: previousPreview)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: nextURL)
            sendError = "Không thể lưu bản xem trước video. Hãy thử lại."
        }
    }

    private func releaseImportedVideoSource() {
        guard let sourceURL = importedVideoSourceURL else { return }
        importedVideoSourceURL = nil
        importedTrimStart = 0
        importedTrimEnd = 0
        try? FileManager.default.removeItem(at: sourceURL)
    }

    private func sendProcessedVideo(mp4Data: Data) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSending = true
        sendError = nil
        deliveryStatusText = "Đang tải video lên..."
        defer { isSending = false }

        let encodedCaption = StyledCaption.encode(text: caption, fontStyle: captionFontStyle, colorHex: captionColorHex)
        let filename = "upload_\(UUID().uuidString.lowercased()).mp4"

        do {
            _ = try env.mediaStore.writeProtectedData(mp4Data, filename: filename)
            let outbox = env.syncEngine.enqueueMoment(
                coupleId: couple.id,
                senderId: uid,
                localMediaFilename: filename,
                caption: encodedCaption.isEmpty ? nil : encodedCaption,
                allowWidget: allowWidget,
                existingClientId: pendingClientId
            )
            pendingClientId = outbox.clientId

            let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
            switch outcome {
            case .confirmed:
                await env.refreshDelta()
                UsTwoHaptics.success()
                finishAndNavigateAfterSend()
            case .queuedOffline:
                isQueuedOfflineNotice = true
                deliveryStatusText = "Đã lưu trên máy — sẽ tự gửi video cho \(env.partnerDisplayLabel) khi có mạng."
            case .failed(let reason):
                deliveryStatusText = nil
                sendError = reason
            }
        } catch {
            deliveryStatusText = nil
            sendError = error.localizedDescription
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = 0
    }

    private func resetAfterCancelOrDiscard() {
        if let vidURL = capturedVideoURL {
            try? FileManager.default.removeItem(at: vidURL)
        }
        releaseImportedVideoSource()
        capturedData = nil
        capturedVideoURL = nil
        capturedVideoData = nil
        capturedVideoDuration = 0
        selectedFilter = .original
        filteredPreviewImage = nil
        resetCropState()
        caption = ""
        allowWidget = true
        pendingClientId = nil
        sendError = nil
        deliveryStatusText = nil
        isQueuedOfflineNotice = false
        Task { await camera.checkAndStart() }
    }

    private var flashIconName: String {
        switch camera.flashMode {
        case .on: return "bolt.fill"
        case .auto: return "bolt"
        case .off: return "bolt.slash"
        @unknown default: return "bolt.slash"
        }
    }

    private var flashAccessibilityLabel: String {
        switch camera.flashMode {
        case .on: return "Đèn flash đang bật"
        case .auto: return "Đèn flash tự động"
        case .off: return "Đèn flash đang tắt"
        @unknown default: return "Đèn flash"
        }
    }

    private func showFocusReticle(at point: CGPoint) {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.72)) {
            focusIndicatorPoint = point
            showExposureSlider = true
        }
        scheduleFocusReticleHide()
    }

    private func scheduleFocusReticleHide() {
        focusHideTask?.cancel()
        focusHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                focusIndicatorPoint = nil
                showExposureSlider = false
            }
        }
    }

    private func isZoomPresetActive(_ preset: CGFloat) -> Bool {
        let presets = camera.quickZoomPresets
        guard let nearest = presets.min(by: { abs($0 - camera.currentDisplayZoom) < abs($1 - camera.currentDisplayZoom) }) else {
            return false
        }
        return nearest == preset
    }

    private func formatZoomPreset(_ val: CGFloat) -> String {
        if val < 1.0 { return "0.5" }
        return "\(Int(val.rounded()))"
    }

    private func formatZoomLabel(_ val: CGFloat) -> String {
        let rounded = (val * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 {
            return "\(Int(rounded.rounded()))×"
        }
        return String(format: "%.1f×", rounded)
    }

    private func sendProcessedPhoto(rawData: Data) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSending = true
        sendError = nil
        deliveryStatusText = "Đang gửi..."
        defer { isSending = false }

        // Apply exact interactive 1:1 square crop as framed by the user before applying filter & compression
        let croppedBytes: Data
        if let baseImg = UIImage(data: rawData),
           let squared = CameraMediaProcessor.cropSquareInteractive(
               image: baseImg,
               zoomScale: cropScale,
               offset: cropOffset,
               viewportSize: max(cropViewportSide, 200)
           ) {
            croppedBytes = squared
        } else {
            croppedBytes = CameraMediaProcessor.cropToSquare(imageData: rawData) ?? rawData
        }
        let filteredBytes = CameraMediaProcessor.applyFilter(selectedFilter, toData: croppedBytes) ?? croppedBytes
        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: filteredBytes, maxDimension: 2160, quality: 0.94) else {
            deliveryStatusText = nil
            sendError = "Không thể xử lý ảnh. Hãy thử chọn ảnh khác."
            return
        }

        let encodedCaption = StyledCaption.encode(text: caption, fontStyle: captionFontStyle, colorHex: captionColorHex)
        let filename = "upload_\(UUID().uuidString.lowercased()).jpg"

        do {
            _ = try env.mediaStore.writeProtectedData(processed.fullJpegData, filename: filename)
            let outbox = env.syncEngine.enqueueMoment(
                coupleId: couple.id,
                senderId: uid,
                localMediaFilename: filename,
                caption: encodedCaption.isEmpty ? nil : encodedCaption,
                allowWidget: allowWidget,
                existingClientId: pendingClientId
            )
            pendingClientId = outbox.clientId

            let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
            switch outcome {
            case .confirmed:
                await env.refreshDelta()
                UsTwoHaptics.success()
                finishAndNavigateAfterSend()
            case .queuedOffline:
                isQueuedOfflineNotice = true
                deliveryStatusText = "Đã lưu trên máy — sẽ tự gửi cho \(env.partnerDisplayLabel) khi có mạng."
            case .failed(let reason):
                deliveryStatusText = nil
                sendError = reason
            }
        } catch {
            deliveryStatusText = nil
            sendError = error.localizedDescription
        }
    }

    private func finishAndNavigateAfterSend() {
        if let vidURL = capturedVideoURL {
            try? FileManager.default.removeItem(at: vidURL)
        }
        releaseImportedVideoSource()
        capturedData = nil
        capturedVideoURL = nil
        capturedVideoData = nil
        capturedVideoDuration = 0
        selectedFilter = .original
        filteredPreviewImage = nil
        resetCropState()
        caption = ""
        allowWidget = true
        pendingClientId = nil
        sendError = nil
        deliveryStatusText = nil
        isQueuedOfflineNotice = false
        onClose()
        env.selectedTab = .capture
    }

    private func rotateImage90Degrees(_ data: Data) -> Data? {
        CameraMediaProcessor.rotate90Clockwise(imageData: data, quality: 0.95)
    }
}

private struct RuleOfThirdsGridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                path.move(to: CGPoint(x: w / 3, y: 0))
                path.addLine(to: CGPoint(x: w / 3, y: h))
                path.move(to: CGPoint(x: 2 * w / 3, y: 0))
                path.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                path.move(to: CGPoint(x: 0, y: h / 3))
                path.addLine(to: CGPoint(x: w, y: h / 3))
                path.move(to: CGPoint(x: 0, y: 2 * h / 3))
                path.addLine(to: CGPoint(x: w, y: 2 * h / 3))
            }
            .stroke(Color.white.opacity(0.32), lineWidth: 0.7)
        }
    }
}

private struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    let onTapFocus: (CGPoint, CGPoint) -> Void
    let onDoubleTapFlip: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapFocus: onTapFocus, onDoubleTapFlip: onDoubleTapFlip)
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.previewView = view

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)

        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        context.coordinator.onTapFocus = onTapFocus
        context.coordinator.onDoubleTapFlip = onDoubleTapFlip
    }

    final class Coordinator: NSObject {
        var onTapFocus: (CGPoint, CGPoint) -> Void
        var onDoubleTapFlip: () -> Void
        weak var previewView: PreviewUIView?

        init(onTapFocus: @escaping (CGPoint, CGPoint) -> Void, onDoubleTapFlip: @escaping () -> Void) {
            self.onTapFocus = onTapFocus
            self.onDoubleTapFlip = onDoubleTapFlip
        }

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = previewView else { return }
            let viewPoint = gesture.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)
            onTapFocus(devicePoint, viewPoint)
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            onDoubleTapFlip()
        }
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

private struct PartnerProfileSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var summary: PartnerMomentSummary?
    @State private var summaryFailed = false

    let onShowAll: () -> Void
    let onSelectMoment: (MomentItem) -> Void

    private var recentMoments: [MomentItem] {
        var unique: [UUID: MomentItem] = [:]
        for moment in env.moments + env.partnerMoments where moment.senderId != env.activeUserId && moment.recalledAt == nil {
            unique[moment.id] = moment
        }
        return unique.values.sorted { $0.createdAt > $1.createdAt }.prefix(3).map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 72,
                            accent: UsTwoTheme.sage,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 1.5
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(env.partnerDisplayLabel)
                                .font(UsTwoTheme.editorialTitle(24))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text("Khoảnh khắc đã chia sẻ")
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 0) {
                        partnerStat(value: summary.map { "\($0.totalCount)" } ?? "—", label: "Tất cả")
                        Divider().overlay(UsTwoTheme.divider).frame(height: 42)
                        partnerStat(value: summary.map { "\($0.photoCount)" } ?? "—", label: "Ảnh")
                        Divider().overlay(UsTwoTheme.divider).frame(height: 42)
                        partnerStat(value: summary.map { "\($0.videoCount)" } ?? "—", label: "Video")
                    }
                    .padding(.vertical, 14)
                    .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                    if summaryFailed {
                        Text("Chưa tải được thống kê. Kiểm tra kết nối rồi mở lại.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    HStack {
                        Text("Khoảnh khắc gần đây")
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        Button("Xem tất cả") { onShowAll() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }

                    if recentMoments.isEmpty {
                        Text("Chưa có khoảnh khắc nào.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                    } else {
                        ForEach(recentMoments) { moment in
                            Button {
                                onSelectMoment(moment)
                            } label: {
                                HStack(spacing: 12) {
                                    MomentImageView(moment: moment, contentMode: .fill, autoplayVideo: false)
                                        .frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(StyledCaption.parse(moment.caption)?.text ?? "Khoảnh khắc")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    UsTwoPrimaryButton("Mở hồ sơ", systemImage: "person.text.rectangle") {
                        dismiss()
                        env.navigateToUs(.profileHub)
                    }
                    .padding(.top, 4)
                }
                .padding(22)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle("Khoảnh khắc của \(env.partnerDisplayLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .task {
                guard let coupleId = env.couple?.id else { return }
                do {
                    summary = try await env.gateway.fetchPartnerMomentSummary(coupleId: coupleId)
                } catch {
                    summaryFailed = true
                }
            }
        }
    }

    private func partnerStat(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(UsTwoTheme.textPrimary)
            Text(label)
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}
