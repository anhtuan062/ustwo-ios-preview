import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// One playback owner shared by the inline Moments feed (C01) and its full-screen viewer (C07).
@MainActor
public final class MomentVideoPlaybackSession: ObservableObject {
    public enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case failed
    }

    @Published public private(set) var momentId: UUID?
    @Published public private(set) var mediaId: UUID?
    @Published public private(set) var player: AVPlayer?
    @Published public private(set) var currentTime: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var hasAudioTrack = false
    @Published public private(set) var isBuffering = false
    @Published public private(set) var loadState: LoadState = .idle
    @Published public private(set) var wantsPlayback = true
    @Published public private(set) var isMuted = true

    private var activeSurface: String?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var tempURL: URL?
    private var isScrubbing = false
    private var wasPlayingBeforeScrub = false
    private var seekRevision = UUID()
    private var playerGeneration = UUID()
    private var isInterrupted = false
    private var lastScrubSeekUptime: TimeInterval = 0
    private var audioSessionIsActive = false

    public init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self,
                      let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                if type == .began {
                    self.isInterrupted = true
                    self.player?.pause()
                } else {
                    let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
                    self.isInterrupted = false
                    if !shouldResume { self.wantsPlayback = false }
                    self.syncPlayback()
                }
            }
        }
    }

    public func prepare(momentId: UUID, mediaId: UUID, videoData: Data, durationSeconds: Double?) async throws {
        guard CameraMediaProcessor.isMP4VideoData(videoData) else {
            throw MomentVideoPlaybackError.invalidVideo
        }
        if self.momentId == momentId, self.mediaId == mediaId, player != nil, loadState == .ready { return }
        activeSurface = nil
        tearDownPlayer(removeFile: true)
        seekRevision = UUID()

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_moment_\(UUID().uuidString.lowercased()).mp4")
        let generation = UUID()
        playerGeneration = generation
        self.momentId = momentId
        self.mediaId = mediaId
        duration = durationSeconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
        currentTime = 0
        hasAudioTrack = false
        loadState = .loading
        wantsPlayback = true
        isMuted = true

        do {
            try await Task.detached(priority: .utility) {
                try videoData.write(to: url, options: .atomic)
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                guard (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else {
                    throw MomentVideoPlaybackError.emptyVideo
                }
            }.value
        } catch {
            if playerGeneration == generation { loadState = .failed }
            throw error
        }
        guard playerGeneration == generation, self.momentId == momentId, self.mediaId == mediaId else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        tempURL = url

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = isMuted
        player.actionAtItemEnd = .pause
        self.player = player
        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self, self.momentId == momentId, self.playerGeneration == generation else { return }
                self.isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate && self.activeSurface != nil && self.wantsPlayback
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.momentId == momentId, self.playerGeneration == generation else { return }
                switch item.status {
                case .readyToPlay:
                    self.loadState = .ready
                    let seconds = item.duration.seconds
                    if seconds.isFinite, seconds > 0 { self.duration = seconds }
                    self.syncPlayback()
                case .failed:
                    self.loadState = .failed
                    self.player?.pause()
                default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard time.seconds.isFinite else { return }
            Task { @MainActor [weak self] in
                guard let self, self.momentId == momentId, self.playerGeneration == generation, !self.isScrubbing else { return }
                self.currentTime = max(0, min(time.seconds, self.duration > 0 ? self.duration : time.seconds))
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.momentId == momentId, self.playerGeneration == generation else { return }
                self.currentTime = 0
                self.player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.syncPlayback() }
                }
            }
        }

        let asset = AVURLAsset(url: url)
        Task { [weak self] in
            let loadedDuration = try? await asset.load(.duration)
            let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            guard let self, self.momentId == momentId, self.playerGeneration == generation else { return }
            if let seconds = loadedDuration?.seconds, seconds.isFinite, seconds > 0 { self.duration = seconds }
            self.hasAudioTrack = !audioTracks.isEmpty
            self.syncPlayback()
        }
        syncPlayback()
    }

    public func setSurfaceActive(_ active: Bool, owner: String) {
        if active {
            guard let momentId, owner.hasSuffix(momentId.uuidString) else { return }
            activeSurface = owner
        } else if activeSurface == owner {
            activeSurface = nil
        }
        syncPlayback()
    }

    public func setMuted(_ muted: Bool) {
        guard muted != isMuted else { return }
        isMuted = muted
        player?.isMuted = muted || !hasAudioTrack
        syncPlayback()
    }

    public func togglePlayback() {
        wantsPlayback.toggle()
        syncPlayback()
    }

    public func beginScrubbing() {
        wasPlayingBeforeScrub = wantsPlayback
        isScrubbing = true
        lastScrubSeekUptime = 0
        player?.pause()
    }

    public func updateScrubbing(to seconds: Double) {
        guard isScrubbing, duration.isFinite, duration > 0 else { return }
        let target = min(max(seconds, 0), duration)
        currentTime = target
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastScrubSeekUptime >= 0.10 else { return }
        lastScrubSeekUptime = now
        let revision = UUID()
        seekRevision = revision
        player?.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: CMTime(seconds: 0.12, preferredTimescale: 600),
            toleranceAfter: CMTime(seconds: 0.12, preferredTimescale: 600)
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekRevision == revision, self.isScrubbing else { return }
            }
        }
    }

    public func endScrubbing(at seconds: Double) {
        guard duration.isFinite, duration > 0 else { isScrubbing = false; return }
        let target = min(max(seconds, 0), duration)
        let shouldResume = wasPlayingBeforeScrub
        isScrubbing = false
        currentTime = target
        let revision = UUID()
        seekRevision = revision
        player?.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekRevision == revision else { return }
                self.wantsPlayback = shouldResume
                self.syncPlayback()
            }
        }
    }

    public func seek(to seconds: Double, resumePlayback: Bool? = nil) {
        guard duration.isFinite, duration > 0 else { return }
        let shouldResume = resumePlayback ?? wantsPlayback
        let target = min(max(seconds, 0), duration)
        let revision = UUID()
        seekRevision = revision
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekRevision == revision else { return }
                self.currentTime = target
                self.wantsPlayback = shouldResume
                self.syncPlayback()
            }
        }
    }

    public func resumeForFullScreen() {
        wantsPlayback = true
        syncPlayback()
    }

    public func stop() {
        activeSurface = nil
        player?.pause()
    }

    public func invalidate(momentId: UUID? = nil) {
        guard momentId == nil || self.momentId == momentId else { return }
        activeSurface = nil
        tearDownPlayer(removeFile: true)
        seekRevision = UUID()
        self.momentId = nil
        mediaId = nil
        playerGeneration = UUID()
        currentTime = 0
        duration = 0
        hasAudioTrack = false
        isBuffering = false
        wantsPlayback = false
        isInterrupted = false
        loadState = .idle
    }

    private func syncPlayback() {
        guard let player, loadState != .failed else { return }
        guard activeSurface != nil, wantsPlayback, !isScrubbing, !isInterrupted else {
            player.pause()
            deactivateAudioSession()
            return
        }
        if !isMuted && hasAudioTrack { activateAudioSession() }
        player.isMuted = isMuted || !hasAudioTrack
        player.play()
    }

    private func activateAudioSession() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        do {
            try audio.setActive(true)
            audioSessionIsActive = true
        } catch {
            audioSessionIsActive = false
        }
    }

    private func tearDownPlayer(removeFile: Bool) {
        if let player, let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        player?.pause()
        deactivateAudioSession()
        player = nil
        if removeFile, let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        tempURL = nil
    }

    private func deactivateAudioSession() {
        guard audioSessionIsActive else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            audioSessionIsActive = false
        } catch {
            // Keep the state active so a later teardown can retry deactivation.
        }
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
    }
}

