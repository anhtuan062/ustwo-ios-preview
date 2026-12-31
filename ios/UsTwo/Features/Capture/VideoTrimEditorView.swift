import AVFoundation
import AVKit
import SwiftUI

/// C14B source-based video trimmer. The imported original stays untouched so
/// a later “Cắt lại” can choose a different interval from the same asset.
public struct VideoTrimEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    public let sourceURL: URL
    public let initialStartTime: Double?
    public let initialEndTime: Double?
    public let onComplete: (CameraMediaProcessor.ProcessedVideo, CameraMediaProcessor.VideoTrimSelection) -> Void
    private let preserveAspectRatio: Bool
    private let maxDurationSeconds: Double?
    private let initiallyMuted: Bool
    private let dismissOnComplete: Bool
    private let onCancel: (() -> Void)?
    private let dismissOnCancel: Bool

    @State private var sourceDuration = 0.0
    @State private var selection = CameraMediaProcessor.VideoTrimSelection(sourceDuration: 0)
    @State private var thumbnails: [UIImage] = []
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var playheadTime = 0.0
    @State private var isPreviewPlaying = false
    @State private var isMuted = false
    @State private var isScrubbingPreview = false
    @State private var wasPreviewPlayingBeforeScrub = false
    @State private var isExporting = false
    @State private var exportError: String?
    @State private var initialDragSelection: CameraMediaProcessor.VideoTrimSelection?
    @State private var dragStartTime = 0.0
    @State private var dragEndTime = 0.0
    @State private var lastLiveScrubUptime: TimeInterval = 0

    public init(
        sourceURL: URL,
        initialStartTime: Double? = nil,
        initialEndTime: Double? = nil,
        preserveAspectRatio: Bool = false,
        maxDurationSeconds: Double? = 15.0,
        initiallyMuted: Bool = false,
        dismissOnComplete: Bool = true,
        onCancel: (() -> Void)? = nil,
        dismissOnCancel: Bool = true,
        onComplete: @escaping (CameraMediaProcessor.ProcessedVideo, CameraMediaProcessor.VideoTrimSelection) -> Void
    ) {
        self.sourceURL = sourceURL
        self.initialStartTime = initialStartTime
        self.initialEndTime = initialEndTime
        self.preserveAspectRatio = preserveAspectRatio
        self.maxDurationSeconds = maxDurationSeconds
        self.initiallyMuted = initiallyMuted
        self.dismissOnComplete = dismissOnComplete
        self.onCancel = onCancel
        self.dismissOnCancel = dismissOnCancel
        self.onComplete = onComplete
        _isMuted = State(initialValue: initiallyMuted)
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 16)
                    .frame(height: 54)

                Spacer(minLength: 10)

                previewFrame
                    .frame(height: min(geometry.size.width * 0.78, geometry.size.height * 0.38))
                    .padding(.horizontal, 16)

                playbackControls
                    .padding(.horizontal, 18)
                    .padding(.top, 12)

                previewProgressTrack
                    .frame(height: 12)
                    .padding(.horizontal, 18)
                    .padding(.top, 18)

                filmstrip
                    .frame(height: 72)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                HStack {
                    Text(timeString(selection.startTime))
                    Spacer()
                    Text(timeString(selection.endTime))
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(UsTwoTheme.accent)
                .padding(.horizontal, 20)
                .padding(.top, 7)

                Text("Đã chọn \(timeString(selection.selectedDuration))")
                    .font(.body.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .padding(.top, 14)

                if let exportError {
                    Text(exportError)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                }

                Spacer(minLength: 12)

                UsTwoPrimaryButton("Tiếp tục →", isLoading: isExporting, action: exportSelection)
                    .disabled(isExporting || sourceDuration < 0.2 || selection.selectedDuration < 0.2)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(UsTwoTheme.background.ignoresSafeArea())
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await loadSource() }
        .usTwoOnChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            player?.pause()
            isPreviewPlaying = false
        }
        .onDisappear { releasePlayer() }
        .preferredColorScheme(.light)
    }

    private var header: some View {
        ZStack {
            Text("Chọn đoạn video")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(UsTwoTheme.textPrimary)
            HStack {
                Button {
                    UsTwoHaptics.light()
                    if let onCancel {
                        onCancel()
                        if dismissOnCancel { dismiss() }
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(isExporting)
                .accessibilityLabel("Quay lại")
                Spacer()
            }
        }
    }

    private var previewFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.black)
            if let player {
                MomentPlayerLayerView(player: player, gravity: preserveAspectRatio ? .aspectFit : .aspectFill)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                ProgressView().tint(.white)
            }
        }
        .modifier(TrimPreviewAspectModifier(isSquare: !preserveAspectRatio))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var playbackControls: some View {
        HStack(spacing: 10) {
            Button {
                guard let player else { return }
                if isPreviewPlaying {
                    player.pause()
                    isPreviewPlaying = false
                } else {
                    if playheadTime < selection.startTime || playheadTime >= selection.endTime {
                        seekPreview(to: selection.startTime)
                    }
                    if !isMuted {
                        let audioSession = AVAudioSession.sharedInstance()
                        try? audioSession.setCategory(.playback, mode: .moviePlayback)
                        try? audioSession.setActive(true)
                    }
                    player.isMuted = isMuted
                    player.play()
                    isPreviewPlaying = true
                }
            } label: {
                Image(systemName: isPreviewPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isPreviewPlaying ? "Tạm dừng xem thử" : "Phát xem thử")

            Text("\(timeString(playheadTime)) / \(timeString(sourceDuration))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(UsTwoTheme.textPrimary)
                .fixedSize()

            Button {
                isMuted.toggle()
                player?.isMuted = isMuted
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isMuted ? "Bật tiếng xem thử" : "Tắt tiếng xem thử")
        }
        .frame(maxWidth: .infinity)
    }

    private var previewProgressTrack: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let range = max(selection.endTime - selection.startTime, 0.01)
            let progress = min(max((playheadTime - selection.startTime) / range, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(UsTwoTheme.divider)
                Capsule()
                    .fill(UsTwoTheme.accent)
                    .frame(width: max(4, width * progress))
                Circle()
                    .fill(UsTwoTheme.surface)
                    .overlay(Circle().stroke(UsTwoTheme.accent, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .offset(x: min(max(0, width * progress - 7), max(0, width - 14)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard range > 0 else { return }
                        if !isScrubbingPreview { beginPreviewScrub() }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        playheadTime = selection.startTime + ratio * range
                        let now = ProcessInfo.processInfo.systemUptime
                        if now - lastLiveScrubUptime >= 0.08 {
                            lastLiveScrubUptime = now
                            player?.seek(
                                to: CMTime(seconds: playheadTime, preferredTimescale: 600),
                                toleranceBefore: CMTime(seconds: 0.12, preferredTimescale: 600),
                                toleranceAfter: CMTime(seconds: 0.12, preferredTimescale: 600)
                            )
                        }
                    }
                    .onEnded { value in
                        let ratio = min(max(value.location.x / width, 0), 1)
                        playheadTime = selection.startTime + ratio * range
                        finishPreviewScrub()
                    }
            )
            .accessibilityLabel("Vị trí phát trong đoạn video đã chọn")
            .accessibilityValue("\(timeString(playheadTime)) trên \(timeString(selection.endTime))")
        }
    }

    private var filmstrip: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(sourceDuration, 0.01)
            let startX = width * selection.startTime / total
            let endX = width * selection.endTime / total
            let selectedWidth = max(24, endX - startX)

            ZStack(alignment: .leading) {
                HStack(spacing: 1) {
                    if thumbnails.isEmpty {
                        ForEach(0..<10, id: \.self) { _ in
                            UsTwoTheme.surfaceElevated
                        }
                    } else {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: width / CGFloat(thumbnails.count), height: 72)
                                .clipped()
                        }
                    }
                }
                .frame(width: width, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Rectangle()
                    .fill(.black.opacity(0.38))
                    .frame(width: startX, height: 72)
                Rectangle()
                    .fill(.black.opacity(0.38))
                    .frame(width: max(0, width - endX), height: 72)
                    .offset(x: endX)

                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(UsTwoTheme.accent, lineWidth: 2.5)
                    .frame(width: selectedWidth, height: 72)
                    .offset(x: startX)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 3, coordinateSpace: .named("videoTrimTrack"))
                            .onChanged { value in
                                if initialDragSelection == nil {
                                    initialDragSelection = selection
                                    beginSelectionDrag()
                                }
                                var moved = initialDragSelection ?? selection
                                moved.move(by: value.translation.width / width * sourceDuration)
                                selection = moved
                                scrubPreviewLive(to: moved.startTime)
                            }
                            .onEnded { _ in
                                initialDragSelection = nil
                                finishSelectionDrag()
                            }
                    )
                    .accessibilityLabel("Di chuyển đoạn đã chọn")

                trimHandle
                    .offset(x: min(max(0, startX - 22), max(0, width - 44)))
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("videoTrimTrack"))
                            .onChanged { value in
                                if initialDragSelection == nil {
                                    initialDragSelection = selection
                                    dragStartTime = selection.startTime
                                    beginSelectionDrag()
                                }
                                var changed = selection
                                changed.setStart(dragStartTime + value.translation.width / width * sourceDuration)
                                selection = changed
                                scrubPreviewLive(to: changed.startTime)
                            }
                            .onEnded { _ in
                                initialDragSelection = nil
                                finishSelectionDrag()
                            }
                    )
                    .accessibilityLabel("Điểm bắt đầu")

                trimHandle
                    .offset(x: min(max(0, endX - 22), max(0, width - 44)))
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("videoTrimTrack"))
                            .onChanged { value in
                                if initialDragSelection == nil {
                                    initialDragSelection = selection
                                    dragEndTime = selection.endTime
                                    beginSelectionDrag()
                                }
                                var changed = selection
                                changed.setEnd(dragEndTime + value.translation.width / width * sourceDuration)
                                selection = changed
                                scrubPreviewLive(to: changed.endTime)
                            }
                            .onEnded { _ in
                                initialDragSelection = nil
                                finishSelectionDrag()
                            }
                    )
                    .accessibilityLabel("Điểm kết thúc")
            }
            .coordinateSpace(name: "videoTrimTrack")
            .frame(width: width, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var trimHandle: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(UsTwoTheme.accent)
            .frame(width: 18, height: 72)
            .overlay {
                HStack(spacing: 3) {
                    Capsule().fill(.white.opacity(0.95)).frame(width: 2, height: 18)
                    Capsule().fill(.white.opacity(0.95)).frame(width: 2, height: 18)
                }
            }
            .frame(width: 44, height: 72)
            .contentShape(Rectangle())
    }

    private func loadSource() async {
        guard let duration = await CameraMediaProcessor.videoDurationSeconds(inputURL: sourceURL) else {
            exportError = "Không đọc được thời lượng video. Hãy chọn video khác."
            return
        }
        sourceDuration = duration
        let effectiveMax = maxDurationSeconds ?? max(duration, 0.2)
        selection = CameraMediaProcessor.VideoTrimSelection(
            sourceDuration: duration,
            startTime: initialStartTime ?? 0,
            endTime: initialEndTime ?? min(duration, effectiveMax),
            maximumDuration: effectiveMax
        )
        playheadTime = selection.startTime
        let asset = AVURLAsset(url: sourceURL)
        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        newPlayer.isMuted = isMuted
        player = newPlayer
        await newPlayer.seek(to: CMTime(seconds: selection.startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.15, preferredTimescale: 600),
            queue: .main
        ) { time in
            guard time.seconds.isFinite else { return }
            Task { @MainActor in
                guard !isScrubbingPreview else { return }
                if time.seconds >= selection.endTime {
                    newPlayer.pause()
                    isPreviewPlaying = false
                    seekPreview(to: selection.startTime)
                } else {
                    playheadTime = max(selection.startTime, time.seconds)
                }
            }
        }
        let frames = await CameraMediaProcessor.videoTimelineThumbnails(inputURL: sourceURL)
        guard !Task.isCancelled else { return }
        thumbnails = frames.compactMap(UIImage.init(data:))
    }

    private func scrubPreviewLive(to seconds: Double) {
        let clamped = min(max(0, seconds), max(sourceDuration, 0))
        playheadTime = clamped
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastLiveScrubUptime >= 0.08 else { return }
        lastLiveScrubUptime = now
        player?.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: CMTime(seconds: 0.1, preferredTimescale: 600),
            toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600)
        )
    }

    private func seekPreview(to seconds: Double, completion: (() -> Void)? = nil) {
        let target = min(max(selection.startTime, seconds), max(selection.startTime, selection.endTime - 0.02))
        playheadTime = target
        guard let player else { completion?(); return }
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: CMTime(seconds: 0.04, preferredTimescale: 600),
            toleranceAfter: CMTime(seconds: 0.04, preferredTimescale: 600)
        ) { _ in
            Task { @MainActor in completion?() }
        }
    }

    private func beginPreviewScrub() {
        wasPreviewPlayingBeforeScrub = isPreviewPlaying
        isScrubbingPreview = true
        player?.pause()
        isPreviewPlaying = false
    }

    private func finishPreviewScrub() {
        isScrubbingPreview = false
        let shouldResume = wasPreviewPlayingBeforeScrub
        seekPreview(to: playheadTime) {
            guard shouldResume, let player else { return }
            player.isMuted = isMuted
            player.play()
            isPreviewPlaying = true
        }
        wasPreviewPlayingBeforeScrub = false
    }

    private func beginSelectionDrag() {
        wasPreviewPlayingBeforeScrub = isPreviewPlaying
        isScrubbingPreview = true
        player?.pause()
        isPreviewPlaying = false
    }

    private func finishSelectionDrag() {
        isScrubbingPreview = false
        let shouldResume = wasPreviewPlayingBeforeScrub
        seekPreview(to: selection.startTime) {
            guard shouldResume, let player else { return }
            player.isMuted = isMuted
            player.play()
            isPreviewPlaying = true
        }
        wasPreviewPlayingBeforeScrub = false
    }

    private func exportSelection() {
        guard !isExporting, selection.selectedDuration >= 0.2 else { return }
        isExporting = true
        exportError = nil
        player?.pause()
        isPreviewPlaying = false
        let range = CMTimeRange(
            start: CMTime(seconds: selection.startTime, preferredTimescale: 600),
            duration: CMTime(seconds: selection.selectedDuration, preferredTimescale: 600)
        )
        Task {
            guard let processed = await CameraMediaProcessor.processVideo(
                inputURL: sourceURL,
                selectedTimeRange: range,
                maxDurationSeconds: maxDurationSeconds,
                preserveAspectRatio: preserveAspectRatio
            ) else {
                exportError = "Không thể xuất đoạn video đã chọn. Hãy thử đoạn ngắn hơn."
                isExporting = false
                return
            }
            onComplete(processed, selection)
            if dismissOnComplete { dismiss() }
        }
    }

    private func releasePlayer() {
        player?.pause()
        if let player, let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player = nil
    }

    private func timeString(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "00:00" }
        let seconds = Int(value.rounded(.down))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct TrimPreviewAspectModifier: ViewModifier {
    let isSquare: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isSquare {
            content.aspectRatio(1, contentMode: .fit)
        } else {
            content
        }
    }
}