public enum MomentVideoPlaybackError: Error {
    case invalidVideo
    case emptyVideo
}

/// C21 inline player. Poster loading and full-file playback are independent, so a JPEG poster can never become the video source.
public struct MomentInlineVideoView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var session: MomentVideoPlaybackSession
    private let moment: MomentItem
    private let isActive: Bool
    private let onFirstFrameReady: (() -> Void)?
    private let onOpenFullScreen: (() -> Void)?
    private let onDoubleTap: (() -> Void)?
    private let onSwipe: ((Int) -> Void)?
    @State private var poster: UIImage?
    @State private var loadFailed = false
    @State private var isLoading = true
    @State private var showLoadingIndicator = false
    @State private var delayedLoadingTask: Task<Void, Never>?
    @State private var retry = 0
    @State private var scrubTime: Double = 0
    @State private var isScrubbingGesture = false
    @State private var reportedReadyFor: UUID?
    @State private var controlsAreVisible = true
    @State private var hideControlsTask: Task<Void, Never>?

    public init(
        moment: MomentItem,
        session: MomentVideoPlaybackSession,
        isActive: Bool,
        onFirstFrameReady: (() -> Void)? = nil,
        onOpenFullScreen: (() -> Void)? = nil,
        onDoubleTap: (() -> Void)? = nil,
        onSwipe: ((Int) -> Void)? = nil
    ) {
        self.moment = moment
        self.session = session
        self.isActive = isActive
        self.onFirstFrameReady = onFirstFrameReady
        self.onOpenFullScreen = onOpenFullScreen
        self.onDoubleTap = onDoubleTap
        self.onSwipe = onSwipe
    }

    private var owner: String { "feed:\(moment.id.uuidString)" }
    private var readyToken: String { reportedReadyFor?.uuidString ?? String() }
    private var labelDuration: Double { session.duration > 0 ? session.duration : (moment.durationSeconds ?? 0) }
    private var hasPlaybackError: Bool {
        loadFailed || (session.momentId == moment.id && session.loadState == .failed)
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                posterLayer(size: geo.size)
                    .opacity(isActive && reportedReadyFor == moment.id && !hasPlaybackError ? 0 : 1)
                    .blur(radius: hasPlaybackError ? 9 : 0)
                    .overlay {
                        if hasPlaybackError { Color.black.opacity(0.38) }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: reportedReadyFor)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hasPlaybackError)

                if isActive, session.momentId == moment.id, let player = session.player, session.loadState != .failed {
                    MomentPlayerLayerView(player: player, gravity: .aspectFill) {
                        guard reportedReadyFor != moment.id else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { reportedReadyFor = moment.id }
                        onFirstFrameReady?()
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .opacity(reportedReadyFor == moment.id ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: reportedReadyFor)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture(count: 2)
                            .exclusively(before: SpatialTapGesture(count: 1))
                            .onEnded { result in
                                switch result {
                                case .first(_): onDoubleTap?()
                                case .second(let tap):
                                    if !controlsAreVisible && tap.location.y >= geo.size.height - 56 {
                                        controlsAreVisible = true
                                        scheduleControlsHide()
                                    } else {
                                        onOpenFullScreen?()
                                    }
                                @unknown default: break
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 36, coordinateSpace: .local)
                            .onEnded { value in
                                guard abs(value.translation.width) > abs(value.translation.height) * 1.2 else { return }
                                onSwipe?(value.translation.width < 0 ? 1 : -1)
                            }
                    )
                } else if !isActive, session.momentId == moment.id {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { onOpenFullScreen?() }
                } else if showLoadingIndicator, poster == nil {
                    ProgressView().tint(.white)
                }

                if hasPlaybackError {
                    VStack(spacing: 9) {
                        Image(systemName: "video.slash")
                            .font(.system(size: 40, weight: .regular))
                            .foregroundStyle(.white)
                        Text(env.syncEngine.isOnline ? "Chưa tải được video" : "Bạn đang ngoại tuyến")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Button {
                            UsTwoHaptics.light()
                            loadFailed = false
                            reportedReadyFor = nil
                            session.invalidate(momentId: moment.id)
                            retry &+= 1
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "arrow.clockwise")
                                Text(isLoading ? "Đang thử lại…" : "Thử lại")
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .background(UsTwoTheme.surface, in: Capsule())
                        }
                        .disabled(isLoading)
                        .accessibilityLabel("Thử tải lại video")
                    }
                    .multilineTextAlignment(.center)
                    .padding(16)
                }

                if !hasPlaybackError && controlsAreVisible,
                   session.momentId == moment.id, session.loadState == .ready,
                   reportedReadyFor == moment.id {
                    VStack(spacing: 0) {
                        HStack {
                            if labelDuration > 0 {
                                Label(formattedTime(labelDuration), systemImage: "video.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 30)
                                    .background(Color.black.opacity(0.55), in: Capsule())
                            }
                            Spacer()
                        }
                        .padding(12)

                        Spacer()

                        HStack(spacing: 7) {
                            Button {
                                UsTwoHaptics.light()
                                session.togglePlayback()
                            } label: {
                                Image(systemName: session.wantsPlayback ? "pause.fill" : "play.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(session.wantsPlayback ? "Tạm dừng video" : "Phát video")

                            Text(formattedTime(session.currentTime))
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .fixedSize()

                            Slider(
                                value: $scrubTime,
                                in: 0...max(session.duration, 0.1),
                                onEditingChanged: { editing in
                                    if editing {
                                        hideControlsTask?.cancel()
                                        isScrubbingGesture = true
                                        session.beginScrubbing()
                                    } else {
                                        session.endScrubbing(at: scrubTime)
                                        isScrubbingGesture = false
                                        scheduleControlsHide()
                                    }
                                }
                            )
                            .tint(.white)
                            .disabled(session.duration <= 0 || session.loadState != .ready)
                            .accessibilityLabel("Tua video")
                            .accessibilityValue("\(Int(scrubTime.rounded())) trên \(Int(max(session.duration, 0).rounded())) giây")
                            .accessibilityAdjustableAction { direction in
                                let step: Double = direction == .increment ? 1 : -1
                                session.seek(to: min(max(session.currentTime + step, 0), max(session.duration, 0)), resumePlayback: session.wantsPlayback)
                            }
                            .usTwoOnChange(of: scrubTime) { _, value in
                                guard isScrubbingGesture, session.duration > 0 else { return }
                                session.updateScrubbing(to: value)
                            }
                            .usTwoOnChange(of: session.currentTime) { _, value in
                                if !isScrubbingGesture { scrubTime = value }
                            }

                            Button {
                                UsTwoHaptics.light()
                                session.setMuted(!session.isMuted)
                            } label: {
                                Image(systemName: session.isMuted || !session.hasAudioTrack ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                            }
                            .disabled(!session.hasAudioTrack)
                            .accessibilityLabel(session.hasAudioTrack
                                ? (session.isMuted ? "Bật tiếng" : "Tắt tiếng")
                                : "Video không có âm thanh")
                        }
                        .padding(.horizontal, 6)
                        .background {
                            LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .top, endPoint: .bottom)
                                .padding(.top, -10)
                        }
                    }
                    .transition(.opacity.animation(.easeOut(duration: 0.16)))
                }

                if showLoadingIndicator || (session.momentId == moment.id &&
                    (session.loadState == .loading || session.isBuffering || (session.loadState == .ready && reportedReadyFor != moment.id))) {
                    ProgressView().tint(.white).padding(7)
                        .background(Color.black.opacity(0.38), in: Circle())
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .task(id: "\(moment.id.uuidString)-\(moment.mediaId.uuidString)-\(retry)") { await loadMedia() }
        .accessibilityAction(named: Text("Xem toàn màn hình")) { onOpenFullScreen?() }
        .task(id: "\(moment.id.uuidString)-\(moment.mediaId.uuidString)-\(retry)-\(session.loadState)-\(readyToken)-\(isActive)") {
            guard isActive, session.momentId == moment.id, session.loadState == .ready,
                  reportedReadyFor != moment.id else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, isActive, session.momentId == moment.id,
                  session.loadState == .ready, reportedReadyFor != moment.id else { return }
            loadFailed = true
            session.setSurfaceActive(false, owner: owner)
        }
        .onAppear {
            if session.momentId == moment.id {
                scrubTime = session.currentTime
            }
            if isActive && scenePhase == .active && session.momentId == moment.id {
                session.setSurfaceActive(true, owner: owner)
            }
            scheduleControlsHide()
        }
        .usTwoOnChange(of: isActive) { _, active in
            session.setSurfaceActive(active && scenePhase == .active, owner: owner)
            if active {
                if session.momentId != moment.id || session.loadState != .ready {
                    reportedReadyFor = nil
                }
                controlsAreVisible = true
                scheduleControlsHide()
            } else {
                hideControlsTask?.cancel()
            }
        }
        .usTwoOnChange(of: scenePhase) { _, phase in
            session.setSurfaceActive(isActive && phase == .active, owner: owner)
            if phase == .active && isActive { scheduleControlsHide() }
            else { hideControlsTask?.cancel() }
        }
        .usTwoOnChange(of: session.wantsPlayback) { _, wantsPlayback in
            if wantsPlayback { scheduleControlsHide() }
            else { controlsAreVisible = true; hideControlsTask?.cancel() }
        }
        .usTwoOnChange(of: session.loadState) { _, state in
            if state == .ready && isActive && session.wantsPlayback { scheduleControlsHide() }
        }
        .onDisappear {
            session.setSurfaceActive(false, owner: owner)
            hideControlsTask?.cancel()
        }
    }

    @ViewBuilder
    private func posterLayer(size: CGSize) -> some View {
        if let poster {
            Image(uiImage: poster).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
        } else {
            UsTwoTheme.surfaceElevated.frame(width: size.width, height: size.height)
        }
    }

    private func loadMedia() async {
        let expectedId = moment.id
        poster = nil
        isLoading = true
        showLoadingIndicator = false
        delayedLoadingTask?.cancel()
        delayedLoadingTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled && isLoading { showLoadingIndicator = true }
        }
        defer {
            delayedLoadingTask?.cancel()
            delayedLoadingTask = nil
            showLoadingIndicator = false
        }
        loadFailed = false
        let alreadyReady = session.momentId == expectedId && session.mediaId == moment.mediaId && session.loadState == .ready
        if !alreadyReady {
            reportedReadyFor = nil
        }
        session.setSurfaceActive(isActive && scenePhase == .active, owner: owner)

        var posterData = moment.localThumbnailData ?? env.mediaThumbnailCache[moment.mediaId]
        if posterData == nil { posterData = await env.loadMediaThumbnailData(mediaId: moment.mediaId) }
        guard !Task.isCancelled, expectedId == moment.id else { return }
        if let posterData {
            if CameraMediaProcessor.isMP4VideoData(posterData) {
                let data = await Task.detached(priority: .utility) {
                    CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: posterData, maxDimension: 420)
                }.value
                poster = data.flatMap(UIImage.init(data:))
            } else {
                poster = UIImage(data: posterData)
            }
        }

        if session.momentId == expectedId, session.mediaId == moment.mediaId, session.loadState == .ready {
            session.setSurfaceActive(isActive && scenePhase == .active, owner: owner)
            isLoading = false
            return
        }
        let fullData = await env.loadFullResolutionMomentMediaData(mediaId: moment.mediaId)
        guard !Task.isCancelled, expectedId == moment.id else { return }
        guard let fullData, CameraMediaProcessor.isMP4VideoData(fullData) else {
            if fullData != nil { env.purgeMomentMediaCache(mediaId: moment.mediaId) }
            isLoading = false
            loadFailed = true
            session.stop()
            return
        }
        do {
            try await session.prepare(momentId: expectedId, mediaId: moment.mediaId, videoData: fullData, durationSeconds: moment.durationSeconds)
            guard !Task.isCancelled, expectedId == moment.id, session.momentId == expectedId else { return }
            session.setSurfaceActive(isActive && scenePhase == .active, owner: owner)
        } catch {
            if !Task.isCancelled, expectedId == moment.id { loadFailed = true }
            isLoading = false
        }
        isLoading = false
    }

    private func formattedTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    private func scheduleControlsHide() {
        hideControlsTask?.cancel()
        guard session.wantsPlayback, isActive, scenePhase == .active, !isScrubbingGesture,
              !UIAccessibility.isVoiceOverRunning else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2_500))
            guard !Task.isCancelled, session.wantsPlayback, isActive,
                  scenePhase == .active, !isScrubbingGesture,
                  !UIAccessibility.isVoiceOverRunning else { return }
            controlsAreVisible = false
        }
    }
}

/// AVPlayerLayer surface whose ready callback means a decoded frame is actually displayable.
public struct MomentPlayerLayerView: UIViewRepresentable {
    public enum Gravity { case aspectFit, aspectFill }
    public let player: AVPlayer
    public let gravity: Gravity
    public let onReadyForDisplay: () -> Void

    public init(player: AVPlayer, gravity: Gravity = .aspectFit, onReadyForDisplay: @escaping () -> Void = {}) {
        self.player = player
        self.gravity = gravity
        self.onReadyForDisplay = onReadyForDisplay
    }

    public func makeUIView(context: Context) -> PlayerContainer {
        let view = PlayerContainer()
        view.onReady = onReadyForDisplay
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity == .aspectFill ? .resizeAspectFill : .resizeAspect
        view.ensureObservingReadiness()
        return view
    }

    public func updateUIView(_ uiView: PlayerContainer, context: Context) {
        let playerChanged = uiView.playerLayer.player !== player
        if playerChanged {
            uiView.ready = false
            uiView.playerLayer.player = player
        }
        let targetGravity: AVLayerVideoGravity = gravity == .aspectFill ? .resizeAspectFill : .resizeAspect
        if uiView.playerLayer.videoGravity != targetGravity {
            uiView.playerLayer.videoGravity = targetGravity
        }
        uiView.onReady = onReadyForDisplay
        if playerChanged {
            uiView.ensureObservingReadiness()
        }
        if !uiView.ready && uiView.playerLayer.isReadyForDisplay {
            uiView.ready = true
            DispatchQueue.main.async { [weak uiView] in
                guard let uiView, uiView.playerLayer.player === player,
                      uiView.playerLayer.isReadyForDisplay else { return }
                uiView.onReady?()
            }
        }
    }

    public static func dismantleUIView(_ uiView: PlayerContainer, coordinator: ()) {
        uiView.stopObserving()
        uiView.onReady = nil
        uiView.playerLayer.player = nil
    }

    public final class PlayerContainer: UIView {
        public override class var layerClass: AnyClass { AVPlayerLayer.self }
        public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        public var ready = false
        public var onReady: (() -> Void)?
        private var readiness: NSKeyValueObservation?

        func ensureObservingReadiness() {
            readiness?.invalidate()
            readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay, let self, !self.ready else { return }
                self.ready = true
                let expectedPlayer = layer.player
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.playerLayer.player === expectedPlayer,
                          self.playerLayer.isReadyForDisplay else { return }
                    self.onReady?()
                }
            }
        }

        func stopObserving() {
            readiness?.invalidate()
            readiness = nil
        }
    }
}
