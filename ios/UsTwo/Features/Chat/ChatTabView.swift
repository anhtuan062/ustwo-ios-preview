import AVFoundation
import AVKit
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ChatPickedVideoTransferable: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_pick_\(UUID().uuidString.lowercased()).mov")
            try FileManager.default.copyItem(at: received.file, to: copyURL)
            do {
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copyURL.path)
            } catch {
                try? FileManager.default.removeItem(at: copyURL)
                throw error
            }
            return Self(url: copyURL)
        }
    }
}

private struct ChatPickedPhotoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .image) { photo in
            SentTransferredFile(photo.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "image" : received.file.pathExtension
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_photo_\(UUID().uuidString.lowercased()).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copyURL)
            do {
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copyURL.path)
            } catch {
                try? FileManager.default.removeItem(at: copyURL)
                throw error
            }
            return Self(url: copyURL)
        }
    }
}

private struct ChatMediaVideoPreview: View {
    let url: URL
    let startTime: Double
    let endTime: Double
    let externalScrubTime: Double?
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var aspectRatio: CGFloat = 16.0 / 9.0
    @State private var sourceDuration = 0.0
    @State private var rangeStart = 0.0
    @State private var rangeEnd = 0.2
    @State private var currentTime = 0.0
    @State private var isMuted = true
    @State private var isPlaying = false
    @State private var isSeeking = false
    @State private var resumesAfterSeek = false
    @State private var lastLiveSeekUptime: TimeInterval = 0

    var body: some View {
        ZStack {
            if let player {
                ChatVideoPlayerLayer(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                UsTwoTheme.surfaceElevated
                    .overlay { ProgressView().tint(UsTwoTheme.accent) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        isMuted.toggle()
                        if !isMuted {
                            let audioSession = AVAudioSession.sharedInstance()
                            try? audioSession.setCategory(.playback, mode: .moviePlayback)
                            try? audioSession.setActive(true)
                        }
                        player?.isMuted = isMuted
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.black.opacity(0.46), in: Circle())
                    }
                    .accessibilityLabel(isMuted ? "Bật tiếng xem trước" : "Tắt tiếng xem trước")
                    .disabled(player == nil)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Button(action: togglePreviewPlayback) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                    }
                    .accessibilityLabel(isPlaying ? "Tạm dừng video xem trước" : "Phát video xem trước")
                    .disabled(player == nil)

                    Slider(value: $currentTime, in: sliderRange, onEditingChanged: seekEditingChanged)
                        .tint(UsTwoTheme.accent)
                        .accessibilityLabel("Vị trí phát video")
                        .accessibilityValue("\(mediaTime(max(0, currentTime - rangeStart))) / \(mediaTime(rangeEnd - rangeStart))")
                        .disabled(player == nil)

                    Text(mediaTime(max(0, currentTime - rangeStart)) + " / " + mediaTime(rangeEnd - rangeStart))
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.white)
                        .fixedSize()
                }
                .padding(.horizontal, 8)
                .background(.black.opacity(0.58), in: Capsule())
            }
            .padding(10)
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: 340)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: url.path) {
            if let player {
                player.pause()
                if let timeObserver { player.removeTimeObserver(timeObserver) }
            }
            timeObserver = nil
            let asset = AVURLAsset(url: url)
            let tracks = try? await asset.loadTracks(withMediaType: .video)
            if let track = tracks?.first,
               let size = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let bounds = CGRect(origin: .zero, size: size).applying(transform).standardized
                if bounds.width > 0, bounds.height > 0 { aspectRatio = bounds.width / bounds.height }
            }
            guard !Task.isCancelled else { return }
            let item = AVPlayerItem(asset: asset)
            let loadedDuration = (try? await asset.load(.duration))?.seconds ?? endTime
            let assetDuration = loadedDuration.isFinite && loadedDuration > 0 ? loadedDuration : max(0.2, endTime)
            let validStart = startTime.isFinite ? min(max(0, startTime), max(0, assetDuration - 0.05)) : 0
            let validEnd = endTime.isFinite ? min(max(validStart + 0.05, endTime), assetDuration) : assetDuration
            item.forwardPlaybackEndTime = CMTime(seconds: validEnd, preferredTimescale: 600)
            let next = AVPlayer(playerItem: item)
            next.isMuted = isMuted
            next.pause()
            await next.seek(to: CMTime(seconds: validStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            let observer = next.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
                queue: .main
            ) { time in
                let seconds = time.seconds
                guard seconds.isFinite else { return }
                Task { @MainActor in
                    guard !isSeeking else { return }
                    if seconds < rangeStart - 0.04 {
                        next.seek(to: CMTime(seconds: rangeStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    } else if seconds >= rangeEnd {
                        next.pause()
                        next.seek(to: CMTime(seconds: rangeStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                        currentTime = rangeStart
                        isPlaying = false
                    } else {
                        currentTime = min(max(seconds, rangeStart), rangeEnd)
                        isPlaying = next.rate > 0
                    }
                }
            }
            timeObserver = observer
            rangeStart = validStart
            rangeEnd = validEnd
            sourceDuration = assetDuration
            currentTime = validStart
            isPlaying = false
            player = next
        }
        .onChange(of: startTime) { _, _ in updatePlaybackRange() }
        .onChange(of: endTime) { _, _ in updatePlaybackRange() }
        .onChange(of: currentTime) { _, value in
            guard isSeeking, let player else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastLiveSeekUptime >= 0.06 else { return }
            lastLiveSeekUptime = now
            let target = min(max(value, rangeStart), rangeEnd)
            player.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 0.08, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 0.08, preferredTimescale: 600)
            )
        }
        .onChange(of: externalScrubTime) { oldTarget, target in
            guard let player else { return }
            guard let target, target.isFinite else {
                if let finalTarget = oldTarget, finalTarget.isFinite {
                    let clamped = min(max(finalTarget, 0), max(sourceDuration, rangeEnd))
                    currentTime = min(max(clamped, rangeStart), rangeEnd)
                    player.seek(
                        to: CMTime(seconds: clamped, preferredTimescale: 600),
                        toleranceBefore: .zero,
                        toleranceAfter: .zero
                    )
                }
                return
            }
            if isPlaying {
                player.pause()
                isPlaying = false
            }
            let clamped = min(max(target, 0), max(sourceDuration, rangeEnd))
            currentTime = min(max(clamped, rangeStart), rangeEnd)
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastLiveSeekUptime >= 0.05 else { return }
            lastLiveSeekUptime = now
            player.seek(
                to: CMTime(seconds: clamped, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 0.08, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 0.08, preferredTimescale: 600)
            )
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                player?.pause()
                isPlaying = false
                return
            }
        }
        .onDisappear {
            if let player {
                player.pause()
                if let timeObserver { player.removeTimeObserver(timeObserver) }
            }
            timeObserver = nil
            player = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Xem trước video trong đoạn đã chọn")
    }

    private var sliderRange: ClosedRange<Double> {
        let start = max(0, rangeStart.isFinite ? rangeStart : 0)
        return start...max(start + 0.05, rangeEnd.isFinite ? rangeEnd : start + 0.2)
    }

    private func togglePreviewPlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            return
        }
        if currentTime >= rangeEnd - 0.1 {
            currentTime = rangeStart
            player.seek(to: CMTime(seconds: rangeStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if !isMuted {
            let audioSession = AVAudioSession.sharedInstance()
            try? audioSession.setCategory(.playback, mode: .moviePlayback)
            try? audioSession.setActive(true)
        }
        player.isMuted = isMuted
        player.play()
        isPlaying = true
    }

    private func updatePlaybackRange() {
        guard sourceDuration.isFinite, sourceDuration > 0 else { return }
        let validStart = startTime.isFinite ? min(max(0, startTime), max(0, sourceDuration - 0.05)) : 0
        let validEnd = endTime.isFinite ? min(max(validStart + 0.05, endTime), sourceDuration) : sourceDuration
        rangeStart = validStart
        rangeEnd = validEnd
        player?.currentItem?.forwardPlaybackEndTime = CMTime(seconds: validEnd, preferredTimescale: 600)
        if currentTime < validStart || currentTime > validEnd {
            currentTime = validStart
            player?.pause()
            player?.seek(to: CMTime(seconds: validStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            isPlaying = false
        }
    }

    private func seekEditingChanged(_ isEditing: Bool) {
        guard let player else { return }
        if isEditing {
            isSeeking = true
            resumesAfterSeek = isPlaying
            player.pause()
            isPlaying = false
        } else {
            let target = min(max(currentTime, rangeStart), rangeEnd)
            Task {
                await player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                currentTime = target
                isSeeking = false
                if resumesAfterSeek {
                    player.isMuted = isMuted
                    player.play()
                    isPlaying = true
                }
                resumesAfterSeek = false
            }
        }
    }

    private func mediaTime(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct ChatVideoPlayerLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        uiView.playerLayer.player = player
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: ()) {
        uiView.playerLayer.player = nil
    }

    final class PlayerLayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

private struct ChatVideoTimelineControl: View {
    let sourceURL: URL
    let duration: Double
    @Binding var startTime: Double
    @Binding var endTime: Double
    @Binding var wasEdited: Bool
    let onScrubFrame: (Double) -> Void
    let onScrubEnded: () -> Void
    let onSelectionChanged: () -> Void
    @State private var thumbnails: [UIImage] = []
    @State private var dragBaseStart: Double?
    @State private var dragBaseEnd: Double?

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                let validDuration = max(duration, 0.2)
                let left = CGFloat(min(max(startTime / validDuration, 0), 1)) * width
                let right = CGFloat(min(max(endTime / validDuration, 0), 1)) * width
                let selectionWidth = max(24, right - left)
                let frameWidth = max(1, (width - CGFloat(max(0, thumbnails.count - 1))) / CGFloat(max(1, thumbnails.count)))

                ZStack(alignment: .leading) {
                    HStack(spacing: 1) {
                        if thumbnails.isEmpty {
                            UsTwoTheme.surfaceElevated
                        } else {
                            ForEach(Array(thumbnails.enumerated()), id: \.offset) { entry in
                                Image(uiImage: entry.element)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: frameWidth, height: 66)
                                    .clipped()
                            }
                        }
                    }
                    .frame(width: width, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    // Dimmed outside regions
                    Rectangle()
                        .fill(Color.black.opacity(0.42))
                        .frame(width: max(0, left), height: 66)
                    Rectangle()
                        .fill(Color.black.opacity(0.42))
                        .frame(width: max(0, width - right), height: 66)
                        .offset(x: right)

                    // Draggable middle selected window (slide entire trim window smoothly like Moments)
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(UsTwoTheme.accent, lineWidth: 2.5)
                        .frame(width: selectionWidth, height: 66)
                        .offset(x: min(left, max(0, width - selectionWidth)))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 3, coordinateSpace: .named("chatTrimTrack"))
                                .onChanged { value in
                                    guard duration.isFinite, duration >= 0.2 else { return }
                                    if dragBaseStart == nil {
                                        dragBaseStart = startTime
                                        dragBaseEnd = endTime
                                    }
                                    let baseS = dragBaseStart ?? startTime
                                    let baseE = dragBaseEnd ?? endTime
                                    let length = max(0.2, baseE - baseS)
                                    let delta = Double(value.translation.width / width) * duration
                                    let movedStart = min(max(0, baseS + delta), max(0, duration - length))
                                    startTime = movedStart
                                    endTime = movedStart + length
                                    onScrubFrame(movedStart)
                                }
                                .onEnded { _ in
                                    let changed = abs(startTime - (dragBaseStart ?? startTime)) > 0.02
                                        || abs(endTime - (dragBaseEnd ?? endTime)) > 0.02
                                    dragBaseStart = nil
                                    dragBaseEnd = nil
                                    wasEdited = abs(startTime) > 0.02 || abs(endTime - duration) > 0.02
                                    onScrubEnded()
                                    if changed { onSelectionChanged() }
                                }
                        )
                        .accessibilityLabel("Di chuyển đoạn video đã chọn")

                    // Dedicated 44pt left trim handle
                    chatTrimHandle
                        .offset(x: min(max(0, left - 22), max(0, width - 44)))
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("chatTrimTrack"))
                                .onChanged { value in
                                    guard duration.isFinite, duration >= 0.2 else { return }
                                    if dragBaseStart == nil {
                                        dragBaseStart = startTime
                                        dragBaseEnd = endTime
                                    }
                                    let baseS = dragBaseStart ?? startTime
                                    let delta = Double(value.translation.width / width) * duration
                                    let nextStart = min(max(0, baseS + delta), max(0, endTime - 0.2))
                                    startTime = nextStart
                                    onScrubFrame(nextStart)
                                }
                                .onEnded { _ in
                                    let changed = abs(startTime - (dragBaseStart ?? startTime)) > 0.02
                                    dragBaseStart = nil
                                    dragBaseEnd = nil
                                    wasEdited = abs(startTime) > 0.02 || abs(endTime - duration) > 0.02
                                    onScrubEnded()
                                    if changed { onSelectionChanged() }
                                }
                        )
                        .accessibilityLabel("Điểm bắt đầu đoạn cắt")

                    // Dedicated 44pt right trim handle
                    chatTrimHandle
                        .offset(x: min(max(0, right - 22), max(0, width - 44)))
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("chatTrimTrack"))
                                .onChanged { value in
                                    guard duration.isFinite, duration >= 0.2 else { return }
                                    if dragBaseEnd == nil {
                                        dragBaseStart = startTime
                                        dragBaseEnd = endTime
                                    }
                                    let baseE = dragBaseEnd ?? endTime
                                    let delta = Double(value.translation.width / width) * duration
                                    let nextEnd = min(max(startTime + 0.2, baseE + delta), duration)
                                    endTime = nextEnd
                                    onScrubFrame(nextEnd)
                                }
                                .onEnded { _ in
                                    let changed = abs(endTime - (dragBaseEnd ?? endTime)) > 0.02
                                    dragBaseStart = nil
                                    dragBaseEnd = nil
                                    wasEdited = abs(startTime) > 0.02 || abs(endTime - duration) > 0.02
                                    onScrubEnded()
                                    if changed { onSelectionChanged() }
                                }
                        )
                        .accessibilityLabel("Điểm kết thúc đoạn cắt")
                }
                .coordinateSpace(name: "chatTrimTrack")
                .frame(width: width, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .frame(height: 66)
            .accessibilityElement(children: .contain)

            HStack {
                Text(timeString(startTime))
                    .foregroundStyle(UsTwoTheme.accent)
                Spacer()
                Text("Đã chọn \(timeString(max(0, endTime - startTime))) / \(timeString(duration))")
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Spacer()
                Text(timeString(endTime))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
        }
        .task(id: sourceURL) {
            let data = await CameraMediaProcessor.videoTimelineThumbnails(inputURL: sourceURL, count: 10, maximumDimension: 240)
            guard !Task.isCancelled else { return }
            thumbnails = data.compactMap { UIImage(data: $0) }
        }
    }

    private var chatTrimHandle: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(UsTwoTheme.accent)
            .frame(width: 18, height: 66)
            .overlay {
                HStack(spacing: 3) {
                    Capsule().fill(.white.opacity(0.95)).frame(width: 2, height: 18)
                    Capsule().fill(.white.opacity(0.95)).frame(width: 2, height: 18)
                }
            }
            .frame(width: 44, height: 66)
            .contentShape(Rectangle())
    }

    private func timeString(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        return String(format: "%d:%02d", safe / 60, safe % 60)
    }
}

private struct ChatCaptionEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var editor: UITextView?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textColor = UIColor(red: 38 / 255, green: 27 / 255, blue: 25 / 255, alpha: 1)
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = true
        view.accessibilityLabel = "Lời nhắn cho media"
        view.inputAccessoryView = UsTwoKeyboard.makeDismissAccessoryToolbar(label: "Ẩn")
        view.delegate = context.coordinator
        view.text = text
        DispatchQueue.main.async { editor = view }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.text != text else { return }
        let previousSelection = view.selectedRange
        view.text = text
        let validLocation = min(previousSelection.location, (text as NSString).length)
        let validLength = min(previousSelection.length, (text as NSString).length - validLocation)
        view.selectedRange = NSRange(location: validLocation, length: validLength)
    }

    static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {
        if coordinator.parent.editor === view { coordinator.parent.editor = nil }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ChatCaptionEditor
        init(_ parent: ChatCaptionEditor) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
    }
}

private struct ChatStickerArtwork: View {
    let sticker: ChatStickerDescriptor
    let size: CGFloat

    var body: some View {
        Group {
            if UIImage(named: sticker.assetName) != nil {
                Image(sticker.assetName)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Nhãn dán không khả dụng")
                    .font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .padding(6)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UIImage(named: sticker.assetName) == nil ? "Nhãn dán không khả dụng" : sticker.title)
    }
}

private struct ChatStickerGridCell: View {
    let sticker: ChatStickerDescriptor
    let column: Int
    let onSend: () -> Void
    let onPreview: () -> Void
    let onPreviewEnded: () -> Void

    @State private var longPressRecognized = false

    var body: some View {
        Button {
            guard !longPressRecognized else {
                longPressRecognized = false
                return
            }
            onSend()
        } label: {
            VStack(spacing: 3) {
                ChatStickerArtwork(sticker: sticker, size: 72)
                Text(sticker.title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChatStickerPressStyle())
        .frame(minHeight: 44)
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.4, maximumDistance: 80)
                .onEnded { _ in
                    longPressRecognized = true
                    onPreview()
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onEnded { _ in
                    onPreviewEnded()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        longPressRecognized = false
                    }
                }
        )
        .accessibilityLabel("Gửi nhãn dán \(sticker.title)")
        .accessibilityAction(named: Text("Xem trước")) {
            onPreview()
        }
        .accessibilityAction(named: Text("Đóng xem trước")) {
            onPreviewEnded()
        }
        .accessibilityValue("Cột \(column + 1) trên 3")
    }
}

private struct ChatStickerPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

private enum ChatVoiceAlert: String, Identifiable {
    case microphonePermission
    case recorderFailure
    var id: String { rawValue }
}

private enum ChatMediaSelectionError: LocalizedError {
    case unavailable
    case invalidPhoto
    case invalidVideo

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Tệp media không còn khả dụng."
        case .invalidPhoto: return "Không thể đọc ảnh đã chọn."
        case .invalidVideo: return "Video không có track hình hợp lệ."
        }
    }
}

/// Tab 4: Chat — UsTwo V6 1-1 Messaging (mockups/04-Chat.png & Section 5.3, U16–U20, V6-13, V6-15)
/// - Fixed top header: real partner avatar, serif name, search & "..." menu (zero Back button, zero fake online dot).
/// - Warm paper canvas (#FCF8F3), beige incoming (#F2E7DC) & wine-burgundy outgoing (#8B1125) grouped bubbles with last-in-group tail.
/// - Unified photo+caption bubble, seamlessly attached blush quote card above reply bubble (tap jumps to original!),
///   espresso circular play button + waveform voice bubble + duration, honest "Đã xem" receipt.
/// - Composer: camera/photo tools, sticker picker, white message field and quick send controls.
public struct ChatTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draftText = ""
    @State private var searchText = ""
    @State private var showSearch = false
    @State private var searchMatchIndex = 0
    @State private var highlightedMessageId: UUID?
    @State private var pinnedBannerIndex = 0
    @State private var scrollTargetId: UUID?
    @State private var actionOverlayMessage: ChatMessageItem?
    @State private var showStickerBar = false
    @State private var previewingSticker: ChatStickerDescriptor?
    @State private var previewStickerColumn = 1
    @State private var showChatInfoSheet = false
    @State private var pendingChatInfoLightboxData: Data?
    @State private var showChatCamera = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pendingSelectedPhoto: PhotosPickerItem?
#if USTWO_PREVIEW
    @State private var showPreviewMediaPicker = false
#endif
    @State private var chatMediaPreparationError: String?
    @State private var selectedChatMediaRequestId = UUID()
    @State private var pendingPhotoData: Data?
    @State private var originalPendingPhotoData: Data?
    @State private var showChatPhotoCropper = false
    @State private var chatPhotoWasCropped = false
    @State private var pendingVideoURL: URL?
    @State private var pendingVideoData: Data?
    @State private var chatVideoSourceURL: URL?
    @State private var chatVideoSourceDuration = 0.0
    @State private var chatVideoTrimStart = 0.0
    @State private var chatVideoTrimEnd = 0.0
    @State private var chatVideoDefaultTrimEnd = 0.0
    @State private var chatVideoTrimWasEdited = false
    @State private var chatVideoScrubPreviewTime: Double?
    @State private var showChatVideoTrim = false
    @State private var pendingPhotoCaption = ""
    @State private var isSendingPhoto = false
    @State private var isProcessingChatVideo = false
    @State private var showDiscardChatMediaConfirmation = false
    @State private var showChatCaptionEmojiPicker = false
    @State private var chatCaptionEditor: UITextView?

    @State private var expandedTimestampMessageId: UUID?
    @State private var showExpandedComposerActions = false
    @State private var doubleTapHeartMessageId: UUID?

    @State private var fullScreenImageData: Data?
    @State private var chatErrorMessage: String?
    @State private var retryingClientIds: Set<String> = []

    @State private var isNearBottom = true
    @State private var hasUnreadBelow = false
    @State private var lastMarkedReadCoupleId: UUID?
    @State private var lastMarkedReadUserId: UUID?
    @State private var lastMarkedReadSeq: Int64 = 0
    @State private var hasScrolledInitially = false
    @State private var scrollToBottomTrigger = 0
    @State private var pendingBottomScrollTask: Task<Void, Never>?
    @State private var isSendingVoice = false
    @State private var activeVoiceRequestId: UUID?
    @State private var copyToastText: String?
    @State private var voiceAlert: ChatVoiceAlert?
    @State private var showDiscardVoiceConfirmation = false
    @State private var showRerecordConfirmation = false
    @FocusState private var isComposerFocused: Bool
    @FocusState private var isSearchFocused: Bool

    private func showTransientToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            copyToastText = text
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            if copyToastText == text {
                withAnimation(.easeIn(duration: 0.2)) {
                    copyToastText = nil
                }
            }
        }
    }

    private func dismissChatKeyboard() {
        isComposerFocused = false
        isSearchFocused = false
        UsTwoKeyboard.dismiss()
    }

    private let builtInStickers = ChatStickerCatalog.all

    private let quickReactionEmojis = ["❤️", "🥰", "😂", "😮", "😢", "👍"]

    private var activePinnedMessages: [ChatMessageItem] {
        env.messages.filter { $0.isPinned && $0.recalledAt == nil }
    }

    private var searchMatchIds: [UUID] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return env.messages.compactMap { msg in
            guard msg.recalledAt == nil else { return nil }
            let body = MomentReplyPayload.displayText(from: msg.body) ?? ""
            return body.localizedCaseInsensitiveContains(query) ? msg.id : nil
        }
    }

    private var displayedMessages: [ChatMessageItem] {
        env.messages
    }

    private var lastOutgoingId: UUID? {
        displayedMessages.last(where: { $0.senderId == env.activeUserId })?.id
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    // V6 Fixed Top Conversation Header (04-Chat.png)
                    v6ChatHeader
                        .background(UsTwoTheme.background)
                        .zIndex(2)
                    Divider().overlay(UsTwoTheme.divider)
                        .zIndex(2)

                    if !env.syncEngine.isOnline {
                        OfflineStatusBanner(
                            lastSyncedAt: env.syncEngine.lastSyncedAt,
                            pendingCount: env.syncEngine.pendingOutboxCount
                        ) {
                            Task {
                                await env.syncEngine.flushAllPending(activeSenderId: env.activeUserId)
                                await env.refreshDelta()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                    }

                    if showSearch {
                        searchBar
                    } else if !activePinnedMessages.isEmpty {
                        pinnedMessagesBanner
                    }

                    if let chatErrorMessage {
                        HStack {
                            Text(chatErrorMessage)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer()
                            Button("Đóng") { self.chatErrorMessage = nil }
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }

                    ZStack(alignment: .bottomTrailing) {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                VStack(spacing: 0) {
                                    LazyVStack(spacing: 0) {
                                        if displayedMessages.isEmpty {
                                            UsTwoEmptyStateView(
                                                icon: "bubble.left",
                                                title: "Bắt đầu cuộc trò chuyện",
                                                subtitle: "Nhắn cho \(env.partnerDisplayLabel) một lời chào ấm áp."
                                            )
                                            .padding(.top, 48)
                                        } else {
                                            ForEach(Array(displayedMessages.enumerated()), id: \.element.clientMessageId) { idx, msg in
                                                let prev = idx > 0 ? displayedMessages[idx - 1] : nil
                                                let next = idx + 1 < displayedMessages.count ? displayedMessages[idx + 1] : nil
                                                let showTimeHeader = shouldShowTimeDivider(prev: prev, current: msg)
                                                let groupedWithPrev = isGroupedWithPrevious(prev: prev, current: msg) && !showTimeHeader
                                                let isLastInSenderGroup = next == nil
                                                    || next!.senderId != msg.senderId
                                                    || shouldShowTimeDivider(prev: msg, current: next!)

                                                if showTimeHeader {
                                                    Text(formatSectionTimestamp(msg.createdAt))
                                                        .font(.system(size: 13))
                                                        .monospacedDigit()
                                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                                        .padding(.top, 14)
                                                        .padding(.bottom, 10)
                                                }

                                                messageRow(
                                                    msg,
                                                    isLastOutgoing: msg.id == lastOutgoingId,
                                                    isLastInGroup: isLastInSenderGroup,
                                                    isHighlighted: highlightedMessageId == msg.id,
                                                    onTapQuote: { targetId in
                                                        jumpAndHighlight(targetId, proxy: proxy)
                                                    }
                                                )
                                                .padding(.top, groupedWithPrev ? 4 : 11)
                                                .id(msg.id)
                                            }
                                        }
                                    }

                                    // Non-lazy bottom anchor so ScrollViewReader can ALWAYS reach the bottom reliably!
                                    Color.clear
                                        .frame(height: 6)
                                        .id("chat_bottom_anchor")
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                            // Keep the newest message attached cleanly on initial load & short threads
                            // without yanking scrolled-up reply sessions during keyboard transitions.
                            .defaultScrollAnchor(.bottom, for: .initialOffset)
                            .defaultScrollAnchor(.bottom, for: .alignment)
                            .scrollDismissesKeyboard(.interactively)
                            .onScrollGeometryChange(for: Bool.self) { geo in
                                let distanceFromBottom = geo.contentSize.height - geo.visibleRect.maxY
                                return distanceFromBottom <= 100
                            } action: { _, nearBottom in
                                withAnimation(.easeOut(duration: 0.16)) {
                                    isNearBottom = nearBottom
                                }
                                if nearBottom {
                                    hasUnreadBelow = false
                                }
                            }
                            .onScrollPhaseChange { _, phase in
                                if phase == .interacting {
                                    cancelPendingBottomScroll()
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                env.chatOpenedFromLink = false
                                if isComposerFocused || isSearchFocused {
                                    dismissChatKeyboard()
                                }
                            }
                            .onAppear {
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(60))
                                    if let focused = env.focusedMessageId, displayedMessages.contains(where: { $0.id == focused }) {
                                        proxy.scrollTo(focused, anchor: .center)
                                        env.focusedMessageId = nil
                                        hasScrolledInitially = true
                                    } else if !displayedMessages.isEmpty {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        isNearBottom = true
                                        hasUnreadBelow = false
                                        hasScrolledInitially = true
                                    }
                                }
                            }
                            .onChange(of: env.selectedTab) { _, tab in
                                guard tab == .chat else { env.chatOpenedFromLink = false; return }
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(60))
                                    if let focused = env.focusedMessageId, displayedMessages.contains(where: { $0.id == focused }) {
                                        jumpAndHighlight(focused, proxy: proxy)
                                        env.focusedMessageId = nil
                                    } else if !displayedMessages.isEmpty {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        isNearBottom = true
                                        hasUnreadBelow = false
                                    }
                                }
                            }
                            .onChange(of: scrollToBottomTrigger) { _, _ in
                                scheduleBottomScroll(using: proxy, after: .milliseconds(60), animated: true)
                            }
                            .onChange(of: isComposerFocused) { _, focused in
                                if focused {
                                    showExpandedComposerActions = false
                                    // A reply selection has its own request below. Avoid
                                    // scheduling a second competing scroll for the same tap.
                                    if env.replyingToMessage == nil {
                                        scheduleBottomScroll(
                                            using: proxy,
                                            after: .milliseconds(360),
                                            animated: false,
                                            shouldScroll: isNearBottom
                                        )
                                    }
                                } else {
                                    cancelPendingBottomScroll()
                                }
                            }
                            .onChange(of: env.replyingToMessage?.id) { _, replyId in
                                guard replyId != nil else {
                                    cancelPendingBottomScroll()
                                    return
                                }
                                // Let the reply preview and iOS keyboard finish resizing
                                // before keeping a conversation that was already at the end
                                // attached to its newest message.
                                scheduleBottomScroll(
                                    using: proxy,
                                    after: .milliseconds(360),
                                    animated: false,
                                    shouldScroll: isNearBottom
                                )
                            }
                            .onChange(of: env.focusedMessageId) { _, targetId in
                                guard let targetId else { return }
                                if displayedMessages.contains(where: { $0.id == targetId }) {
                                    jumpAndHighlight(targetId, proxy: proxy)
                                    env.focusedMessageId = nil
                                }
                            }
                            .onChange(of: scrollTargetId) { _, targetId in
                                guard let targetId else { return }
                                jumpAndHighlight(targetId, proxy: proxy)
                                scrollTargetId = nil
                            }
                            .onChange(of: searchText) { _, _ in
                                let matches = searchMatchIds
                                if let latest = matches.last {
                                    searchMatchIndex = matches.count - 1
                                    jumpAndHighlight(latest, proxy: proxy)
                                } else {
                                    searchMatchIndex = 0
                                    highlightedMessageId = nil
                                }
                            }
                            .onChange(of: displayedMessages.last?.id) { _, newLastId in
                                guard newLastId != nil, let last = displayedMessages.last else { return }
                                let shouldFollowNewMessage = !hasScrolledInitially
                                    || isNearBottom
                                    || last.senderId == env.activeUserId
                                if shouldFollowNewMessage {
                                    scheduleBottomScroll(using: proxy, after: .milliseconds(40), animated: true)
                                    hasScrolledInitially = true
                                } else {
                                    hasUnreadBelow = true
                                }
                                Task { await markLatestPartnerMessageReadIfPermitted() }
                            }
                        }

                        // Sibling floating scroll-to-bottom button (never hijacked by ScrollView tap gesture!)
                        if !isNearBottom || hasUnreadBelow {
                            Button {
                                UsTwoHaptics.light()
                                scrollToBottomTrigger += 1
                            } label: {
                                HStack(spacing: 5) {
                                    if hasUnreadBelow {
                                        Text("Tin mới")
                                            .font(.caption.weight(.semibold))
                                    }
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 13.5, weight: .bold))
                                }
                                .foregroundStyle(hasUnreadBelow ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                .padding(.horizontal, hasUnreadBelow ? 13 : 11)
                                .padding(.vertical, 10)
                                .background(hasUnreadBelow ? UsTwoTheme.accent : UsTwoTheme.surface)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(hasUnreadBelow ? Color.clear : UsTwoTheme.divider, lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 14)
                            .padding(.bottom, 12)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                            .accessibilityLabel("Cuộn xuống tin nhắn mới nhất")
                        }
                    }
                    .clipped()
                    .zIndex(0)

                    composerArea
                        .background(UsTwoTheme.background)
                        .zIndex(2)
                }
                .blur(radius: actionOverlayMessage != nil ? 12 : 0)
                .scaleEffect(actionOverlayMessage != nil ? 0.985 : 1.0)
                .animation(.easeOut(duration: 0.2), value: actionOverlayMessage?.id)
                .allowsHitTesting(actionOverlayMessage == nil)

                if let toast = copyToastText {
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                            Text(toast)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.textPrimary.opacity(0.92))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        .padding(.bottom, 84)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(45)
                }

                if let overlayMsg = actionOverlayMessage {
                    messageActionOverlay(for: overlayMsg)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(50)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                let requestId = UUID()
                selectedChatMediaRequestId = requestId
                pendingSelectedPhoto = item
                chatMediaPreparationError = nil
                Task { await prepareSelectedChatPhoto(item: item, requestId: requestId) }
            }
            .sheet(isPresented: Binding(
                get: {
                    let shouldPresent = pendingPhotoData != nil || pendingVideoURL != nil
                        || isProcessingChatVideo || chatMediaPreparationError != nil
#if USTWO_PREVIEW
                    return shouldPresent || showPreviewMediaPicker
#else
                    return shouldPresent
#endif
                },
                set: {
                    if !$0 {
                        clearChatMediaDraft()
                    }
                }
            )) { chatMediaComposerSheetContent }
            .interactiveDismissDisabled(chatMediaIsDirty || isSendingPhoto || isProcessingChatVideo)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    env.voiceHaptic.cancelPendingRecordingRequest()
                    if env.voiceHaptic.hasRecordingSession {
                        Task { _ = await env.voiceHaptic.finishRecording() }
                    }
                    env.voiceHaptic.stopAllPlayback()
                } else if phase != .active {
                    env.voiceHaptic.stopAllPlayback()
                } else {
                    Task { await markLatestPartnerMessageReadIfPermitted() }
                }
            }
            .onChange(of: env.unreadChatCount) { _, count in
                if count > 0 { Task { await markLatestPartnerMessageReadIfPermitted() } }
            }
            .onChange(of: env.selectedTab) { _, tab in
                guard tab != .chat else { return }
                showStickerBar = false
                activeVoiceRequestId = nil
                env.voiceHaptic.cancelPendingRecordingRequest()
                if env.voiceHaptic.hasRecordingSession {
                    Task { _ = await env.voiceHaptic.finishRecording() }
                }
                env.voiceHaptic.stopAllPlayback()
            }
            .onChange(of: showStickerBar) { _, isShowing in
                if !isShowing { previewingSticker = nil }
            }
            .onDisappear {
                cancelPendingBottomScroll()
                dismissChatKeyboard()
                activeVoiceRequestId = nil
                env.voiceHaptic.cancelPendingRecordingRequest()
                if env.voiceHaptic.hasRecordingSession {
                    Task { _ = await env.voiceHaptic.finishRecording() }
                }
                env.voiceHaptic.stopAllPlayback()
            }
            .sheet(isPresented: $showChatInfoSheet, onDismiss: {
                if let pending = pendingChatInfoLightboxData {
                    pendingChatInfoLightboxData = nil
                    fullScreenImageData = pending
                }
            }) {
                chatInfoSheet
            }
            .fullScreenCover(isPresented: $showChatCamera) {
                ChatCameraModalView(
                    partnerName: env.partnerDisplayLabel,
                    onClose: { showChatCamera = false },
                    onCapturePhoto: { rawData in
                        showChatCamera = false
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(360))
                            await installCapturedChatPhoto(rawData: rawData)
                        }
                    },
                    onCaptureVideo: { videoURL, duration in
                        showChatCamera = false
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(360))
                            await installCapturedChatVideo(sourceURL: videoURL, duration: duration)
                        }
                    }
                )
            }
            .fullScreenCover(isPresented: Binding(
                get: { fullScreenImageData != nil },
                set: { if !$0 { fullScreenImageData = nil } }
            )) {
                if let data = fullScreenImageData {
                    if CameraMediaProcessor.isMP4VideoData(data) {
                        ChatFullScreenVideoView(mp4Data: data) {
                            fullScreenImageData = nil
                        }
                    } else if let img = UIImage(data: data) {
                        ChatPhotoLightboxView(image: img) {
                            fullScreenImageData = nil
                        }
                    } else {
                        ZStack(alignment: .topTrailing) {
                            Color.black.ignoresSafeArea()
                            VStack(spacing: 12) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.largeTitle)
                                    .foregroundStyle(.white.opacity(0.8))
                                Text("Không thể mở tệp media này.")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            Button {
                                fullScreenImageData = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(18)
                            }
                            .accessibilityLabel("Đóng")
                        }
                    }
                }
            }
            .confirmationDialog("Bỏ bản ghi này?", isPresented: $showDiscardVoiceConfirmation, titleVisibility: .visible) {
                Button("Giữ lại", role: .cancel) {
                    if env.voiceHaptic.hasRecordingSession {
                        Task { _ = await env.voiceHaptic.finishRecording() }
                    }
                }
                Button("Bỏ bản ghi", role: .destructive) { env.voiceHaptic.discardVoiceDraft() }
            } message: {
                Text("Bản ghi sẽ bị xóa khỏi thiết bị. Tin nhắn chữ và trả lời vẫn được giữ.")
            }
            .confirmationDialog("Ghi lại từ đầu?", isPresented: $showRerecordConfirmation, titleVisibility: .visible) {
                Button("Giữ bản ghi hiện tại", role: .cancel) { }
                Button("Ghi lại") { beginVoiceRecording() }
            } message: {
                Text("Bản hiện tại được giữ cho đến khi bản ghi mới hoàn tất hợp lệ.")
            }
#if USTWO_PREVIEW
            .onAppear { applyPreviewComposerState(env.previewChatComposerState) }
            .onChange(of: env.previewChatComposerState) { _, state in applyPreviewComposerState(state) }
#endif
            .task {
                await env.refreshDelta()
                await markLatestPartnerMessageReadIfPermitted()
            }
        }
    }

    // MARK: - V6 Fixed Chat Header (Meta/TikTok-style clean info + search)

    private var v6ChatHeader: some View {
        HStack(spacing: 11) {
            Button {
                dismissChatKeyboard()
                showChatInfoSheet = true
            } label: {
                HStack(spacing: 10) {
                    AvatarBadgeView(
                        initials: String(env.partnerDisplayLabel.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        size: 40,
                        accent: UsTwoTheme.accent,
                        borderColor: UsTwoTheme.divider,
                        borderWidth: 1
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(env.partnerDisplayLabel)
                            .font(UsTwoTheme.editorialTitle(19))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thông tin cuộc trò chuyện với \(env.partnerDisplayLabel)")

            Spacer(minLength: 6)

            Button {
                UsTwoHaptics.light()
                withAnimation(UsTwoTheme.quickAnimation) {
                    showSearch.toggle()
                    if showSearch {
                        isSearchFocused = true
                    } else {
                        searchText = ""
                        searchMatchIndex = 0
                        highlightedMessageId = nil
                        isSearchFocused = false
                    }
                }
            } label: {
                Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
            }
            .accessibilityLabel(showSearch ? "Đóng tìm kiếm" : "Tìm kiếm tin nhắn")

            Button {
                UsTwoHaptics.light()
                dismissChatKeyboard()
                showChatInfoSheet = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
            }
            .accessibilityLabel("Thông tin hội thoại")
        }
        .padding(.horizontal, 14)
        #if USTWO_PREVIEW
        .padding(.top, env.hidePreviewChromeForCapture ? 6 : 42)
        #else
        .padding(.top, 6)
        #endif
        .padding(.bottom, 8)
    }

    // MARK: - Top Pinned Message Banner (Messenger / Zalo / Telegram style)

    private var pinnedMessagesBanner: some View {
        let pinned = activePinnedMessages
        let safeIdx = pinned.isEmpty ? 0 : (pinnedBannerIndex % pinned.count)
        let current = pinned[safeIdx]
        let senderLabel = current.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let snippet = replyPreviewSnippet(for: current)

        return HStack(spacing: 10) {
            Button {
                UsTwoHaptics.light()
                scrollTargetId = current.id
                if pinned.count > 1 {
                    pinnedBannerIndex = (safeIdx + 1) % pinned.count
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 28, height: 28)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Tin nhắn đã ghim")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            if pinned.count > 1 {
                                Text("\(safeIdx + 1)/\(pinned.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        Text("\(senderLabel): \(snippet)")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UsTwoHaptics.light()
                showChatInfoSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel("Xem tất cả tin nhắn đã ghim")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface)
        .overlay(alignment: .bottom) {
            Divider().overlay(UsTwoTheme.divider)
        }
    }

    // MARK: - In-Place Search Bar (Meta/TikTok style with match counter & up/down jump)

    private var searchBar: some View {
        let matches = searchMatchIds
        let hasQuery = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("Tìm trong cuộc trò chuyện...", text: $searchText)
                    .font(.subheadline)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .onSubmit { isSearchFocused = false }
                if hasQuery {
                    Text(matches.isEmpty ? "0" : "\(min(searchMatchIndex + 1, matches.count))/\(matches.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Button {
                        searchText = ""
                        highlightedMessageId = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UsTwoTheme.surfaceElevated)
            .clipShape(Capsule())

            if !matches.isEmpty {
                Button {
                    let prevIdx = (searchMatchIndex - 1 + matches.count) % matches.count
                    searchMatchIndex = prevIdx
                    scrollTargetId = matches[prevIdx]
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Kết quả trước")

                Button {
                    let nextIdx = (searchMatchIndex + 1) % matches.count
                    searchMatchIndex = nextIdx
                    scrollTargetId = matches[nextIdx]
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Kết quả tiếp theo")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.background)
        .overlay(alignment: .bottom) {
            Divider().overlay(UsTwoTheme.divider)
        }
    }

    private func jumpAndHighlight(_ id: UUID, proxy: ScrollViewProxy) {
        cancelPendingBottomScroll()
        withAnimation(UsTwoTheme.quickAnimation) {
            proxy.scrollTo(id, anchor: .center)
            highlightedMessageId = id
        }
        Task {
            try? await Task.sleep(for: .milliseconds(1600))
            if highlightedMessageId == id {
                withAnimation(.easeOut(duration: 0.3)) {
                    highlightedMessageId = nil
                }
            }
        }
    }

    /// Coalesces keyboard, reply and message-arrival scroll requests so an older
    /// delayed animation cannot override the final position after a layout change.
    private func scheduleBottomScroll(
        using proxy: ScrollViewProxy,
        after delay: Duration,
        animated: Bool,
        shouldScroll: Bool = true
    ) {
        cancelPendingBottomScroll()
        guard shouldScroll else { return }

        pendingBottomScrollTask = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }

            if animated && !reduceMotion {
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
            }
            isNearBottom = true
            hasUnreadBelow = false
            pendingBottomScrollTask = nil
        }
    }

    private func cancelPendingBottomScroll() {
        pendingBottomScrollTask?.cancel()
        pendingBottomScrollTask = nil
    }

    // MARK: - V6 Message Row with Physical Swipe-Right-to-Reply & Messenger/IG Reaction Overlay

    private func messageRow(
        _ msg: ChatMessageItem,
        isLastOutgoing: Bool,
        isLastInGroup: Bool,
        isHighlighted: Bool,
        onTapQuote: @escaping (UUID) -> Void
    ) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let isRecalled = msg.recalledAt != nil
        let replyTarget: ChatMessageItem? = msg.replyToMessageId.flatMap { rid in
            env.messages.first(where: { $0.id == rid })
        }
        let showPin = !isRecalled && msg.isPinned
        let showReactions = !isRecalled && !msg.reactions.isEmpty
        let showDelivery = isSelf && (isLastOutgoing || msg.deliveryState == .failed)
        let showExpandedTime = expandedTimestampMessageId == msg.id

        return SwipeToReplyRow(isEnabled: !isRecalled, isSelf: isSelf, onTriggerReply: {
            env.replyingToMessage = msg
            isComposerFocused = true
        }) {
            HStack(alignment: .bottom, spacing: 7) {
                if isSelf {
                    Spacer(minLength: 48)
                } else {
                    // Meta Messenger / Instagram DM partner mini-avatar on the last incoming bubble of a group
                    if isLastInGroup {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 26,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 0.8
                        )
                        .padding(.bottom, showReactions ? 10 : 2)
                    } else {
                        Color.clear.frame(width: 26, height: 1)
                    }
                }

                VStack(alignment: isSelf ? .trailing : .leading, spacing: 3) {
                    let momentReply = resolvedMomentReplyPayload(for: msg, replyTarget: replyTarget)
                    ZStack(alignment: isSelf ? .bottomLeading : .bottomTrailing) {
                        Group {
                            if let momentReply {
                                momentReplyBubble(
                                    msg,
                                    payload: momentReply,
                                    isSelf: isSelf,
                                    isLastInGroup: isLastInGroup
                                )
                            } else if let target = replyTarget {
                                let isBorderlessSticker = msg.kind == "sticker" && msg.recalledAt == nil && !msg.isOneTime
                                let isReplyMediaCard = (msg.kind == "photo" || msg.kind == "moment" || msg.kind == "video")
                                    && msg.recalledAt == nil && !msg.isOneTime && msg.mediaId != nil
                                VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                                    Button {
                                        onTapQuote(target.id)
                                    } label: {
                                        attachedQuoteHeader(target: target)
                                    }
                                    .buttonStyle(.plain)

                                    if isBorderlessSticker {
                                        stickerContent(msg)
                                    } else if isReplyMediaCard {
                                        bubbleContainer(msg, isSelf: isSelf, isLastInGroup: isLastInGroup)
                                    } else {
                                        bubbleInnerContent(msg, isSelf: isSelf)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                                            .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                            .clipShape(
                                                UnevenRoundedRectangle(
                                                    topLeadingRadius: 16,
                                                    bottomLeadingRadius: isSelf ? 18 : (isLastInGroup ? 4 : 18),
                                                    bottomTrailingRadius: isSelf ? (isLastInGroup ? 4 : 18) : 18,
                                                    topTrailingRadius: 16,
                                                    style: .continuous
                                                )
                                            )
                                    }
                                }
                                .frame(maxWidth: 256, alignment: isSelf ? .trailing : .leading)
                            } else {
                                bubbleContainer(msg, isSelf: isSelf, isLastInGroup: isLastInGroup)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(UsTwoTheme.accent, lineWidth: isHighlighted ? 2.5 : 0)
                        )
                        .overlay {
                            if doubleTapHeartMessageId == msg.id {
                                Text("❤️")
                                    .font(.system(size: 36))
                                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                                    .allowsHitTesting(false)
                            }
                        }
                        .onTapGesture(count: 2) {
                            guard !isRecalled,
                                  msg.deliveryState != .pending,
                                  msg.deliveryState != .sending,
                                  msg.deliveryState != .failed else { return }
                            UsTwoHaptics.light()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                                doubleTapHeartMessageId = msg.id
                            }
                            Task {
                                await react(msg, emoji: "❤️")
                                try? await Task.sleep(for: .milliseconds(650))
                                if doubleTapHeartMessageId == msg.id {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        doubleTapHeartMessageId = nil
                                    }
                                }
                            }
                        }
                        .onTapGesture(count: 1) {
                            if isComposerFocused {
                                dismissChatKeyboard()
                            } else {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandedTimestampMessageId = (expandedTimestampMessageId == msg.id) ? nil : msg.id
                                }
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.30) {
                            guard !isRecalled,
                                  msg.deliveryState != .pending,
                                  msg.deliveryState != .sending,
                                  msg.deliveryState != .failed else { return }
                            UsTwoHaptics.medium()
                            dismissChatKeyboard()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                actionOverlayMessage = msg
                            }
                        }

                        // Meta-style overlapping reaction pill tucked neatly on bottom corner of bubble
                        if showReactions {
                            let orderedReactions = msg.reactions
                                .sorted { $0.key.uuidString < $1.key.uuidString }
                                .map(\.value)
                            let uniqueEmojis: [String] = orderedReactions.reduce(into: []) { acc, emoji in
                                if !acc.contains(emoji) { acc.append(emoji) }
                            }
                            HStack(spacing: 3) {
                                Text(uniqueEmojis.joined(separator: ""))
                                    .font(.system(size: 13))
                                if orderedReactions.count > 1 {
                                    Text("\(orderedReactions.count)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.background, lineWidth: 2))
                            .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                            .offset(x: isSelf ? -6 : 6, y: 11)
                            .allowsHitTesting(false)
                        }
                    }
                    .padding(.bottom, showReactions ? 10 : 0)

                    if showExpandedTime {
                        Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.horizontal, 4)
                            .transition(.opacity)
                    }

                    // Pin badge & Meta-style Delivery / Mini-Avatar Read Receipt on last outgoing
                    if showPin || showDelivery {
                        HStack(spacing: 6) {
                            if showPin {
                                Label("Đã ghim", systemImage: "pin.fill")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                            }
                            if showDelivery {
                                if msg.deliveryState == .failed {
                                    let isRetrying = retryingClientIds.contains(msg.clientMessageId)
                                    Button(isRetrying ? "Đang gửi lại…" : "Chưa gửi · Thử lại") {
                                        guard !isRetrying else { return }
                                        guard env.syncEngine.isOnline else {
                                            chatErrorMessage = "Không có kết nối mạng để gửi lại tin nhắn."
                                            return
                                        }
                                        retryingClientIds.insert(msg.clientMessageId)
                                        Task {
                                            defer { retryingClientIds.remove(msg.clientMessageId) }
                                            let outcome = await env.syncEngine.flushItem(clientId: msg.clientMessageId, activeSenderId: env.activeUserId)
                                            if case .failed(let reason) = outcome {
                                                chatErrorMessage = "Chưa gửi lại được: \(reason)"
                                            }
                                            await env.refreshDelta()
                                        }
                                    }
                                    .disabled(isRetrying)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(isRetrying ? UsTwoTheme.textSecondary : UsTwoTheme.statusDanger)
                                } else if msg.deliveryState == .read && env.sharingSettings.shareReadReceipts {
                                    HStack(spacing: 4) {
                                        AvatarBadgeView(
                                            initials: String(env.partnerDisplayLabel.prefix(1)),
                                            imageData: env.resolvedPartnerAvatarData,
                                            size: 15,
                                            accent: UsTwoTheme.accent
                                        )
                                        Text("Đã xem")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                } else {
                                    let label = deliveryLabel(msg.deliveryState)
                                    if !label.isEmpty {
                                        Text(label)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                            }
                        }
                        .padding(.top, 1)
                    }
                }

                if !isSelf { Spacer(minLength: 48) }
            }
        }
    }

    // MARK: - Meta Messenger / Instagram DM Spotlight Long-Press Overlay

    private func messageActionOverlay(for msg: ChatMessageItem) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let ownEmoji = env.activeUserId.flatMap { msg.reactions[$0] }
        let horizontalAlign: HorizontalAlignment = isSelf ? .trailing : .leading
        let replyTarget: ChatMessageItem? = msg.replyToMessageId.flatMap { rid in
            env.messages.first(where: { $0.id == rid })
        }

        return ZStack {
            // Full-screen frosted blur + dark veil completely hiding background messages, header & composer
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.46))
                .ignoresSafeArea()

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        VStack(alignment: horizontalAlign, spacing: 12) {
                            // 1. Floating Horizontal Reaction Bar directly above the spotlighted message
                            HStack(spacing: 4) {
                                ForEach(quickReactionEmojis, id: \.self) { emoji in
                                    let selected = ownEmoji == emoji
                                    Button {
                                        UsTwoHaptics.light()
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            actionOverlayMessage = nil
                                        }
                                        Task { await react(msg, emoji: emoji) }
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 28))
                                            .frame(width: 44, height: 44)
                                            .background(selected ? UsTwoTheme.accentSoft : Color.clear)
                                            .clipShape(Circle())
                                            .scaleEffect(selected ? 1.12 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                            .shadow(color: .black.opacity(0.24), radius: 16, y: 6)

                            // 2. Spotlighted Real Message Bubble / Photo in crisp focus aligned to sender side
                            VStack(alignment: horizontalAlign, spacing: 4) {
                                let momentReply = resolvedMomentReplyPayload(for: msg, replyTarget: replyTarget)
                                Group {
                                    if let momentReply {
                                        momentReplyBubble(
                                            msg,
                                            payload: momentReply,
                                            isSelf: isSelf,
                                            isLastInGroup: true
                                        )
                                    } else if let target = replyTarget {
                                        let isReplyMediaCard = (msg.kind == "photo" || msg.kind == "moment" || msg.kind == "video")
                                            && msg.recalledAt == nil && !msg.isOneTime && msg.mediaId != nil
                                        VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                                            attachedQuoteHeader(target: target)
                                            if msg.kind == "sticker", msg.recalledAt == nil, !msg.isOneTime {
                                                stickerContent(msg)
                                            } else if isReplyMediaCard {
                                                bubbleContainer(msg, isSelf: isSelf, isLastInGroup: true)
                                            } else {
                                                bubbleInnerContent(msg, isSelf: isSelf)
                                                    .padding(.horizontal, 14)
                                                    .padding(.vertical, 10)
                                                    .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                                                    .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            }
                                        }
                                        .frame(maxWidth: 268, alignment: isSelf ? .trailing : .leading)
                                    } else {
                                        bubbleContainer(msg, isSelf: isSelf, isLastInGroup: true)
                                    }
                                }
                                .allowsHitTesting(false)
                                .shadow(color: .black.opacity(0.30), radius: 20, y: 8)

                                Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 6)
                            }

                            // 3. Compact Meta-Style Action Menu Card aligned under the spotlighted message
                            VStack(spacing: 0) {
                                overlayActionButton(title: "Trả lời", icon: "arrowshape.turn.up.left") {
                                    actionOverlayMessage = nil
                                    env.replyingToMessage = msg
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(80))
                                        isComposerFocused = true
                                    }
                                }
                                Divider().overlay(UsTwoTheme.divider)

                                overlayActionButton(
                                    title: msg.isPinned ? "Bỏ ghim" : "Ghim tin nhắn",
                                    icon: msg.isPinned ? "pin.slash" : "pin"
                                ) {
                                    actionOverlayMessage = nil
                                    Task { await togglePin(msg) }
                                }

                                if let copyableText = MomentReplyPayload.displayText(from: msg.body), !copyableText.isEmpty {
                                    Divider().overlay(UsTwoTheme.divider)
                                    overlayActionButton(title: "Sao chép", icon: "doc.on.doc") {
                                        UIPasteboard.general.string = copyableText
                                        UsTwoHaptics.success()
                                        actionOverlayMessage = nil
                                        showTransientToast("Đã sao chép tin nhắn")
                                    }
                                }

                                if isSelf && msg.recalledAt == nil {
                                    Divider().overlay(UsTwoTheme.divider)
                                    overlayActionButton(title: "Thu hồi", icon: "arrow.uturn.backward", isDestructive: true) {
                                        actionOverlayMessage = nil
                                        Task { await recall(msg) }
                                    }
                                }
                            }
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.7))
                            .frame(width: 236)
                            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
                        }
                        .frame(maxWidth: .infinity, alignment: isSelf ? .trailing : .leading)
                        .padding(.horizontal, 18)

                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.18)) {
                            actionOverlayMessage = nil
                        }
                    }
                }
            }
        }
    }

    private func overlayActionButton(title: String, icon: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.body)
                    .foregroundStyle(isDestructive ? UsTwoTheme.statusDanger : UsTwoTheme.textPrimary)
                Spacer()
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(isDestructive ? UsTwoTheme.statusDanger : UsTwoTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func replyPreviewSnippet(for target: ChatMessageItem) -> String {
        if target.recalledAt != nil { return "Tin nhắn đã thu hồi" }
        if target.isOneTime { return "Ảnh chỉ xem 1 lần" }
        if let cleanBody = MomentReplyPayload.displayText(from: target.body)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !cleanBody.isEmpty {
            return cleanBody
        }
        switch target.kind {
        case "voice": return "Tin nhắn thoại"
        case "video": return "Video"
        case "sticker": return "Nhãn dán"
        case "moment": return "Khoảnh khắc"
        default: return "Ảnh"
        }
    }

    private func isMomentReplyTarget(_ msg: ChatMessageItem) -> Bool {
        msg.momentId != nil
            || msg.kind == "moment"
            || msg.clientMessageId.hasPrefix("moment-ref:")
            || msg.clientMessageId.hasPrefix("moment-linked:")
    }

    private func isVideoMomentReference(_ msg: ChatMessageItem) -> Bool {
        if msg.kind == "video" { return true }
        if let mid = msg.momentId,
           let moment = env.moments.first(where: { $0.id == mid }) {
            return moment.isVideoMedia
        }
        if let mediaId = msg.mediaId,
           let moment = env.moments.first(where: { $0.mediaId == mediaId }) {
            return moment.isVideoMedia
        }
        return false
    }

    private func resolvedMomentReplyPayload(
        for msg: ChatMessageItem,
        replyTarget: ChatMessageItem?
    ) -> MomentReplyPayload? {
        guard msg.recalledAt == nil, !msg.isOneTime, msg.kind == "text" else { return nil }
        if let parsed = MomentReplyPayload.parse(msg.body) {
            return parsed
        }
        if let target = replyTarget,
           target.recalledAt == nil,
           !target.isOneTime,
           isMomentReplyTarget(target),
           let mediaId = target.mediaId {
            let replyText = MomentReplyPayload.displayText(from: msg.body) ?? ""
            return MomentReplyPayload(
                momentId: target.momentId ?? target.id,
                mediaId: mediaId,
                isVideo: isVideoMomentReference(target),
                momentSenderId: target.senderId,
                replyText: replyText
            )
        }
        return nil
    }

    private func momentReplyHeaderLabel(for payload: MomentReplyPayload, isSelf: Bool) -> String {
        let liveMoment = env.moments.first(where: { $0.id == payload.momentId })
        let ownerId = payload.momentSenderId ?? liveMoment?.senderId
        let isOwnMoment = ownerId != nil && ownerId == env.activeUserId
        if isSelf {
            if isOwnMoment {
                return "Bạn đã trả lời khoảnh khắc của mình"
            }
            return "Bạn đã trả lời khoảnh khắc của \(env.partnerDisplayLabel)"
        } else {
            if isOwnMoment {
                return "\(env.partnerDisplayLabel) đã trả lời khoảnh khắc của bạn"
            }
            return "\(env.partnerDisplayLabel) đã trả lời khoảnh khắc của mình"
        }
    }

    /// Facebook Messenger story-reply style card:
    /// header label -> vertical rounded photo/video thumbnail with outer accent rail -> reply bubble attached below.
    private func momentReplyBubble(
        _ msg: ChatMessageItem,
        payload: MomentReplyPayload,
        isSelf: Bool,
        isLastInGroup: Bool
    ) -> some View {
        let liveMoment = (env.moments + env.partnerMoments).first(where: { $0.id == payload.momentId })
        let isVideo = payload.isVideo || (liveMoment?.isVideoMedia == true)
        let linkedMessageRecalled = env.messages.contains(where: { $0.momentId == payload.momentId && $0.recalledAt != nil })
        let isMomentRecalled = (liveMoment?.recalledAt != nil) || linkedMessageRecalled
        let momentCaption = StyledCaption.parse(liveMoment?.caption)?.text
        let replyText = payload.replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isEmojiReply = isPureShortEmoji(replyText)
        let cardWidth: CGFloat = 114
        let cardHeight: CGFloat = 152

        return VStack(alignment: isSelf ? .trailing : .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: isVideo ? "video.fill" : "photo.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(momentReplyHeaderLabel(for: payload, isSelf: isSelf))
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(UsTwoTheme.textSecondary)
            .padding(.horizontal, 4)

            HStack(alignment: .center, spacing: 8) {
                if !isSelf {
                    Capsule()
                        .fill(UsTwoTheme.accent.opacity(0.45))
                        .frame(width: 3, height: isMomentRecalled ? 56 : cardHeight - 10)
                }

                if isMomentRecalled {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.slash")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Text("Khoảnh khắc đã gỡ")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(width: cardWidth, height: 74)
                    .background(UsTwoTheme.quoteSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(UsTwoTheme.divider, lineWidth: 0.8)
                    )
                } else {
                    ZStack(alignment: .topLeading) {
                        ChatMediaThumbnailView(
                            mediaId: payload.mediaId,
                            width: cardWidth,
                            height: cardHeight,
                            adaptAspectRatio: false,
                            isVideo: isVideo
                        ) { data in
                            if isComposerFocused {
                                dismissChatKeyboard()
                            } else {
                                fullScreenImageData = data
                            }
                        }
                        .task(id: payload.mediaId) {
                            if let localThumb = liveMoment?.localThumbnailData,
                               env.mediaThumbnailCache[payload.mediaId] == nil {
                                env.mediaThumbnailCache[payload.mediaId] = localThumb
                            }
                        }

                        if isVideo {
                            HStack(spacing: 3) {
                                Image(systemName: "video.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                if let dur = liveMoment?.durationSeconds, dur > 0 {
                                    Text(formatDuration(max(1, dur.rounded())))
                                        .font(.system(size: 10, weight: .semibold))
                                        .monospacedDigit()
                                } else {
                                    Text("Video")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(7)
                            .allowsHitTesting(false)
                        }

                        if let momentCaption, !momentCaption.isEmpty {
                            VStack {
                                Spacer()
                                Text(momentCaption)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(
                                        LinearGradient(
                                            colors: [.clear, .black.opacity(0.62)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                            .frame(width: cardWidth, height: cardHeight)
                            .allowsHitTesting(false)
                        }
                    }
                    .frame(width: cardWidth, height: cardHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(UsTwoTheme.divider.opacity(0.9), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                }

                if isSelf {
                    Capsule()
                        .fill(UsTwoTheme.accent.opacity(0.45))
                        .frame(width: 3, height: isMomentRecalled ? 56 : cardHeight - 10)
                }
            }

            if !replyText.isEmpty {
                if isEmojiReply {
                    Text(replyText)
                        .font(.system(size: 38))
                        .padding(.horizontal, 4)
                } else {
                    Text(replyText)
                        .font(.system(size: 16))
                        .lineSpacing(2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                        .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 18,
                                bottomLeadingRadius: isSelf ? 18 : (isLastInGroup ? 4 : 18),
                                bottomTrailingRadius: isSelf ? (isLastInGroup ? 4 : 18) : 18,
                                topTrailingRadius: 18,
                                style: .continuous
                            )
                        )
                }
            }
        }
        .frame(maxWidth: 262, alignment: isSelf ? .trailing : .leading)
    }

    private func attachedQuoteHeader(target: ChatMessageItem) -> some View {
        let senderLabel = target.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let snippet = replyPreviewSnippet(for: target)
        let embeddedMomentPayload = target.recalledAt == nil && !target.isOneTime ? MomentReplyPayload.parse(target.body) : nil
        let thumbMediaId = (target.recalledAt == nil && !target.isOneTime) ? (target.mediaId ?? embeddedMomentPayload?.mediaId) : nil
        let thumbIsVideo = isVideoMomentReference(target) || (embeddedMomentPayload?.isVideo == true)

        return HStack(spacing: 9) {
            Capsule()
                .fill(UsTwoTheme.accent)
                .frame(width: 2.5, height: 38)

            // Never leak thumbnail for recalled or one-time media!
            if let mediaId = thumbMediaId {
                ChatMediaThumbnailView(mediaId: mediaId, width: 42, height: 42, isVideo: thumbIsVideo) { _ in }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(senderLabel)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                Text(snippet)
                    .font(.system(size: 13))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(UsTwoTheme.quoteSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func bubbleContainer(_ msg: ChatMessageItem, isSelf: Bool, isLastInGroup: Bool) -> some View {
        let isPhotoCard = (msg.kind == "photo" || msg.kind == "moment" || msg.kind == "video") && msg.recalledAt == nil && !msg.isOneTime
        let isPureEmojiText = msg.kind == "text" && msg.recalledAt == nil && !msg.isOneTime && isPureShortEmoji(msg.body)

        if msg.kind == "sticker", msg.recalledAt == nil, !msg.isOneTime {
            stickerContent(msg)
        } else if isPhotoCard, let mediaId = msg.mediaId {
            // Photo/Video and caption separated cleanly so long-pressing or tapping text NEVER hijacks into lightbox!
            ChatMediaCardBubble(
                mediaId: mediaId,
                caption: msg.body,
                isSelf: isSelf,
                isVideo: msg.kind == "video",
                onTapMedia: { data in
                    if isComposerFocused {
                        dismissChatKeyboard()
                    } else {
                        fullScreenImageData = data
                    }
                }
            )
        } else if isPureEmojiText, let body = msg.body {
            // Meta Messenger / Instagram DM expressive jumbo emoji (borderless)
            Text(body.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 40))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
        } else {
            bubbleInnerContent(msg, isSelf: isSelf)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: isSelf ? 18 : (isLastInGroup ? 4 : 18),
                        bottomTrailingRadius: isSelf ? (isLastInGroup ? 4 : 18) : 18,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
        }
    }

    private func isPureShortEmoji(_ text: String?) -> Bool {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty, trimmed.count <= 3 else { return false }
        return trimmed.allSatisfy { char in
            char.unicodeScalars.contains { scalar in
                scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value > 0x238C)
            }
        }
    }

    @ViewBuilder
    private func bubbleInnerContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        if msg.recalledAt != nil {
            Text("Tin nhắn đã được thu hồi")
                .font(.subheadline)
                .italic()
                .opacity(0.75)
        } else if msg.isOneTime {
            HStack(spacing: 8) {
                Image(systemName: "photo.slash")
                    .font(.body)
                Text("Ảnh không còn khả dụng")
                    .font(.subheadline.weight(.medium))
            }
            .opacity(0.75)
        } else if msg.kind == "voice" {
            voiceBubbleContent(msg, isSelf: isSelf)
        } else if msg.kind == "sticker" {
            stickerContent(msg)
        } else if (msg.kind == "photo" || msg.kind == "video"), msg.mediaId == nil {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if msg.deliveryState == .failed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                    } else {
                        ProgressView()
                            .tint(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                            .scaleEffect(0.8)
                    }
                    Text(msg.deliveryState == .failed
                         ? (msg.kind == "video" ? "Gửi video thất bại" : "Gửi ảnh thất bại")
                         : (msg.kind == "video" ? "Đang gửi video…" : "Đang gửi ảnh…"))
                        .font(.subheadline.weight(.medium))
                }
                if let body = msg.body, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 15))
                        .lineSpacing(2)
                }
            }
        } else {
            Text(MomentReplyPayload.displayText(from: msg.body) ?? "")
                .font(.system(size: 16))
                .lineSpacing(2)
        }
    }

    @ViewBuilder
    private func stickerContent(_ msg: ChatMessageItem) -> some View {
        if msg.recalledAt != nil {
            Text("Tin nhắn đã được thu hồi")
                .font(.subheadline)
                .italic()
                .foregroundStyle(UsTwoTheme.textSecondary)
        } else if let sticker = ChatStickerCatalog.sticker(forKey: msg.stickerKey) {
            ChatStickerArtwork(sticker: sticker, size: 116)
                .accessibilityLabel(sticker.title)
                .frame(maxWidth: 124, minHeight: 112, alignment: .center)
        } else {
            Text("Nhãn dán không khả dụng")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .frame(maxWidth: 124, minHeight: 72)
                .accessibilityLabel("Nhãn dán không khả dụng")
        }
    }

    /// Meta Messenger / Instagram DM voice message bubble with crisp play circle, dynamic waveform & countdown
    private func voiceBubbleContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        let isThisMessageActive = env.voiceHaptic.playingMessageId == msg.id
        let isThisPlaying = isThisMessageActive && env.voiceHaptic.isPlaying
        let progress = isThisMessageActive ? env.voiceHaptic.playbackProgress : 0.0
        let barHeights: [CGFloat] = [5, 9, 15, 10, 19, 23, 14, 20, 11, 17, 24, 18, 12, 9, 16, 22, 13, 18, 11, 15, 9, 6]
        let durationLabel: String = {
            if isThisMessageActive {
                let remaining = max(0, env.voiceHaptic.playbackDuration * (1.0 - progress))
                return formatDuration(remaining)
            }
            if let cached = env.voiceHaptic.cachedDurations[msg.id], cached > 0 {
                return formatDuration(max(1, cached.rounded()))
            }
            if let raw = msg.body?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                return raw
            }
            if let mid = msg.mediaId,
               let data = env.mediaCache[mid],
               let measured = VoiceAndHapticService.audioDuration(for: data) {
                return formatDuration(max(1, measured.rounded()))
            }
            return "--:--"
        }()

        return HStack(spacing: 10) {
            Button {
                UsTwoHaptics.light()
                Task { await toggleVoicePlayback(for: msg) }
            } label: {
                Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(isSelf ? UsTwoTheme.accent : UsTwoTheme.surface)
                    .frame(width: 34, height: 34)
                    .background(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isThisPlaying ? "Tạm dừng tin thoại" : "Phát tin thoại")
            .disabled(env.voiceHaptic.hasRecordingSession)

            HStack(spacing: 2.5) {
                ForEach(Array(barHeights.enumerated()), id: \.offset) { idx, h in
                    let frac = Double(idx + 1) / Double(barHeights.count)
                    let active = isThisMessageActive ? (frac <= progress) : true
                    Capsule()
                        .fill((isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary).opacity(active ? 0.92 : 0.28))
                        .frame(width: 2.8, height: h)
                }
            }
            .frame(height: 24)

            Text(durationLabel)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent.opacity(0.92) : UsTwoTheme.textPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((isSelf ? Color.white.opacity(0.16) : UsTwoTheme.surface.opacity(0.75)))
                .clipShape(Capsule())
        }
        .frame(minWidth: 196)
        .task(id: msg.mediaId) {
            let hasBody = !(msg.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard !hasBody,
                  env.voiceHaptic.cachedDurations[msg.id] == nil,
                  let mid = msg.mediaId else { return }
            if let cached = env.mediaCache[mid] {
                env.voiceHaptic.cacheDuration(for: msg.id, data: cached)
            } else if let fetched = await env.loadMediaData(mediaId: mid) {
                env.voiceHaptic.cacheDuration(for: msg.id, data: fetched)
            }
        }
    }

    // MARK: - V6 Composer Dock (04-Chat.png)

    private var composerArea: some View {
        VStack(spacing: 0) {
            Divider().overlay(UsTwoTheme.divider)

            if let reply = env.replyingToMessage {
                let isMomentReply = isMomentReplyTarget(reply)
                let isTopicRef = reply.clientMessageId.hasPrefix("daily-q:")
                    || reply.clientMessageId.hasPrefix("game-topic:")
                let replyIsVideo = isVideoMomentReference(reply)
                let senderLabel = reply.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
                let replyHeader: String = {
                    if isTopicRef {
                        return "Nói tiếp về chủ đề này"
                    }
                    if isMomentReply {
                        return reply.senderId == env.activeUserId
                            ? "Đang trả lời khoảnh khắc của bạn"
                            : "Đang trả lời khoảnh khắc của \(senderLabel)"
                    }
                    return "Đang trả lời \(senderLabel)"
                }()
                let replyMomentPayload = (reply.recalledAt == nil && !reply.isOneTime) ? MomentReplyPayload.parse(reply.body) : nil
                let replyThumbMediaId = (reply.recalledAt == nil && !reply.isOneTime) ? (reply.mediaId ?? replyMomentPayload?.mediaId) : nil
                let replyThumbIsVideo = replyIsVideo || (replyMomentPayload?.isVideo == true)
                HStack(spacing: 10) {
                    Capsule()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 3, height: isMomentReply ? 44 : 34)

                    if let mediaId = replyThumbMediaId,
                       isMomentReply || reply.kind == "photo" || reply.kind == "video" || replyMomentPayload != nil {
                        ChatMediaThumbnailView(
                            mediaId: mediaId,
                            width: isMomentReply ? 36 : 34,
                            height: isMomentReply ? 46 : 34,
                            isVideo: replyThumbIsVideo
                        ) { _ in }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .allowsHitTesting(false)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(replyHeader)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .lineLimit(1)
                        Text(isMomentReply && replyPreviewSnippet(for: reply) == "Khoảnh khắc"
                             ? (replyIsVideo ? "Khoảnh khắc video" : "Khoảnh khắc ảnh")
                             : replyPreviewSnippet(for: reply))
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Button {
                        UsTwoHaptics.light()
                        env.replyingToMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hủy trả lời")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UsTwoTheme.quoteSurface)
                .overlay(alignment: .bottom) {
                    Divider().overlay(UsTwoTheme.divider)
                }
            }

            if showStickerBar {
                GeometryReader { geometry in
                    let cellWidth = max(1, (geometry.size.width - 24 - 16) / 3)
                    let previewX = min(
                        max(90, 12 + CGFloat(previewStickerColumn) * (cellWidth + 8) + cellWidth / 2),
                        max(90, geometry.size.width - 90)
                    )
                    ZStack {
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                                alignment: .center,
                                spacing: 8
                            ) {
                                ForEach(Array(builtInStickers.enumerated()), id: \.element.id) { index, sticker in
                                    ChatStickerGridCell(
                                        sticker: sticker,
                                        column: index % 3,
                                        onSend: {
                                            Task { await sendSticker(key: sticker.key) }
                                        },
                                        onPreview: {
                                            previewStickerColumn = index % 3
                                            withAnimation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.84)) {
                                                previewingSticker = sticker
                                            }
                                        },
                                        onPreviewEnded: {
                                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { previewingSticker = nil }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 12)
                        }

                        if let previewingSticker {
                            VStack(spacing: 3) {
                                ChatStickerArtwork(sticker: previewingSticker, size: 154)
                                Text(previewingSticker.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(8)
                            .background(UsTwoTheme.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.16), radius: 16, y: 6)
                            .frame(width: 176, height: 190)
                            .position(x: previewX, y: geometry.size.height / 2)
                            .allowsHitTesting(false)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Xem trước nhãn dán \(previewingSticker.title)")
                        }
                    }
                }
                .frame(height: 222)
                .padding(.top, 2)
            }

            // Meta Messenger / Instagram DM Voice Recording & Preview Dock (replaces text input cleanly)
            if env.voiceHaptic.hasRecordingSession || env.voiceHaptic.recordedFileURL != nil {
                metaVoiceRecordingDock
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
            // Meta Messenger / Instagram DM Composer Row (collapsible left tools + Mic inside pill + Quick Heart / Send)
            let isTyping = !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let collapseTools = (isTyping || isComposerFocused) && !showExpandedComposerActions

            HStack(alignment: .bottom, spacing: 8) {
                if showStickerBar {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) { showStickerBar = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 34, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Đóng khay nhãn dán")
                } else if collapseTools {
                    Button {
                        UsTwoHaptics.light()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showExpandedComposerActions = true
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 34, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Mở rộng công cụ gửi")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        showStickerBar = false
                        showChatCamera = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 32, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Chụp ảnh hoặc quay video gửi vào Chat")

                    PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                        if isProcessingChatVideo {
                            ProgressView()
                                .tint(UsTwoTheme.accent)
                                .frame(width: 32, height: UsTwoTheme.minTouchSize)
                        } else {
                            Image(systemName: "photo.fill")
                                .font(.system(size: 19))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 32, height: UsTwoTheme.minTouchSize)
                        }
                    }
                    .disabled(isProcessingChatVideo)
                    .accessibilityLabel("Chọn ảnh hoặc video kèm lời nhắn")
                }

                HStack(alignment: .center, spacing: 4) {
                    TextField("Tin nhắn…", text: $draftText, axis: .vertical)
                        .font(.system(size: 16))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1...4)
                        .padding(.vertical, 9)
                        .focused($isComposerFocused)

                    if !isTyping {
                        Button {
                            UsTwoHaptics.medium()
                            dismissChatKeyboard()
                            showStickerBar = false
                            beginVoiceRecording()
                        } label: {
                            Image(systemName: "mic")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(UsTwoTheme.textPrimary.opacity(0.75))
                                .frame(width: 32, height: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ghi tin nhắn thoại")
                    }

                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showStickerBar.toggle()
                        }
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(showStickerBar ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary.opacity(0.72))
                            .frame(width: 32, height: 36)
                            .background(showStickerBar ? UsTwoTheme.accent : Color.clear, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn nhãn dán")
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(UsTwoTheme.divider.opacity(1.3), lineWidth: 1)
                )

                if !isTyping {
                    Button {
                        UsTwoHaptics.medium()
                        Task { await sendQuickHeart() }
                    } label: {
                        Text("❤️")
                            .font(.system(size: 24))
                            .frame(width: 42, height: 42)
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Gửi nhanh trái tim")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 40, height: 40)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Gửi tin nhắn")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(UsTwoTheme.background)
            }
        }
        .alert(item: $voiceAlert) { alert in
            switch alert {
            case .microphonePermission:
                return Alert(
                    title: Text("UsTwo cần quyền micro để ghi tin nhắn thoại."),
                    primaryButton: .default(Text("Mở Cài đặt")) {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    },
                    secondaryButton: .cancel(Text("Để sau"))
                )
            case .recorderFailure:
                return Alert(
                    title: Text("Không thể bắt đầu hoặc hoàn tất ghi âm"),
                    message: Text("Bản ghi chưa được gửi. Bạn có thể thử lại hoặc đóng thông báo."),
                    primaryButton: .default(Text("Thử lại")) { beginVoiceRecording() },
                    secondaryButton: .cancel(Text("Đóng"))
                )
            }
        }
    }

    /// T08 recording and replay dock. Recording/replay state lives in VoiceAndHapticService.
    private var metaVoiceRecordingDock: some View {
        let voice = env.voiceHaptic
        let isRec = voice.hasRecordingSession
        let isPaused = voice.isRecordingPaused
        let isPreview = voice.recordedFileURL != nil && !voice.hasRecordingSession
        let barCount = 48
        let bars = VoiceWaveformAnalyzer.resample(voice.waveformSamples, count: barCount)
        let position = voice.previewPlaybackPosition
        let duration = max(voice.previewDuration, 0.001)

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                if isRec {
                    Circle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 8, height: 8)
                        .opacity(isPaused ? 0.45 : 1)
                    Text(voice.isRequestingPermission ? "Đang xin quyền micro" : (isPaused ? "Đã tạm dừng" : "Đang ghi âm"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                } else {
                    Text("Nghe lại bản ghi")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }
                Spacer(minLength: 4)
                Text(isPreview ? "\(formatDuration(position)) / \(formatDuration(duration))" : "\(formatDuration(voice.recordedDuration)) / 3:00")
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .monospacedDigit()
                    .accessibilityLabel(isPreview ? "\(formatDuration(position)) trên \(formatDuration(duration))" : "\(formatDuration(voice.recordedDuration)) trên 3 phút")
            }

            GeometryReader { geometry in
                ZStack {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(UsTwoTheme.accentSoft.opacity(0.72))
                    HStack(alignment: .center, spacing: max(1, (geometry.size.width - CGFloat(barCount) * 3) / CGFloat(barCount - 1))) {
                        ForEach(Array(bars.enumerated()), id: \.offset) { index, level in
                            let fraction = Double(index) / Double(max(1, barCount - 1))
                            Capsule()
                                .fill(isPreview && fraction > voice.playbackProgress ? UsTwoTheme.textSecondary.opacity(0.38) : UsTwoTheme.accent)
                                .frame(width: 3, height: max(5, min(48, level * 48)))
                        }
                    }
                    .padding(.horizontal, 12)

                    if isPreview {
                        let x = min(max(12, geometry.size.width * voice.playbackProgress), geometry.size.width - 12)
                        Rectangle()
                            .fill(UsTwoTheme.accent)
                            .frame(width: 2, height: 48)
                            .overlay(Circle().fill(UsTwoTheme.accent).frame(width: 9, height: 9).offset(y: -24), alignment: .top)
                            .position(x: x, y: geometry.size.height / 2)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isPreview else { return }
                        if !voice.isPreviewScrubbing { voice.beginPreviewScrubbing() }
                        voice.seekPreview(progress: value.location.x / max(1, geometry.size.width))
                    }
                    .onEnded { value in
                        guard isPreview else { return }
                        voice.seekPreview(progress: value.location.x / max(1, geometry.size.width))
                        voice.endPreviewScrubbing()
                    })
                .allowsHitTesting(!isSendingVoice)
                .accessibilityElement()
                .accessibilityLabel(isPreview ? "Dải sóng của bản ghi, có thể tua" : "Mức âm thanh đang ghi")
                .accessibilityValue(isPreview ? "\(formatDuration(position)) trên \(formatDuration(duration))" : formatDuration(voice.recordedDuration))
                .accessibilityAdjustableAction { direction in
                    guard isPreview else { return }
                    let offset = direction == .increment ? 5.0 : -5.0
                    voice.seekPreview(progress: (voice.previewPlaybackPosition + offset) / duration)
                }
            }
            .frame(height: 62)

            if isRec {
                HStack(spacing: 4) {
                    voiceDockAction(icon: "trash", title: "Hủy", color: UsTwoTheme.statusDanger) {
                        requestVoiceDiscard()
                    }
                    voiceDockAction(icon: isPaused ? "record.circle" : "pause.fill", title: isPaused ? "Tiếp tục" : "Tạm dừng") {
                        if !isPaused && voice.recordedDuration >= VoiceRecordingPolicy.maximumDuration {
                            Task { _ = await voice.finishRecording() }
                        } else {
                            voice.togglePauseRecording()
                        }
                    }
                    voiceDockAction(icon: "stop.fill", title: "Dừng") {
                        Task {
                            guard await voice.finishRecording() else { voiceAlert = .recorderFailure; return }
                        }
                    }
                    voiceDockSendAction
                }
            } else {
                HStack(spacing: 4) {
                    voiceDockAction(icon: "trash", title: "Xóa", color: UsTwoTheme.statusDanger) {
                        requestVoiceDiscard()
                    }
                    voiceDockAction(icon: voice.isPreviewPlaying ? "pause.fill" : "play.fill", title: voice.isPreviewPlaying ? "Tạm dừng" : (voice.previewPlaybackPosition >= voice.previewDuration ? "Phát lại" : "Phát")) {
                        voice.togglePreviewPlayback()
                    }
                    voiceDockSendAction
                    Menu {
                        Button("Ghi lại", systemImage: "arrow.clockwise") { showRerecordConfirmation = true }
                    } label: {
                        voiceDockActionLabel(icon: "ellipsis", title: "Khác")
                    }
                    .buttonStyle(.plain)
                    .disabled(isSendingVoice)
                    .accessibilityLabel("Tùy chọn bản ghi, Ghi lại")
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.top, 10)
        .padding(.bottom, 7)
        .background(UsTwoTheme.background)
        .overlay(alignment: .top) { Rectangle().fill(UsTwoTheme.divider).frame(height: 1) }
    }

    private func voiceDockAction(icon: String, title: String, color: Color = UsTwoTheme.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            voiceDockActionLabel(icon: icon, title: title, color: color)
        }
        .buttonStyle(.plain)
        .disabled(isSendingVoice || env.voiceHaptic.isRequestingPermission || env.voiceHaptic.isFinalizingRecording)
        .frame(maxWidth: .infinity, minHeight: 48)
    }

    private func voiceDockActionLabel(icon: String, title: String, color: Color = UsTwoTheme.accent) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 38)
                .background(icon == "stop.fill" ? UsTwoTheme.accentSoft : Color.clear, in: Circle())
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }

    private var voiceDockSendAction: some View {
        Button {
            guard !isSendingVoice else { return }
            UsTwoHaptics.medium()
            isSendingVoice = true
            Task {
                await sendVoiceNote()
                isSendingVoice = false
            }
        } label: {
            VStack(spacing: 3) {
                Group {
                    if isSendingVoice {
                        ProgressView().tint(UsTwoTheme.onAccent).controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                    }
                }
                .frame(width: 44, height: 38)
                .background(UsTwoTheme.accent, in: Circle())
                Text("Gửi")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSendingVoice || env.voiceHaptic.isRequestingPermission || env.voiceHaptic.isFinalizingRecording)
        .accessibilityLabel(isSendingVoice ? "Đang lưu bản ghi" : "Gửi tin nhắn thoại")
    }

    private func requestVoiceDiscard() {
        if env.voiceHaptic.hasRecordingSession && env.voiceHaptic.recordedDuration < 0.15 {
            env.voiceHaptic.cancelRecording()
        } else {
            showDiscardVoiceConfirmation = true
        }
    }

#if USTWO_PREVIEW
    private func applyPreviewComposerState(_ state: String?) {
        withAnimation(.easeOut(duration: 0.18)) {
            showStickerBar = state == "stickers"
        }
        switch state {
        case "picker":
            clearChatMediaDraft()
            showPreviewMediaPicker = true
        case "photo":
            loadPreviewPhoto(referenceScene: true)
        case "video":
            loadPreviewVideo(referenceScene: true)
        case "media":
            showPreviewMediaPicker = false
        default:
            showPreviewMediaPicker = false
            if pendingPhotoData != nil || pendingVideoURL != nil || chatVideoSourceURL != nil {
                clearChatMediaDraft()
            }
        }
    }
#endif

    // MARK: - Sheets & Lightbox

    private var chatInfoSheet: some View {
        let pinned = activePinnedMessages
        let sharedMedia = env.messages.filter {
            ($0.kind == "photo" || $0.kind == "video" || $0.kind == "moment")
                && $0.recalledAt == nil && !$0.isOneTime && $0.mediaId != nil
        }.reversed()

        return NavigationStack {
            List {
                // Meta Messenger-style centered profile + 3 circular quick actions
                Section {
                    VStack(spacing: 12) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 72,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 1.5
                        )
                        VStack(spacing: 3) {
                            Text(env.partnerDisplayLabel)
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }

                        HStack(spacing: 26) {
                            metaInfoQuickAction(icon: "magnifyingglass", title: "Tìm kiếm") {
                                showChatInfoSheet = false
                                showSearch = true
                                isSearchFocused = true
                            }
                            metaInfoQuickAction(icon: "photo.on.rectangle", title: "Album") {
                                showChatInfoSheet = false
                                env.navigateToUs(.albumAndMemoryMap)
                            }
                            metaInfoQuickAction(icon: "lock.shield", title: "Riêng tư") {
                                showChatInfoSheet = false
                                env.navigateToUs(.privacySettings)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                if !sharedMedia.isEmpty {
                    Section("Ảnh & Video trong cuộc trò chuyện (\(sharedMedia.count))") {
                        let cols = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]
                        LazyVGrid(columns: cols, spacing: 4) {
                            ForEach(Array(sharedMedia.prefix(12))) { item in
                                if let mid = item.mediaId {
                                    ChatMediaThumbnailView(mediaId: mid, width: 104, height: 104, isVideo: item.kind == "video") { data in
                                        pendingChatInfoLightboxData = data
                                        showChatInfoSheet = false
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Tin nhắn đã ghim (\(pinned.count))") {
                    if pinned.isEmpty {
                        Text("Nhấn giữ một tin nhắn bất kỳ để ghim lên đầu hội thoại.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(pinned) { msg in
                            HStack(spacing: 10) {
                                Button {
                                    showChatInfoSheet = false
                                    scrollTargetId = msg.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(replyPreviewSnippet(for: msg))
                                            .font(.subheadline)
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(2)
                                        Text(msg.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Task { await togglePin(msg) }
                                } label: {
                                    Text("Bỏ ghim")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Thông tin trò chuyện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { showChatInfoSheet = false }
                        .fontWeight(.semibold)
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }
            .usTwoModalChrome()
        }
    }

    // MARK: - Helpers & Actions

    private func shouldShowTimeDivider(prev: ChatMessageItem?, current: ChatMessageItem) -> Bool {
        guard let prev else { return true }
        return current.createdAt.timeIntervalSince(prev.createdAt) >= 900
    }

    private func isGroupedWithPrevious(prev: ChatMessageItem?, current: ChatMessageItem) -> Bool {
        guard let prev else { return false }
        return prev.senderId == current.senderId && current.createdAt.timeIntervalSince(prev.createdAt) < 300
    }

    private func formatSectionTimestamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "HH:mm"
        let timeStr = fmt.string(from: date)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = fmt.timeZone
        if cal.isDate(date, inSameDayAs: env.clock.now) {
            return "Hôm nay, \(timeStr)"
        }
        return "\(date.formatted(date: .abbreviated, time: .omitted)), \(timeStr)"
    }

    private func formatDuration(_ sec: TimeInterval) -> String {
        let total = max(0, Int(sec.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func deliveryLabel(_ state: MessageDeliveryState) -> String {
        switch state {
        case .pending: return "Đang chờ"
        case .sending: return "Đang gửi"
        case .sent: return "Đã gửi"
        case .delivered: return "Đã nhận"
        case .read: return env.sharingSettings.shareReadReceipts ? "Đã xem" : "Đã gửi"
        case .failed: return "Gửi lỗi"
        }
    }

    /// Updates private per-message views only when the chat is actually visible at the bottom.
    /// Shared read receipts remain separately gated by the user's privacy preference.
    private func markLatestPartnerMessageReadIfPermitted() async {
        guard !env.chatOpenedFromLink else { return }
        guard scenePhase == .active,
              env.appLock.isUnlocked,
              env.selectedTab == .chat,
              isNearBottom,
              !showSearch,
              let couple = env.couple,
              let uid = env.activeUserId,
              let lastPartner = env.messages.last(where: { $0.senderId != uid && $0.recalledAt == nil }) else { return }

        if lastMarkedReadCoupleId != couple.id || lastMarkedReadUserId != uid {
            lastMarkedReadCoupleId = couple.id
            lastMarkedReadUserId = uid
            lastMarkedReadSeq = 0
        }
        guard lastPartner.seq > lastMarkedReadSeq || env.unreadChatCount > 0 else { return }
        do {
            guard let remaining = try await env.markVisibleChatRead(
                coupleId: couple.id, userId: uid, throughSeq: lastPartner.seq
            ) else { return }
            lastMarkedReadSeq = max(lastMarkedReadSeq, lastPartner.seq)
            env.unreadChatCount = remaining
        } catch {
            return
        }
        if env.sharingSettings.shareReadReceipts {
            try? await env.gateway.markMessageRead(messageId: lastPartner.id)
        }
    }

    private func toggleVoicePlayback(for msg: ChatMessageItem) async {
        guard let mediaId = msg.mediaId else {
            // Preview sample voice without audio blob toggles clean simulated playback hint
            UsTwoHaptics.light()
            return
        }
        if let data = await env.loadMediaData(mediaId: mediaId) {
            env.voiceHaptic.toggleMessagePlayback(messageId: msg.id, data: data)
            if let playbackError = env.voiceHaptic.playbackError {
                chatErrorMessage = playbackError
            }
        } else {
            chatErrorMessage = "Không tải được đoạn thoại này."
        }
    }

    private func sendTextMessage() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let rawText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else { return }
        draftText = ""
        let replyMsg = env.replyingToMessage
        env.replyingToMessage = nil

        // Synthetic moment / topic references ("moment-ref:", "daily-q:", "game-topic:") have no row in public.messages -> avoid FK violation.
        // Also never attach a reply FK to an unconfirmed or recalled message.
        let isSyntheticMomentRef = replyMsg?.clientMessageId.hasPrefix("moment-ref:") == true
            || replyMsg?.clientMessageId.hasPrefix("moment-linked:") == true
        let isSyntheticTopicRef = replyMsg?.clientMessageId.hasPrefix("daily-q:") == true
            || replyMsg?.clientMessageId.hasPrefix("game-topic:") == true
        let isConfirmedReply = replyMsg.map { candidate in
            let latest = env.messages.first(where: { $0.id == candidate.id }) ?? candidate
            return latest.recalledAt == nil
                && latest.deliveryState != .pending
                && latest.deliveryState != .sending
                && latest.deliveryState != .failed
        } ?? false
        let replyId: UUID? = (isSyntheticMomentRef || isSyntheticTopicRef || !isConfirmedReply) ? nil : replyMsg?.id
        let text: String = {
            if let ref = replyMsg,
               isMomentReplyTarget(ref),
               let mediaId = ref.mediaId {
                return MomentReplyPayload.encode(
                    momentId: ref.momentId ?? ref.id,
                    mediaId: mediaId,
                    isVideo: isVideoMomentReference(ref),
                    momentSenderId: ref.senderId,
                    replyText: rawText
                )
            }
            if isSyntheticTopicRef, let ref = replyMsg,
               let topic = ref.body?.trimmingCharacters(in: .whitespacesAndNewlines), !topic.isEmpty {
                return "💬 \(topic)\n\(rawText)"
            }
            guard isSyntheticMomentRef, let ref = replyMsg else { return rawText }
            let cleanTitle = StyledCaption.parse(ref.body)?.text ?? ref.body ?? "Khoảnh khắc"
            if cleanTitle != "Khoảnh khắc" && !cleanTitle.isEmpty {
                return "Trả lời khoảnh khắc \"\(cleanTitle)\": \(rawText)"
            }
            return "Trả lời khoảnh khắc: \(rawText)"
        }()

        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "text",
            body: text,
            replyTo: replyId
        )
        let pos = env.nextOptimisticMessagePosition()
        let optimistic = ChatMessageItem(
            id: UUID(), seq: pos.seq, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "text", body: text, mediaId: nil, momentId: nil,
            replyToMessageId: replyId, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil,
            scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: pos.createdAt
        )
        env.mergeMessages([optimistic])

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
            chatErrorMessage = "Chưa gửi được tin nhắn: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func metaInfoQuickAction(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(Circle())
                Text(title)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func sendQuickHeart() async {
        draftText = "❤️"
        await sendTextMessage()
    }

    private func sendSticker(key: String) async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let sticker = ChatStickerCatalog.sticker(forKey: key) else { return }
        chatErrorMessage = nil
        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            chatErrorMessage = target.error
            return
        }

        let outbox: OutboxItem
        do {
            outbox = try env.syncEngine.enqueueMessageDurably(
                coupleId: couple.id,
                senderId: uid,
                kind: "sticker",
                body: nil,
                replyTo: target.id,
                stickerKey: sticker.key
            )
        } catch {
            chatErrorMessage = "Chưa lưu được nhãn dán. Thử lại nhé."
            return
        }

        let pos = env.nextOptimisticMessagePosition()
        let optimistic = ChatMessageItem(
            id: UUID(), seq: pos.seq, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "sticker", body: nil, mediaId: nil, momentId: nil,
            replyToMessageId: target.id, stickerKey: sticker.key, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil,
            scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: pos.createdAt
        )
        env.mergeMessages([optimistic])
        if let reply, env.replyingToMessage?.clientMessageId == reply.clientMessageId {
            env.replyingToMessage = nil
        }
        showStickerBar = false
        UsTwoHaptics.light()

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
            chatErrorMessage = "Chưa gửi được nhãn dán: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func resolveReplyTarget(_ reply: ChatMessageItem?) -> (id: UUID?, error: String?) {
        guard let reply else { return (nil, nil) }
        guard !reply.clientMessageId.hasPrefix("moment-ref:")
                && !reply.clientMessageId.hasPrefix("moment-linked:")
                && !reply.clientMessageId.hasPrefix("daily-q:")
                && !reply.clientMessageId.hasPrefix("game-topic:") else {
            return (nil, "Hãy bỏ liên kết chủ đề trước khi gửi nhãn dán hoặc tin thoại.")
        }
        guard let current = env.messages.first(where: { $0.id == reply.id }),
              current.clientMessageId == reply.clientMessageId,
              current.recalledAt == nil,
              current.deliveryState == .sent || current.deliveryState == .delivered || current.deliveryState == .read else {
            return (nil, "Tin đang trả lời không còn khả dụng. Bỏ liên kết rồi thử lại nhé.")
        }
        return (reply.id, nil)
    }

    private func beginVoiceRecording() {
        showStickerBar = false
        dismissChatKeyboard()
        let requestId = UUID()
        activeVoiceRequestId = requestId
        Task {
            let started = await env.voiceHaptic.startRecording()
            guard activeVoiceRequestId == requestId, env.selectedTab == .chat else {
                if env.voiceHaptic.hasRecordingSession { _ = await env.voiceHaptic.finishRecording() }
                return
            }
            activeVoiceRequestId = nil
            if !started {
                voiceAlert = env.voiceHaptic.micDenied ? .microphonePermission : .recorderFailure
            }
        }
    }

    @ViewBuilder
    private var chatMediaComposerSheetContent: some View {
#if USTWO_PREVIEW
        if showPreviewMediaPicker {
            previewChatMediaPickerSheet
        } else {
            activeChatMediaComposer
        }
#else
        activeChatMediaComposer
#endif
    }

    @ViewBuilder
    private var activeChatMediaComposer: some View {
        if isProcessingChatVideo && pendingPhotoData == nil && pendingVideoURL == nil {
            chatMediaPreparationSheet
        } else if pendingPhotoData == nil && pendingVideoURL == nil, let chatMediaPreparationError {
            chatMediaFailureSheet(chatMediaPreparationError)
        } else if showChatPhotoCropper, let cropSource = pendingPhotoData ?? originalPendingPhotoData {
            ChatPhotoCropEditorView(
                sourceData: cropSource,
                originalData: originalPendingPhotoData ?? cropSource,
                onCancel: { showChatPhotoCropper = false },
                onApply: { croppedData, didEdit in
                    pendingPhotoData = croppedData
                    chatPhotoWasCropped = didEdit
                    showChatPhotoCropper = false
                }
            )
            .interactiveDismissDisabled(true)
        } else if showChatVideoTrim, let sourceURL = chatVideoSourceURL {
            VideoTrimEditorView(
                sourceURL: sourceURL,
                initialStartTime: chatVideoTrimStart,
                initialEndTime: chatVideoTrimEnd,
                preserveAspectRatio: true,
                maxDurationSeconds: nil,
                initiallyMuted: true,
                dismissOnComplete: false,
                onCancel: { showChatVideoTrim = false },
                dismissOnCancel: false
            ) { processed, selection in
                let outputURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ustwo_chat_trim_\(UUID().uuidString.lowercased()).mp4")
                do {
                    try processed.mp4Data.write(to: outputURL, options: [.atomic, .completeFileProtection])
                    if let oldURL = pendingVideoURL, oldURL != chatVideoSourceURL { try? FileManager.default.removeItem(at: oldURL) }
                    pendingVideoData = processed.mp4Data
                    pendingVideoURL = outputURL
                    chatVideoTrimStart = selection.startTime
                    chatVideoTrimEnd = selection.endTime
                    chatVideoTrimWasEdited = abs(selection.startTime) > 0.02 || abs(selection.endTime - chatVideoDefaultTrimEnd) > 0.02
                    showChatVideoTrim = false
                    chatErrorMessage = nil
                } catch {
                    try? FileManager.default.removeItem(at: outputURL)
                    chatErrorMessage = "Chưa lưu được đoạn video. Hãy thử lại."
                    showChatVideoTrim = false
                }
            }
            .interactiveDismissDisabled(true)
        } else {
            chatPhotoComposerSheet
        }
    }

#if USTWO_PREVIEW
    private var previewChatMediaPickerSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Button { loadPreviewPhoto(referenceScene: false) } label: {
                        previewMediaTile(resource: "T10PreviewPhotoCat", kind: "Ảnh", duration: nil)
                    }
                    .accessibilityLabel("Chọn ảnh mèo mẫu")

                    Button { loadPreviewVideo(referenceScene: false) } label: {
                        previewMediaTile(resource: "T10PreviewVideoCoffee", kind: "Video", duration: "0:12")
                    }
                    .accessibilityLabel("Chọn video cà phê mẫu, 12 giây")
                }
                .padding(12)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle("Chọn ảnh hoặc video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { clearChatMediaDraft() }
                }
            }
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
        }
        .preferredColorScheme(.light)
    }

    private func previewMediaTile(resource: String, kind: String, duration: String?) -> some View {
        let thumbnailName = duration == nil ? resource : "T10PreviewVideoCoffee"
        let image = Bundle.main.url(forResource: thumbnailName, withExtension: "jpg")
            .flatMap { UIImage(contentsOfFile: $0.path) }

        return ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    UsTwoTheme.surfaceElevated
                }
            }
            .frame(height: 176)
            .frame(maxWidth: .infinity)
            .clipped()

            HStack(spacing: 5) {
                if duration != nil { Image(systemName: "play.fill") }
                Text(duration ?? kind)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(9)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func loadPreviewPhoto(referenceScene: Bool) {
        clearChatMediaDraft()
        guard let url = Bundle.main.url(forResource: "T10PreviewPhotoCat", withExtension: "jpg"),
              let data = try? Data(contentsOf: url), !data.isEmpty else {
            chatMediaPreparationError = "Chưa tải được ảnh mẫu. Hãy thử lại."
            env.previewChatComposerState = "media"
            return
        }
        selectedChatMediaRequestId = UUID()
        pendingPhotoData = data
        originalPendingPhotoData = data
        chatPhotoWasCropped = false
        showChatPhotoCropper = false
        pendingPhotoCaption = referenceScene ? "Bé ngủ quên rồi nè" : ""
        showPreviewMediaPicker = false
        env.previewChatComposerState = "media"
    }

    private func loadPreviewVideo(referenceScene: Bool) {
        clearChatMediaDraft()
        guard let source = Bundle.main.url(forResource: "T10PreviewVideoCoffee", withExtension: "mp4") else {
            chatMediaPreparationError = "Chưa tải được video mẫu. Hãy thử lại."
            env.previewChatComposerState = "media"
            return
        }
        let requestId = UUID()
        selectedChatMediaRequestId = requestId
        isProcessingChatVideo = true
        showPreviewMediaPicker = false
        env.previewChatComposerState = "media"

        let copiedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_preview_chat_\(requestId.uuidString.lowercased()).mp4")
        do {
            try FileManager.default.copyItem(at: source, to: copiedURL)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: copiedURL.path)
            let asset = AVURLAsset(url: copiedURL)
            Task {
                do {
                    let durationTime = try await asset.load(.duration)
                    let duration = durationTime.seconds
                    guard selectedChatMediaRequestId == requestId,
                          duration.isFinite, duration >= 0.2 else {
                        try? FileManager.default.removeItem(at: copiedURL)
                        if selectedChatMediaRequestId == requestId {
                            isProcessingChatVideo = false
                            chatMediaPreparationError = "Video mẫu không hợp lệ. Hãy chọn lại."
                        }
                        return
                    }
                    chatVideoSourceURL = copiedURL
                    pendingVideoURL = copiedURL
                    chatVideoSourceDuration = duration
                    chatVideoTrimStart = 0
                    chatVideoTrimEnd = min(duration, 12)
                    chatVideoDefaultTrimEnd = min(duration, 12)
                    chatVideoTrimWasEdited = false
                    pendingPhotoCaption = referenceScene ? "Hẹn cà phê chiều mai nhé" : ""
                    isProcessingChatVideo = false
                } catch {
                    try? FileManager.default.removeItem(at: copiedURL)
                    guard selectedChatMediaRequestId == requestId else { return }
                    isProcessingChatVideo = false
                    chatMediaPreparationError = "Chưa tải được video mẫu. Hãy thử lại."
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: copiedURL)
            guard selectedChatMediaRequestId == requestId else { return }
            isProcessingChatVideo = false
            chatMediaPreparationError = "Chưa sao chép được video mẫu. Hãy thử lại."
            env.previewChatComposerState = "media"
        }
    }
#endif

    private var chatPhotoComposerSheet: some View {
        let isVideo = pendingVideoURL != nil || chatVideoSourceURL != nil
        return NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if isProcessingChatVideo {
                        HStack(spacing: 10) {
                            ProgressView().tint(UsTwoTheme.accent)
                            Text("Đang chuẩn bị media…")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Spacer()
                            Button("Hủy") { cancelChatMediaPreparation() }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .padding(.horizontal, 12)
                        .background(UsTwoTheme.quoteSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if let chatMediaPreparationError {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(chatMediaPreparationError)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 14) {
                                Button("Thử lại") { retryChatMediaPreparation() }
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(minHeight: 40)
                                PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                                    Text("Chọn lại")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(minHeight: 40)
                                }
                            }
                        }
                    }
                    if let chatErrorMessage, chatMediaPreparationError == nil {
                        Text(chatErrorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 10) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 44,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 1
                        )
                        Text(env.partnerDisplayLabel)
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                    }
                    .padding(.bottom, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(UsTwoTheme.divider).frame(height: 1) }

                    if let reply = env.replyingToMessage {
                        HStack(spacing: 8) {
                            if reply.recalledAt == nil && !reply.isOneTime, let mediaId = reply.mediaId {
                                ChatMediaThumbnailView(mediaId: mediaId, width: 32, height: 38, isVideo: isVideoMomentReference(reply)) { _ in }
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .allowsHitTesting(false)
                            } else {
                                Image(systemName: "arrowshape.turn.up.left")
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Đang trả lời \(reply.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(replyPreviewSnippet(for: reply))
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Button { env.replyingToMessage = nil } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Bỏ liên kết trả lời")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(UsTwoTheme.quoteSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let videoURL = pendingVideoURL ?? chatVideoSourceURL {
                        let isTrimmedOutput = pendingVideoURL != nil && pendingVideoURL != chatVideoSourceURL
                        let previewStart = isTrimmedOutput ? 0 : chatVideoTrimStart
                        let previewEnd = isTrimmedOutput
                            ? max(0.2, chatVideoTrimEnd - chatVideoTrimStart)
                            : chatVideoTrimEnd
                        ChatMediaVideoPreview(
                            url: videoURL,
                            startTime: previewStart,
                            endTime: previewEnd,
                            externalScrubTime: isTrimmedOutput ? nil : chatVideoScrubPreviewTime
                        )
                    } else if let data = pendingPhotoData, let image = UIImage(data: data) {
                        VStack(spacing: 10) {
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: 360)
                                    .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                                // Messenger-style dedicated Crop button right on the photo preview
                                Button {
                                    UsTwoHaptics.light()
                                    chatCaptionEditor?.resignFirstResponder()
                                    showChatPhotoCropper = true
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "crop")
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text("Cắt ảnh")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.black.opacity(0.62), in: Capsule())
                                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                                .padding(10)
                                .disabled(isSendingPhoto || isProcessingChatVideo)
                                .accessibilityLabel("Cắt ảnh theo ý muốn")
                            }

                            HStack(spacing: 8) {
                                Button {
                                    UsTwoHaptics.light()
                                    if let rotated = CameraMediaProcessor.rotate90Clockwise(imageData: data, quality: 0.90) {
                                        pendingPhotoData = rotated
                                        chatPhotoWasCropped = true
                                    }
                                } label: {
                                    Label("Xoay", systemImage: "rotate.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(UsTwoTheme.surfaceElevated, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(isSendingPhoto || isProcessingChatVideo)

                                if chatPhotoWasCropped, let original = originalPendingPhotoData {
                                    Button {
                                        UsTwoHaptics.light()
                                        pendingPhotoData = original
                                        chatPhotoWasCropped = false
                                    } label: {
                                        Label("Ảnh gốc", systemImage: "arrow.uturn.backward")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(UsTwoTheme.surfaceElevated, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSendingPhoto || isProcessingChatVideo)
                                }

                                Spacer()
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 8) {
                        ZStack(alignment: .topLeading) {
                            if pendingPhotoCaption.isEmpty {
                                Text("Thêm lời nhắn…")
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .padding(.top, 14)
                                    .padding(.leading, 2)
                                    .allowsHitTesting(false)
                            }
                            ChatCaptionEditor(text: $pendingPhotoCaption, editor: $chatCaptionEditor)
                                .frame(minHeight: 48, maxHeight: 104)
                        }
                        .frame(maxWidth: .infinity)
                        Button {
                            showChatCaptionEmojiPicker.toggle()
                        } label: {
                            Image(systemName: "face.smiling")
                                .font(.system(size: 21))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 44, height: 48)
                        }
                        .accessibilityLabel(showChatCaptionEmojiPicker ? "Đóng bộ chọn emoji" : "Chèn emoji vào lời nhắn")
                    }
                        .padding(.horizontal, 14)
                        .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if showChatCaptionEmojiPicker {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(["❤️", "🥰", "😂", "😊", "😍", "🥹", "😘", "✨", "☕️", "🐱"], id: \.self) { emoji in
                                    Button(emoji) { insertChatCaptionEmoji(emoji) }
                                        .font(.system(size: 25))
                                        .frame(width: 40, height: 44)
                                        .accessibilityLabel("Chèn emoji \(emoji)")
                                }
                            }
                            .padding(.horizontal, 4)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if isVideo {
                        if let sourceURL = chatVideoSourceURL {
                            ChatVideoTimelineControl(
                                sourceURL: sourceURL,
                                duration: chatVideoSourceDuration,
                                startTime: $chatVideoTrimStart,
                                endTime: $chatVideoTrimEnd,
                                wasEdited: $chatVideoTrimWasEdited,
                                onScrubFrame: { seconds in
                                    if pendingVideoURL != chatVideoSourceURL {
                                        invalidateChatVideoExportForNewRange()
                                    }
                                    chatVideoScrubPreviewTime = seconds
                                },
                                onScrubEnded: {
                                    chatVideoScrubPreviewTime = nil
                                },
                                onSelectionChanged: invalidateChatVideoExportForNewRange
                            )
                        }
                        Button {
                            showChatVideoTrim = true
                        } label: {
                            Label("Xem thử và chỉnh đoạn", systemImage: "scissors")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }

                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 14)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                UsTwoPrimaryButton(isVideo ? "Gửi video" : "Gửi ảnh", isLoading: isSendingPhoto || isProcessingChatVideo) {
                    Task { await sendPendingChatPhoto() }
                }
                .disabled(isProcessingChatVideo || (pendingPhotoData == nil && chatVideoSourceURL == nil))
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .background(UsTwoTheme.background)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        if chatMediaIsDirty { showDiscardChatMediaConfirmation = true }
                        else { clearChatMediaDraft() }
                    }
                    .disabled(isSendingPhoto)
                }
                ToolbarItem(placement: .principal) {
                    Text(isVideo ? "Gửi video" : "Gửi ảnh")
                        .font(UsTwoTheme.editorialTitle(21))
                        .foregroundStyle(UsTwoTheme.accent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                        Text("Chọn lại")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(isSendingPhoto || isProcessingChatVideo)
                }
            }
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .interactiveDismissDisabled(chatMediaIsDirty || isSendingPhoto || isProcessingChatVideo)
            .confirmationDialog("Bỏ thay đổi?", isPresented: $showDiscardChatMediaConfirmation, titleVisibility: .visible) {
                Button("Tiếp tục chỉnh sửa", role: .cancel) { }
                Button("Bỏ thay đổi", role: .destructive) { clearChatMediaDraft() }
            } message: {
                Text("Lời nhắn, ảnh hoặc đoạn video đã chỉnh sẽ bị bỏ. Bản nháp tin nhắn trong Chat vẫn được giữ.")
            }
        }
    }

    private func insertChatCaptionEmoji(_ emoji: String) {
        if let editor = chatCaptionEditor {
            editor.insertText(emoji)
            editor.becomeFirstResponder()
        } else {
            pendingPhotoCaption.append(emoji)
        }
    }

    private func invalidateChatVideoExportForNewRange() {
        if let outputURL = pendingVideoURL, outputURL != chatVideoSourceURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
        pendingVideoURL = chatVideoSourceURL
        pendingVideoData = nil
    }

    private var chatMediaPreparationSheet: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large).tint(UsTwoTheme.accent)
            Text("Đang tải media…")
                .font(UsTwoTheme.editorialTitle(22))
                .foregroundStyle(UsTwoTheme.textPrimary)
            Text("Ảnh hoặc video sẽ được chuẩn bị an toàn trước khi mở màn hình gửi.")
                .font(.body)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Hủy") { cancelChatMediaPreparation() }
                .font(.body.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(minWidth: 100, minHeight: 48)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UsTwoTheme.background.ignoresSafeArea())
        .interactiveDismissDisabled()
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.light)
    }

    private func chatMediaFailureSheet(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(UsTwoTheme.accent)
            Text(message)
                .font(UsTwoTheme.editorialTitle(21))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Hủy") { clearChatMediaDraft() }
                    .font(.body.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                Button("Thử lại") { retryChatMediaPreparation() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                Text("Chọn media khác")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(UsTwoTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UsTwoTheme.background.ignoresSafeArea())
        .interactiveDismissDisabled()
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.light)
    }

    private func cancelChatMediaPreparation() {
        selectedChatMediaRequestId = UUID()
        isProcessingChatVideo = false
        pendingSelectedPhoto = nil
        selectedPhoto = nil
        chatMediaPreparationError = nil
    }

    private func retryChatMediaPreparation() {
        guard let item = pendingSelectedPhoto else { return }
        let requestId = UUID()
        selectedChatMediaRequestId = requestId
        chatMediaPreparationError = nil
        isProcessingChatVideo = true
        Task { await prepareSelectedChatPhoto(item: item, requestId: requestId) }
    }

    private var chatMediaIsDirty: Bool {
        ChatMediaDraftPolicy.isDirty(
            caption: pendingPhotoCaption,
            oneTime: false,
            videoRangeChanged: chatVideoTrimWasEdited
        ) || chatPhotoWasCropped
    }

    private func installCapturedChatPhoto(rawData: Data) async {
        let requestId = UUID()
        selectedChatMediaRequestId = requestId
        isProcessingChatVideo = true
        chatMediaPreparationError = nil
        chatErrorMessage = nil
        defer { if selectedChatMediaRequestId == requestId { isProcessingChatVideo = false } }

        let processed = await Task.detached(priority: .userInitiated) {
            CameraMediaProcessor.sanitizeAndCompress(imageData: rawData, maxDimension: 3072, quality: 0.94)
        }.value
        guard selectedChatMediaRequestId == requestId else { return }
        guard let processed else {
            chatMediaPreparationError = "Không thể xử lý ảnh vừa chụp. Hãy thử chụp lại."
            chatErrorMessage = chatMediaPreparationError
            return
        }
        discardCurrentChatMediaFiles()
        pendingPhotoData = processed.fullJpegData
        originalPendingPhotoData = processed.fullJpegData
        chatPhotoWasCropped = false
        showChatPhotoCropper = false
        pendingVideoURL = nil
        pendingVideoData = nil
        chatVideoSourceURL = nil
        chatVideoSourceDuration = 0
        chatVideoTrimStart = 0
        chatVideoTrimEnd = 0
        chatVideoDefaultTrimEnd = 0
        chatVideoTrimWasEdited = false
        chatVideoScrubPreviewTime = nil
        pendingPhotoCaption = ""
        chatMediaPreparationError = nil
    }

    private func installCapturedChatVideo(sourceURL: URL, duration: Double) async {
        let requestId = UUID()
        selectedChatMediaRequestId = requestId
        isProcessingChatVideo = true
        chatMediaPreparationError = nil
        chatErrorMessage = nil
        defer { if selectedChatMediaRequestId == requestId { isProcessingChatVideo = false } }

        let protectedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_chat_cam_\(requestId.uuidString.lowercased()).mov")
        do {
            try FileManager.default.copyItem(at: sourceURL, to: protectedURL)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: protectedURL.path)
            try? FileManager.default.removeItem(at: sourceURL)
        } catch {
            try? FileManager.default.removeItem(at: protectedURL)
            try? FileManager.default.removeItem(at: sourceURL)
            if selectedChatMediaRequestId == requestId {
                chatMediaPreparationError = "Không thể chuẩn bị video vừa quay. Hãy thử lại."
                chatErrorMessage = chatMediaPreparationError
            }
            return
        }

        let measured = await CameraMediaProcessor.videoDurationSeconds(inputURL: protectedURL) ?? duration
        guard selectedChatMediaRequestId == requestId else {
            try? FileManager.default.removeItem(at: protectedURL)
            return
        }
        guard measured.isFinite, measured >= 0.2 else {
            try? FileManager.default.removeItem(at: protectedURL)
            chatMediaPreparationError = "Video vừa quay quá ngắn. Hãy quay ít nhất 1 giây."
            chatErrorMessage = chatMediaPreparationError
            return
        }

        discardCurrentChatMediaFiles()
        pendingPhotoData = nil
        pendingVideoURL = protectedURL
        pendingVideoData = nil
        chatVideoSourceURL = protectedURL
        chatVideoSourceDuration = measured
        chatVideoTrimStart = 0
        chatVideoTrimEnd = measured
        chatVideoDefaultTrimEnd = measured
        chatVideoTrimWasEdited = false
        chatVideoScrubPreviewTime = nil
        pendingPhotoCaption = ""
        chatMediaPreparationError = nil
    }

    private func prepareSelectedChatPhoto(item: PhotosPickerItem, requestId: UUID) async {
        defer {
            if selectedChatMediaRequestId == requestId { selectedPhoto = nil }
        }
        guard selectedChatMediaRequestId == requestId else { return }
        isProcessingChatVideo = true
        chatErrorMessage = nil
        defer { if selectedChatMediaRequestId == requestId { isProcessingChatVideo = false } }

        let isVideoItem = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
        let hadExistingDraft = pendingPhotoData != nil || pendingVideoURL != nil
        if isVideoItem {
            var pickedURL: URL?
            do {
                guard let picked = try await item.loadTransferable(type: ChatPickedVideoTransferable.self) else {
                    throw ChatMediaSelectionError.unavailable
                }
                pickedURL = picked.url
                guard selectedChatMediaRequestId == requestId else {
                    try? FileManager.default.removeItem(at: picked.url)
                    return
                }
                let asset = AVURLAsset(url: picked.url)
                guard let durationCM = try? await asset.load(.duration),
                      durationCM.seconds.isFinite, durationCM.seconds >= 0.2,
                      let videoTracks = try? await asset.loadTracks(withMediaType: .video),
                      !videoTracks.isEmpty else {
                    throw ChatMediaSelectionError.invalidVideo
                }
                let duration = durationCM.seconds
                let attributes = try FileManager.default.attributesOfItem(atPath: picked.url.path)
                let byteCount = (attributes[.size] as? NSNumber)?.intValue ?? 0
                guard FileManager.default.fileExists(atPath: picked.url.path), byteCount > 0 else {
                    throw ChatMediaSelectionError.unavailable
                }
                guard selectedChatMediaRequestId == requestId else {
                    try? FileManager.default.removeItem(at: picked.url)
                    return
                }

                discardCurrentChatMediaFiles()
                pendingPhotoData = nil
                originalPendingPhotoData = nil
                chatPhotoWasCropped = false
                showChatPhotoCropper = false
                pendingVideoURL = picked.url
                pendingVideoData = nil
                chatVideoSourceURL = picked.url
                chatVideoSourceDuration = duration
                chatVideoTrimStart = 0
                chatVideoTrimEnd = duration
                chatVideoDefaultTrimEnd = duration
                chatVideoTrimWasEdited = false
                chatVideoScrubPreviewTime = nil
                if !hadExistingDraft { pendingPhotoCaption = "" }
                chatMediaPreparationError = nil
                pendingSelectedPhoto = nil
                pickedURL = nil
            } catch {
                if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
                if selectedChatMediaRequestId == requestId {
                    chatMediaPreparationError = "Không thể tải video này. Hãy thử lại hoặc chọn video khác."
                    chatErrorMessage = chatMediaPreparationError
                }
            }
            return
        }

        var pickedURL: URL?
        do {
            guard let picked = try await item.loadTransferable(type: ChatPickedPhotoTransferable.self) else {
                throw ChatMediaSelectionError.unavailable
            }
            pickedURL = picked.url
            guard selectedChatMediaRequestId == requestId else {
                try? FileManager.default.removeItem(at: picked.url)
                return
            }
            let sourceURL = picked.url
            let processed = try await Task.detached(priority: .userInitiated) {
                let source = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
                guard let result = CameraMediaProcessor.sanitizeAndCompress(imageData: source, maxDimension: 3072, quality: 0.94) else {
                    throw ChatMediaSelectionError.invalidPhoto
                }
                return result
            }.value
            guard selectedChatMediaRequestId == requestId else {
                try? FileManager.default.removeItem(at: picked.url)
                return
            }
            discardCurrentChatMediaFiles()
            pendingPhotoData = processed.fullJpegData
            originalPendingPhotoData = processed.fullJpegData
            chatPhotoWasCropped = false
            showChatPhotoCropper = false
            pendingVideoURL = nil
            pendingVideoData = nil
            chatVideoSourceURL = nil
            chatVideoSourceDuration = 0
            chatVideoTrimStart = 0
            chatVideoTrimEnd = 0
            chatVideoDefaultTrimEnd = 0
            chatVideoTrimWasEdited = false
            chatVideoScrubPreviewTime = nil
            if !hadExistingDraft { pendingPhotoCaption = "" }
            chatMediaPreparationError = nil
            pendingSelectedPhoto = nil
            if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
        } catch {
            if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
            if selectedChatMediaRequestId == requestId {
                chatMediaPreparationError = "Chưa tải được ảnh. Hãy thử lại hoặc chọn ảnh khác."
                chatErrorMessage = chatMediaPreparationError
            }
        }
    }

    private func discardCurrentChatMediaFiles() {
        if let previewURL = pendingVideoURL, previewURL != chatVideoSourceURL {
            try? FileManager.default.removeItem(at: previewURL)
        }
        if let sourceURL = chatVideoSourceURL {
            try? FileManager.default.removeItem(at: sourceURL)
        } else if let videoURL = pendingVideoURL {
            try? FileManager.default.removeItem(at: videoURL)
        }
    }

    private func clearChatMediaDraft() {
        selectedChatMediaRequestId = UUID()
#if USTWO_PREVIEW
        showPreviewMediaPicker = false
#endif
        chatCaptionEditor?.resignFirstResponder()
        chatCaptionEditor = nil
        showChatCaptionEmojiPicker = false
        isProcessingChatVideo = false
        showChatVideoTrim = false
        discardCurrentChatMediaFiles()
        pendingPhotoData = nil
        originalPendingPhotoData = nil
        chatPhotoWasCropped = false
        showChatPhotoCropper = false
        pendingVideoURL = nil
        pendingVideoData = nil
        chatVideoSourceURL = nil
        chatVideoSourceDuration = 0
        chatVideoTrimStart = 0
        chatVideoTrimEnd = 0
        chatVideoDefaultTrimEnd = 0
        chatVideoTrimWasEdited = false
        chatVideoScrubPreviewTime = nil
        pendingPhotoCaption = ""
        pendingSelectedPhoto = nil
        selectedPhoto = nil
        chatMediaPreparationError = nil
        chatErrorMessage = nil
    }

    private func sendPendingChatPhoto() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        guard !isSendingPhoto, !isProcessingChatVideo else { return }
        isSendingPhoto = true
        chatErrorMessage = nil
        defer { isSendingPhoto = false }

        let trimmed = pendingPhotoCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ChatMediaDraftPolicy.isCaptionWithinLimit(trimmed) else {
            chatErrorMessage = "Lời nhắn không được vượt quá 4.000 ký tự. Nội dung vẫn được giữ lại."
            return
        }

        let isVideo = chatVideoSourceURL != nil
        let kind = isVideo ? "video" : "photo"
        guard isVideo ? (chatVideoSourceURL != nil) : (pendingPhotoData != nil) else { return }
        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            chatErrorMessage = target.error
            return
        }
        let requestId = selectedChatMediaRequestId
        let oneTime = false

        var mediaData: Data?
        if isVideo {
            if let pendingVideoData {
                mediaData = pendingVideoData
            } else if let sourceURL = chatVideoSourceURL {
                let start = max(0, chatVideoTrimStart)
                let end = min(chatVideoSourceDuration, chatVideoTrimEnd)
                guard start.isFinite, end.isFinite, end - start >= 0.2 else {
                    chatErrorMessage = "Đoạn video không hợp lệ. Hãy chọn lại đoạn muốn gửi."
                    return
                }
                let range = CMTimeRange(
                    start: CMTime(seconds: start, preferredTimescale: 600),
                    duration: CMTime(seconds: end - start, preferredTimescale: 600)
                )
                guard let processed = await CameraMediaProcessor.processVideo(
                    inputURL: sourceURL,
                    selectedTimeRange: range,
                    maxDurationSeconds: nil,
                    preserveAspectRatio: true
                ), CameraMediaProcessor.isMP4VideoData(processed.mp4Data),
                   processed.durationSeconds.isFinite, processed.durationSeconds > 0 else {
                    chatErrorMessage = "Video quá lớn (vượt giới hạn 25 MB) hoặc chưa thể xuất. Hãy cắt đoạn ngắn hơn."
                    return
                }
                mediaData = processed.mp4Data
            }
        } else {
            mediaData = pendingPhotoData
        }
        guard let mediaData, !mediaData.isEmpty,
              ChatMediaDraftPolicy.mayCommit(
                  requestId: requestId,
                  currentRequestId: selectedChatMediaRequestId,
                  coupleId: couple.id,
                  currentCoupleId: env.couple?.id,
                  senderId: uid,
                  currentSenderId: env.activeUserId
              ) else {
            chatErrorMessage = "Phiên Chat đã thay đổi. Hãy mở lại media trước khi gửi."
            return
        }
        if isVideo && !CameraMediaProcessor.isMP4VideoData(mediaData) {
            chatErrorMessage = "Tệp video không hợp lệ. Hãy chọn lại video."
            return
        }

        let filename = "chat_\(UUID().uuidString.lowercased()).\(isVideo ? "mp4" : "jpg")"
        let outbox: OutboxItem
        do {
            let mediaStore = env.mediaStore
            try await Task.detached(priority: .utility) {
                try mediaStore.writeProtectedData(mediaData, filename: filename)
            }.value
            guard ChatMediaDraftPolicy.mayCommit(
                requestId: requestId,
                currentRequestId: selectedChatMediaRequestId,
                coupleId: couple.id,
                currentCoupleId: env.couple?.id,
                senderId: uid,
                currentSenderId: env.activeUserId
            ) else {
                env.mediaStore.remove(filename: filename)
                chatErrorMessage = "Phiên Chat đã thay đổi. Hãy mở lại media trước khi gửi."
                return
            }
            outbox = try env.syncEngine.enqueueMessageDurably(
                coupleId: couple.id,
                senderId: uid,
                kind: kind,
                body: trimmed.isEmpty ? nil : trimmed,
                localMediaFilename: filename,
                replyTo: target.id,
                isOneTime: oneTime
            )
        } catch {
            env.mediaStore.remove(filename: filename)
            chatErrorMessage = "Chưa lưu được media. Hãy thử lại; nội dung và trả lời vẫn được giữ."
            return
        }

        let pos = env.nextOptimisticMessagePosition()
        var optimistic = ChatMessageItem(
            id: UUID(), seq: pos.seq, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: kind, body: trimmed.isEmpty ? nil : trimmed,
            mediaId: nil, momentId: nil, replyToMessageId: target.id, stickerKey: nil,
            isPinned: false, isFavorite: false, isOneTime: oneTime, disappearAfterSeconds: nil,
            expiresAt: nil, scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: pos.createdAt
        )
        env.mergeMessages([optimistic])
        if let reply, env.replyingToMessage?.clientMessageId == reply.clientMessageId {
            env.replyingToMessage = nil
        }
        clearChatMediaDraft()

        // If the account or pair switched while the user was confirming the send,
        // leave the durable item queued for its original owner and do not dispatch it
        // with the now-current Supabase session.
        guard env.couple?.id == couple.id, env.activeUserId == uid else { return }

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            optimistic.deliveryState = .failed
            env.mergeMessages([optimistic])
            chatErrorMessage = "Chưa gửi được media: \(reason)"
        } else {
            if env.couple?.id == couple.id && env.activeUserId == uid {
                await env.refreshDelta()
            }
        }
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        chatErrorMessage = nil
        let voice = env.voiceHaptic
        if voice.hasRecordingSession, !(await voice.finishRecording()) {
            voiceAlert = .recorderFailure
            return
        }
        guard let url = voice.recordedFileURL else { return }

        let data: Data
        do {
            data = try await Task.detached(priority: .utility) { try Data(contentsOf: url) }.value
        } catch {
            chatErrorMessage = "Chưa lưu được bản ghi. Hãy thử lại."
            return
        }
        guard !data.isEmpty,
              let actualSeconds = await VoiceAndHapticService.audioDuration(for: url),
              VoiceRecordingPolicy.isValidDuration(actualSeconds) else {
            chatErrorMessage = "Bản ghi không hợp lệ. Hãy ghi lại rồi thử gửi."
            return
        }

        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            chatErrorMessage = target.error
            return
        }

        let name = "voice_\(UUID().uuidString.lowercased()).m4a"
        let outbox: OutboxItem
        do {
            let mediaStore = env.mediaStore
            try await Task.detached(priority: .utility) {
                try mediaStore.writeProtectedData(data, filename: name)
            }.value
            outbox = try env.syncEngine.enqueueMessageDurably(
                coupleId: couple.id,
                senderId: uid,
                kind: "voice",
                body: formatDuration(max(1, actualSeconds.rounded())),
                localMediaFilename: name,
                replyTo: target.id
            )
        } catch {
            env.mediaStore.remove(filename: name)
            chatErrorMessage = "Chưa lưu được bản ghi. Hãy thử lại."
            return
        }

        let pos = env.nextOptimisticMessagePosition()
        let optimistic = ChatMessageItem(
            id: UUID(), seq: pos.seq, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "voice", body: formatDuration(max(1, actualSeconds.rounded())),
            mediaId: nil, momentId: nil, replyToMessageId: target.id, stickerKey: nil,
            isPinned: false, isFavorite: false, isOneTime: false, disappearAfterSeconds: nil,
            expiresAt: nil, scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: pos.createdAt
        )
        env.mergeMessages([optimistic])
        if let reply, env.replyingToMessage?.clientMessageId == reply.clientMessageId {
            env.replyingToMessage = nil
        }
        voice.releaseDraftAfterEnqueue()

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
            chatErrorMessage = "Chưa gửi được tin nhắn thoại: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func recall(_ msg: ChatMessageItem) async {
        chatErrorMessage = nil
        if env.replyingToMessage?.id == msg.id {
            env.replyingToMessage = nil
        }
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].recalledAt = env.clock.now
            env.messages[idx].body = nil
            env.messages[idx].isPinned = false
            env.messages[idx].reactions = [:]
        }
        do {
            try await env.gateway.recallMessage(messageId: msg.id)
            UsTwoHaptics.success()
            await env.refreshDelta()
            env.updateWidgetSnapshot()
        } catch {
            chatErrorMessage = "Chưa thu hồi được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func react(_ msg: ChatMessageItem, emoji: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        chatErrorMessage = nil
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].reactions[uid] = emoji
        }
        do {
            try await env.gateway.reactToMessage(coupleId: couple.id, messageId: msg.id, emoji: emoji)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            chatErrorMessage = "Chưa thả cảm xúc được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func togglePin(_ msg: ChatMessageItem) async {
        chatErrorMessage = nil
        let nextState = !msg.isPinned
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].isPinned = nextState
        }
        do {
            try await env.gateway.togglePinMessage(messageId: msg.id, isPinned: nextState)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            chatErrorMessage = "Chưa ghim được tin nhắn: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }
}

/// Interactive Messenger/IG-style swipe-to-reply wrapper:
/// - Incoming messages (left): swipe RIGHT into center -> reply icon reveals on the left.
/// - Own messages (right): swipe LEFT into center -> reply icon reveals on the right.
private struct SwipeToReplyRow<Content: View>: View {
    let isEnabled: Bool
    let isSelf: Bool
    let onTriggerReply: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragAmount: CGFloat = 0
    @State private var didFireHaptic = false
    private let triggerThreshold: CGFloat = 44
    private let maxDrag: CGFloat = 62

    var body: some View {
        ZStack(alignment: isSelf ? .trailing : .leading) {
            if dragAmount > 4 {
                let progress = min(1.0, dragAmount / triggerThreshold)
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(progress >= 1.0 ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                    .frame(width: 30, height: 30)
                    .background(progress >= 1.0 ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                    .clipShape(Circle())
                    .scaleEffect(0.65 + 0.35 * progress)
                    .opacity(Double(progress))
                    .padding(isSelf ? .trailing : .leading, 4)
            }

            content()
                .offset(x: isSelf ? -dragAmount : dragAmount)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .local)
                .onChanged { value in
                    guard isEnabled else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let directionalDx = isSelf ? -dx : dx
                    guard directionalDx > 0, directionalDx > abs(dy) * 1.25 else { return }
                    let clamped = min(maxDrag, directionalDx * 0.72)
                    dragAmount = clamped
                    if clamped >= triggerThreshold && !didFireHaptic {
                        didFireHaptic = true
                        UsTwoHaptics.light()
                    }
                }
                .onEnded { _ in
                    let shouldTrigger = dragAmount >= triggerThreshold
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                        dragAmount = 0
                    }
                    didFireHaptic = false
                    if shouldTrigger && isEnabled {
                        onTriggerReply()
                    }
                }
        )
    }
}
private struct ChatMediaCardBubble: View {
    let mediaId: UUID
    let caption: String?
    let isSelf: Bool
    let isVideo: Bool
    let onTapMedia: (Data) -> Void
    @State private var resolvedWidth: CGFloat = 256

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ChatMediaThumbnailView(
                mediaId: mediaId,
                width: 256,
                height: 228,
                adaptAspectRatio: true,
                isVideo: isVideo,
                onResolvedWidth: { width in
                    if abs(resolvedWidth - width) > 0.5 {
                        resolvedWidth = width
                    }
                },
                onTap: onTapMedia
            )
            if let body = caption, !body.isEmpty {
                Text(body)
                    .font(.system(size: 16))
                    .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(width: resolvedWidth, alignment: .leading)
                    .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ChatMediaThumbnailView: View {
    @Environment(AppEnvironment.self) private var env
    let mediaId: UUID
    let width: CGFloat
    let height: CGFloat
    let adaptAspectRatio: Bool
    let isVideo: Bool
    let onResolvedWidth: ((CGFloat) -> Void)?
    let onTap: (Data) -> Void
    @State private var displayImage: UIImage?
    @State private var detectedVideo = false
    @State private var loadFinished = false
    @State private var isOpeningFullMedia = false

    init(
        mediaId: UUID,
        width: CGFloat = 210,
        height: CGFloat = 220,
        adaptAspectRatio: Bool = false,
        isVideo: Bool = false,
        onResolvedWidth: ((CGFloat) -> Void)? = nil,
        onTap: @escaping (Data) -> Void
    ) {
        self.mediaId = mediaId
        self.width = width
        self.height = height
        self.adaptAspectRatio = adaptAspectRatio
        self.isVideo = isVideo
        self.onResolvedWidth = onResolvedWidth
        self.onTap = onTap
    }

    private func resolvedSize(for image: UIImage?) -> CGSize {
        guard adaptAspectRatio, let image, image.size.width > 0, image.size.height > 0 else {
            return CGSize(width: width, height: height)
        }
        let aspect = image.size.width / image.size.height
        let maxW = width
        let maxH: CGFloat = 330
        let minH: CGFloat = 110
        let minW: CGFloat = 156

        var w = maxW
        var h = w / aspect
        if h > maxH {
            h = maxH
            w = max(minW, min(maxW, h * aspect))
        } else if h < minH {
            h = minH
        }
        return CGSize(width: w, height: h)
    }

    private func openFullMedia() {
        guard !isOpeningFullMedia else { return }
        if let cachedFull = env.mediaCache[mediaId] {
            onTap(cachedFull)
            return
        }
        isOpeningFullMedia = true
        Task { @MainActor in
            defer { isOpeningFullMedia = false }
            if let fullData = await env.loadMediaData(mediaId: mediaId) {
                onTap(fullData)
            } else if !isVideo && !detectedVideo, let thumbData = env.mediaThumbnailCache[mediaId] {
                onTap(thumbData)
            }
        }
    }

    var body: some View {
        let showVideoBadge = isVideo || detectedVideo
        let size = resolvedSize(for: displayImage)
        Group {
            if let uiImage = displayImage {
                ZStack {
                    Color.clear
                        .frame(width: size.width, height: size.height)
                        .background(showVideoBadge ? Color.black.opacity(0.85) : UsTwoTheme.surfaceElevated)
                        .overlay {
                            Image(uiImage: uiImage)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        }
                        .clipped()

                    if isOpeningFullMedia {
                        ProgressView()
                            .tint(.white)
                            .padding(10)
                            .background(.black.opacity(0.45), in: Circle())
                    } else if showVideoBadge {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: min(44, max(20, size.width * 0.25))))
                            .foregroundStyle(.white.opacity(0.94))
                            .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .onAppear { onResolvedWidth?(size.width) }
                .onChange(of: size.width) { _, newWidth in onResolvedWidth?(newWidth) }
                .onTapGesture {
                    openFullMedia()
                }
            } else if loadFinished && showVideoBadge {
                ZStack {
                    Color.black.opacity(0.85)
                    if isOpeningFullMedia {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: min(44, max(20, width * 0.25))))
                            .foregroundStyle(.white.opacity(0.94))
                    }
                }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .onTapGesture {
                    openFullMedia()
                }
            } else if loadFinished {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    Image(systemName: "photo")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .frame(width: width, height: height)
            } else {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    ProgressView()
                        .tint(UsTwoTheme.textSecondary)
                }
                .frame(width: width, height: height)
            }
        }
        .task(id: "\(mediaId.uuidString)-\(Int(width))x\(Int(height))-\(isVideo)") {
            loadFinished = false
            detectedVideo = isVideo

            // 1. Prefer already-cached thumbnail poster (fast & low RAM — avoids downloading 25MB MP4s in list).
            if let cachedThumb = env.mediaThumbnailCache[mediaId],
               !CameraMediaProcessor.isMP4VideoData(cachedThumb),
               let img = UIImage(data: cachedThumb) {
                displayImage = img
                loadFinished = true
                return
            }

            // 2. If full photo is already in RAM cache, decode directly; if full MP4 is cached, extract crisp poster.
            if let cachedFull = env.mediaCache[mediaId] {
                if CameraMediaProcessor.isMP4VideoData(cachedFull) {
                    detectedVideo = true
                    let targetPixels = max(540, ceil(max(width, height) * UIScreen.main.scale))
                    let thumbBytes = await Task.detached(priority: .userInitiated) {
                        CameraMediaProcessor.extractVideoThumbnailData(
                            fromMP4Data: cachedFull,
                            maxDimension: max(targetPixels, 1440),
                            preserveAspectRatio: true
                        )
                    }.value
                    guard !Task.isCancelled else { return }
                    if let thumbBytes, let img = UIImage(data: thumbBytes) {
                        env.mediaThumbnailCache[mediaId] = thumbBytes
                        displayImage = img
                    }
                } else if let img = UIImage(data: cachedFull) {
                    displayImage = img
                }
                loadFinished = true
                return
            }

            // 3. Fetch lightweight thumbnail poster from server first (720-1440px JPEG).
            if let thumbData = await env.loadMediaThumbnailData(mediaId: mediaId) {
                guard !Task.isCancelled else { return }
                if CameraMediaProcessor.isMP4VideoData(thumbData) {
                    detectedVideo = true
                    let targetPixels = max(540, ceil(max(width, height) * UIScreen.main.scale))
                    let thumbBytes = await Task.detached(priority: .userInitiated) {
                        CameraMediaProcessor.extractVideoThumbnailData(
                            fromMP4Data: thumbData,
                            maxDimension: max(targetPixels, 1440),
                            preserveAspectRatio: true
                        )
                    }.value
                    guard !Task.isCancelled else { return }
                    if let thumbBytes, let img = UIImage(data: thumbBytes) {
                        env.mediaThumbnailCache[mediaId] = thumbBytes
                        displayImage = img
                    }
                    loadFinished = true
                    return
                } else if let img = UIImage(data: thumbData) {
                    displayImage = img
                    loadFinished = true
                    return
                }
            }

            // 4. Fallback for legacy photo messages without a separate thumbnail object (never auto-download full MP4s for small previews).
            if !isVideo && !detectedVideo {
                if let fullData = await env.loadMediaData(mediaId: mediaId) {
                    guard !Task.isCancelled else { return }
                    if CameraMediaProcessor.isMP4VideoData(fullData) {
                        detectedVideo = true
                        let thumbBytes = await Task.detached(priority: .userInitiated) {
                            CameraMediaProcessor.extractVideoThumbnailData(
                                fromMP4Data: fullData,
                                maxDimension: 1080,
                                preserveAspectRatio: true
                            )
                        }.value
                        guard !Task.isCancelled else { return }
                        if let thumbBytes, let img = UIImage(data: thumbBytes) {
                            env.mediaThumbnailCache[mediaId] = thumbBytes
                            displayImage = img
                        }
                    } else if let img = UIImage(data: fullData) {
                        displayImage = img
                    }
                }
            }
            loadFinished = true
        }
    }
}

/// Messenger-style freeform & preset photo crop editor for Chat (no forced 1:1 square limit).
private struct ChatPhotoCropEditorView: View {
    enum CropAspectPreset: String, CaseIterable, Identifiable {
        case free
        case original
        case square
        case fourThree
        case threeFour
        case sixteenNine
        case nineSixteen

        var id: String { rawValue }
        var label: String {
            switch self {
            case .free: return "Tự do"
            case .original: return "Gốc"
            case .square: return "1:1"
            case .fourThree: return "4:3"
            case .threeFour: return "3:4"
            case .sixteenNine: return "16:9"
            case .nineSixteen: return "9:16"
            }
        }

        func targetRatio(imageAspect: CGFloat) -> CGFloat? {
            switch self {
            case .free: return nil
            case .original: return imageAspect
            case .square: return 1.0
            case .fourThree: return 4.0 / 3.0
            case .threeFour: return 3.0 / 4.0
            case .sixteenNine: return 16.0 / 9.0
            case .nineSixteen: return 9.0 / 16.0
            }
        }
    }

    private enum DragHandle {
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
        case move
    }

    let sourceData: Data
    let originalData: Data
    let onCancel: () -> Void
    let onApply: (Data, Bool) -> Void

    @State private var workingData: Data
    @State private var workingImage: UIImage?
    @State private var cropRect = CGRect(x: 0, y: 0, width: 1, height: 1) // normalized 0...1 in image space
    @State private var dragStartRect: CGRect?
    @State private var activeHandle: DragHandle?
    @State private var selectedPreset: CropAspectPreset = .free
    @State private var rotationSteps = 0
    @State private var isApplying = false

    init(sourceData: Data, originalData: Data, onCancel: @escaping () -> Void, onApply: @escaping (Data, Bool) -> Void) {
        self.sourceData = sourceData
        self.originalData = originalData
        self.onCancel = onCancel
        self.onApply = onApply
        _workingData = State(initialValue: sourceData)
        _workingImage = State(initialValue: UIImage(data: sourceData))
    }

    private var isFullUncropped: Bool {
        cropRect.origin.x <= 0.002 && cropRect.origin.y <= 0.002
            && cropRect.width >= 0.996 && cropRect.height >= 0.996
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar
                HStack {
                    Button("Hủy") {
                        UsTwoHaptics.light()
                        onCancel()
                    }
                    .font(.body)
                    .foregroundStyle(.white)
                    .frame(minWidth: 52, minHeight: 44, alignment: .leading)

                    Spacer()

                    Text("Cắt ảnh")
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(.white)

                    Spacer()

                    Button {
                        UsTwoHaptics.medium()
                        applyCrop()
                    } label: {
                        if isApplying {
                            ProgressView().tint(.white)
                        } else {
                            Text("Xong")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.cameraActiveTint)
                        }
                    }
                    .disabled(isApplying)
                    .frame(minWidth: 52, minHeight: 44, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)

                // Interactive freeform crop canvas
                GeometryReader { geo in
                    if let image = workingImage, image.size.width > 0, image.size.height > 0 {
                        let imageAspect = image.size.width / image.size.height
                        let canvasSize = CGSize(width: max(geo.size.width - 36, 40), height: max(geo.size.height - 28, 40))
                        let fitted = fittedImageRect(imageAspect: imageAspect, in: canvasSize, containerSize: geo.size)
                        let selRect = CGRect(
                            x: fitted.minX + cropRect.origin.x * fitted.width,
                            y: fitted.minY + cropRect.origin.y * fitted.height,
                            width: cropRect.width * fitted.width,
                            height: cropRect.height * fitted.height
                        )

                        ZStack(alignment: .topLeading) {
                            Image(uiImage: image)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: fitted.width, height: fitted.height)
                                .position(x: fitted.midX, y: fitted.midY)

                            // Dimmed outside mask
                            Path { path in
                                path.addRect(fitted)
                                path.addRect(selRect)
                            }
                            .fill(Color.black.opacity(0.58), style: FillStyle(eoFill: true))
                            .allowsHitTesting(false)

                            // Crop frame border + 3x3 grid + corner brackets
                            cropOverlayChrome(rect: selRect)
                                .allowsHitTesting(false)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if dragStartRect == nil {
                                        dragStartRect = cropRect
                                        activeHandle = hitTestHandle(point: value.startLocation, selRect: selRect)
                                    }
                                    guard let startRect = dragStartRect, let handle = activeHandle else { return }
                                    let dx = value.translation.width / max(fitted.width, 1)
                                    let dy = value.translation.height / max(fitted.height, 1)
                                    cropRect = updatedCropRect(
                                        from: startRect,
                                        handle: handle,
                                        dx: dx,
                                        dy: dy,
                                        imageAspect: imageAspect
                                    )
                                }
                                .onEnded { _ in
                                    dragStartRect = nil
                                    activeHandle = nil
                                }
                        )
                    } else {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                // Aspect ratio presets (default: Tự do)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CropAspectPreset.allCases) { preset in
                            let active = selectedPreset == preset
                            Button {
                                UsTwoHaptics.light()
                                selectedPreset = preset
                                if let image = workingImage, image.size.width > 0, image.size.height > 0 {
                                    applyPreset(preset, imageAspect: image.size.width / image.size.height)
                                }
                            } label: {
                                Text(preset.label)
                                    .font(.caption.weight(active ? .bold : .medium))
                                    .foregroundStyle(active ? .black : .white.opacity(0.88))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.white : Color.white.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 10)

                // Rotate & Reset row
                HStack(spacing: 16) {
                    Button {
                        UsTwoHaptics.light()
                        if let rotated = CameraMediaProcessor.rotate90Clockwise(imageData: workingData, quality: 0.92) {
                            workingData = rotated
                            workingImage = UIImage(data: rotated)
                            rotationSteps = (rotationSteps + 1) % 4
                            cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
                            selectedPreset = .free
                        }
                    } label: {
                        Label("Xoay 90°", systemImage: "rotate.right")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .frame(minHeight: 44)
                    }

                    Spacer()

                    if !isFullUncropped || rotationSteps != 0 || workingData != originalData {
                        Button {
                            UsTwoHaptics.light()
                            withAnimation(.easeOut(duration: 0.16)) {
                                workingData = originalData
                                workingImage = UIImage(data: originalData)
                                rotationSteps = 0
                                selectedPreset = .free
                                cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
                            }
                        } label: {
                            Label("Đặt lại ảnh gốc", systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.cameraActiveTint)
                                .frame(minHeight: 44)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
        }
    }

    private func fittedImageRect(imageAspect: CGFloat, in available: CGSize, containerSize: CGSize) -> CGRect {
        let boxAspect = available.width / max(available.height, 1)
        let w: CGFloat
        let h: CGFloat
        if imageAspect > boxAspect {
            w = available.width
            h = w / imageAspect
        } else {
            h = available.height
            w = h * imageAspect
        }
        return CGRect(
            x: (containerSize.width - w) / 2,
            y: (containerSize.height - h) / 2,
            width: w,
            height: h
        )
    }

    private func cropOverlayChrome(rect: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            // Outer border
            Rectangle()
                .stroke(Color.white, lineWidth: 1.4)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)

            // 3x3 rule-of-thirds grid
            Path { p in
                p.move(to: CGPoint(x: rect.minX + rect.width / 3, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.minX + rect.width / 3, y: rect.maxY))
                p.move(to: CGPoint(x: rect.minX + 2 * rect.width / 3, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.minX + 2 * rect.width / 3, y: rect.maxY))
                p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height / 3))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height / 3))
                p.move(to: CGPoint(x: rect.minX, y: rect.minY + 2 * rect.height / 3))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 2 * rect.height / 3))
            }
            .stroke(Color.white.opacity(0.42), lineWidth: 0.7)

            // Corner L-brackets
            let len: CGFloat = min(22, min(rect.width, rect.height) * 0.35)
            Path { p in
                // Top-left
                p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
                p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))
                // Top-right
                p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))
                // Bottom-left
                p.move(to: CGPoint(x: rect.minX, y: rect.maxY - len))
                p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                p.addLine(to: CGPoint(x: rect.minX + len, y: rect.maxY))
                // Bottom-right
                p.move(to: CGPoint(x: rect.maxX - len, y: rect.maxY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
            }
            .stroke(Color.white, style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
        }
    }

    private func hitTestHandle(point: CGPoint, selRect: CGRect) -> DragHandle? {
        let cornerTol: CGFloat = 34
        let edgeTol: CGFloat = 24
        let dist: (CGPoint, CGPoint) -> CGFloat = { a, b in hypot(a.x - b.x, a.y - b.y) }

        if dist(point, CGPoint(x: selRect.minX, y: selRect.minY)) <= cornerTol { return .topLeft }
        if dist(point, CGPoint(x: selRect.maxX, y: selRect.minY)) <= cornerTol { return .topRight }
        if dist(point, CGPoint(x: selRect.minX, y: selRect.maxY)) <= cornerTol { return .bottomLeft }
        if dist(point, CGPoint(x: selRect.maxX, y: selRect.maxY)) <= cornerTol { return .bottomRight }

        if abs(point.y - selRect.minY) <= edgeTol && point.x >= selRect.minX - edgeTol && point.x <= selRect.maxX + edgeTol { return .top }
        if abs(point.y - selRect.maxY) <= edgeTol && point.x >= selRect.minX - edgeTol && point.x <= selRect.maxX + edgeTol { return .bottom }
        if abs(point.x - selRect.minX) <= edgeTol && point.y >= selRect.minY - edgeTol && point.y <= selRect.maxY + edgeTol { return .left }
        if abs(point.x - selRect.maxX) <= edgeTol && point.y >= selRect.minY - edgeTol && point.y <= selRect.maxY + edgeTol { return .right }

        if selRect.insetBy(dx: -12, dy: -12).contains(point) { return .move }
        return nil
    }

    private func applyPreset(_ preset: CropAspectPreset, imageAspect: CGFloat) {
        guard let targetRatio = preset.targetRatio(imageAspect: imageAspect) else { return }
        // In normalized coords, visual aspect = (normW * imageAspect) / normH = targetRatio
        let ratioInNorm = targetRatio / max(imageAspect, 0.01)
        let normW: CGFloat
        let normH: CGFloat
        if ratioInNorm >= 1.0 {
            normW = 1.0
            normH = min(1.0, 1.0 / ratioInNorm)
        } else {
            normH = 1.0
            normW = min(1.0, ratioInNorm)
        }
        withAnimation(.easeOut(duration: 0.16)) {
            cropRect = CGRect(x: (1.0 - normW) / 2, y: (1.0 - normH) / 2, width: normW, height: normH)
        }
    }

    private func updatedCropRect(
        from start: CGRect,
        handle: DragHandle,
        dx: CGFloat,
        dy: CGFloat,
        imageAspect: CGFloat
    ) -> CGRect {
        let minSide: CGFloat = 0.12
        var minX = start.minX
        var minY = start.minY
        var maxX = start.maxX
        var maxY = start.maxY

        switch handle {
        case .move:
            let w = start.width
            let h = start.height
            let nx = min(max(start.origin.x + dx, 0), 1 - w)
            let ny = min(max(start.origin.y + dy, 0), 1 - h)
            return CGRect(x: nx, y: ny, width: w, height: h)
        case .topLeft:
            minX = min(max(0, start.minX + dx), start.maxX - minSide)
            minY = min(max(0, start.minY + dy), start.maxY - minSide)
        case .topRight:
            maxX = max(min(1, start.maxX + dx), start.minX + minSide)
            minY = min(max(0, start.minY + dy), start.maxY - minSide)
        case .bottomLeft:
            minX = min(max(0, start.minX + dx), start.maxX - minSide)
            maxY = max(min(1, start.maxY + dy), start.minY + minSide)
        case .bottomRight:
            maxX = max(min(1, start.maxX + dx), start.minX + minSide)
            maxY = max(min(1, start.maxY + dy), start.minY + minSide)
        case .top:
            minY = min(max(0, start.minY + dy), start.maxY - minSide)
        case .bottom:
            maxY = max(min(1, start.maxY + dy), start.minY + minSide)
        case .left:
            minX = min(max(0, start.minX + dx), start.maxX - minSide)
        case .right:
            maxX = max(min(1, start.maxX + dx), start.minX + minSide)
        }

        if let targetRatio = selectedPreset.targetRatio(imageAspect: imageAspect) {
            let ratioInNorm = targetRatio / max(imageAspect, 0.01)
            let proposedW = max(minSide, maxX - minX)
            let proposedH = max(minSide, maxY - minY)
            var finalW: CGFloat
            var finalH: CGFloat
            if handle == .top || handle == .bottom {
                finalH = proposedH
                finalW = finalH * ratioInNorm
            } else {
                finalW = proposedW
                finalH = finalW / ratioInNorm
            }

            let maxAvailW: CGFloat
            let maxAvailH: CGFloat
            switch handle {
            case .topLeft:
                maxAvailW = start.maxX
                maxAvailH = start.maxY
            case .topRight:
                maxAvailW = 1 - start.minX
                maxAvailH = start.maxY
            case .bottomLeft:
                maxAvailW = start.maxX
                maxAvailH = 1 - start.minY
            case .bottomRight:
                maxAvailW = 1 - start.minX
                maxAvailH = 1 - start.minY
            case .top:
                maxAvailW = 1.0
                maxAvailH = start.maxY
            case .bottom:
                maxAvailW = 1.0
                maxAvailH = 1 - start.minY
            case .left:
                maxAvailW = start.maxX
                maxAvailH = 1.0
            case .right:
                maxAvailW = 1 - start.minX
                maxAvailH = 1.0
            case .move:
                maxAvailW = 1.0
                maxAvailH = 1.0
            }

            let capW = min(maxAvailW, maxAvailH * ratioInNorm)
            let capH = capW / ratioInNorm
            if finalW > capW || finalH > capH {
                finalW = capW
                finalH = capH
            }
            if finalW < minSide {
                finalW = min(capW, minSide)
                finalH = finalW / ratioInNorm
            }
            if finalH < minSide {
                finalH = min(capH, minSide)
                finalW = finalH * ratioInNorm
            }

            switch handle {
            case .topLeft:
                minX = start.maxX - finalW
                maxX = start.maxX
                minY = start.maxY - finalH
                maxY = start.maxY
            case .topRight:
                minX = start.minX
                maxX = start.minX + finalW
                minY = start.maxY - finalH
                maxY = start.maxY
            case .bottomLeft:
                minX = start.maxX - finalW
                maxX = start.maxX
                minY = start.minY
                maxY = start.minY + finalH
            case .bottomRight:
                minX = start.minX
                maxX = start.minX + finalW
                minY = start.minY
                maxY = start.minY + finalH
            case .top, .bottom:
                let cx = start.midX
                minX = min(max(0, cx - finalW / 2), 1 - finalW)
                maxX = minX + finalW
                if handle == .top {
                    maxY = start.maxY
                    minY = max(0, maxY - finalH)
                } else {
                    minY = start.minY
                    maxY = min(1, minY + finalH)
                }
            case .left, .right:
                let cy = start.midY
                minY = min(max(0, cy - finalH / 2), 1 - finalH)
                maxY = minY + finalH
                if handle == .left {
                    maxX = start.maxX
                    minX = max(0, maxX - finalW)
                } else {
                    minX = start.minX
                    maxX = min(1, minX + finalW)
                }
            case .move:
                break
            }
        }

        return CGRect(
            x: min(max(0, minX), 1 - minSide),
            y: min(max(0, minY), 1 - minSide),
            width: max(minSide, min(1 - minX, maxX - minX)),
            height: max(minSide, min(1 - minY, maxY - minY))
        )
    }

    private func applyCrop() {
        isApplying = true
        let bytes = workingData
        let rect = cropRect
        let didEdit = !isFullUncropped || rotationSteps != 0 || workingData != originalData
        Task {
            let result: Data?
            if isFullUncropped {
                result = bytes
            } else {
                result = await Task.detached(priority: .userInitiated) {
                    CameraMediaProcessor.cropNormalizedRect(imageData: bytes, normalizedRect: rect)
                }.value
            }
            isApplying = false
            onApply(result ?? bytes, didEdit)
        }
    }
}

/// Dedicated Chat camera modal (distinct from Moments 1:1 Locket camera):
/// captures natural-aspect photos or up to 15s videos and returns them straight to the Chat media composer.
private struct ChatCameraModalView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveCameraController()

    let partnerName: String
    let onClose: () -> Void
    let onCapturePhoto: (Data) -> Void
    let onCaptureVideo: (URL, Double) -> Void

    enum ChatCameraMode: String, CaseIterable, Identifiable {
        case photo
        case video
        var id: String { rawValue }
        var labelVi: String { self == .photo ? "Ảnh" : "Video" }
    }

    @State private var mode: ChatCameraMode = .photo
    @State private var pinchStartZoom: CGFloat?
    @State private var focusPoint: CGPoint?
    @State private var focusHideTask: Task<Void, Never>?
    @State private var cameraNotice: String?
    @State private var isDismissed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar clearly identifying Chat capture (distinct from Moments)
                HStack(spacing: 10) {
                    Button {
                        UsTwoHaptics.light()
                        isDismissed = true
                        camera.stop()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .disabled(camera.isRecordingVideo || camera.isStartingVideo || camera.isCapturingPhoto)
                    .accessibilityLabel("Đóng máy ảnh Chat")

                    Spacer()

                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Gửi vào Chat · \(partnerName)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(UsTwoTheme.accent.opacity(0.92), in: Capsule())

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        camera.cycleFlashMode()
                    } label: {
                        Image(systemName: flashIconName)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(camera.flashMode == .on ? .yellow : .white)
                            .frame(width: 40, height: 40)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .disabled(mode == .video || camera.isRecordingVideo || camera.isCapturingPhoto)
                    .accessibilityLabel("Chuyển chế độ đèn flash")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)

                // Full-frame natural aspect viewfinder (unlike Moments' 1:1 Locket square)
                ZStack(alignment: .bottom) {
                    if camera.isCameraReady || camera.isSwitchingCamera {
                        ChatCameraPreviewView(
                            session: camera.session,
                            onTapFocus: { devicePoint, viewPoint in
                                UsTwoHaptics.light()
                                camera.focusAndExpose(at: devicePoint)
                                showFocusReticle(at: viewPoint)
                            },
                            onDoubleTapFlip: {
                                guard !camera.isRecordingVideo, !camera.isStartingVideo, !camera.isCapturingPhoto else { return }
                                UsTwoHaptics.light()
                                camera.flipCamera()
                            }
                        )
                    } else {
                        chatCameraFallback
                    }

                    if camera.isRecordingVideo {
                        VStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 8, height: 8)
                                Text(String(format: "%02d:%02d", Int(camera.videoRecordingSeconds) / 60, Int(camera.videoRecordingSeconds) % 60))
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.65), in: Capsule())
                            .padding(.top, 14)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }

                    if let pt = focusPoint {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.yellow, lineWidth: 1.8)
                            .frame(width: 68, height: 68)
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    if camera.isCameraReady {
                        HStack(spacing: 6) {
                            ForEach(camera.quickZoomPresets, id: \.self) { preset in
                                let active = abs(camera.currentDisplayZoom - preset) < 0.25
                                Button {
                                    UsTwoHaptics.light()
                                    camera.setDisplayZoom(preset, ramp: true)
                                } label: {
                                    Text(preset < 1 ? "0.5×" : "\(Int(preset.rounded()))×")
                                        .font(.system(size: 12, weight: active ? .bold : .medium).monospacedDigit())
                                        .foregroundStyle(active ? .yellow : .white)
                                        .frame(minWidth: 34, minHeight: 32)
                                        .background(active ? Color.black.opacity(0.7) : Color.clear, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(.bottom, 14)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(camera.isRecordingVideo ? Color.red.opacity(0.85) : Color.white.opacity(0.16), lineWidth: camera.isRecordingVideo ? 2.5 : 1)
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            let base = pinchStartZoom ?? camera.currentDisplayZoom
                            if pinchStartZoom == nil { pinchStartZoom = base }
                            camera.setDisplayZoom(base * scale, ramp: false)
                        }
                        .onEnded { _ in pinchStartZoom = nil }
                )
                .padding(.horizontal, 10)

                if let cameraNotice {
                    Text(cameraNotice)
                        .font(.caption)
                        .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
                        .padding(.top, 8)
                }

                // Mode switcher (Ảnh / Video)
                UsTwoSegmentedControl(
                    selection: Binding(
                        get: { mode },
                        set: { item in
                            guard !camera.isRecordingVideo, !camera.isStartingVideo else { return }
                            mode = item
                        }
                    ),
                    options: ChatCameraMode.allCases.map { UsTwoSegmentedOption($0, title: $0.labelVi) },
                    appearance: .dark,
                    compact: true
                )
                .frame(maxWidth: 210)
                .padding(.top, 14)
                .padding(.bottom, 12)

                // Shutter dock
                HStack {
                    Color.clear.frame(width: 48, height: 48)
                    Spacer()

                    Button {
                        UsTwoHaptics.medium()
                        if mode == .video {
                            toggleVideo()
                        } else {
                            capturePhoto()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 3.4)
                                .frame(width: 74, height: 74)
                            if camera.isRecordingVideo {
                                Circle()
                                    .trim(from: 0, to: min(camera.videoRecordingSeconds / camera.maxVideoDurationSeconds, 1))
                                    .stroke(Color.red, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 74, height: 74)
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.red)
                                    .frame(width: 30, height: 30)
                            } else if mode == .video {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 58, height: 58)
                            } else {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 60, height: 60)
                            }
                        }
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(!camera.isCameraReady || camera.isCapturingPhoto || camera.isStartingVideo)
                    .opacity(camera.isCameraReady ? 1 : 0.4)
                    .accessibilityLabel(mode == .video ? (camera.isRecordingVideo ? "Dừng quay video Chat" : "Quay video gửi vào Chat") : "Chụp ảnh gửi vào Chat")

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        camera.flipCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .disabled(!camera.isCameraReady || camera.isRecordingVideo || camera.isStartingVideo || camera.isSwitchingCamera || camera.isCapturingPhoto)
                    .opacity(camera.isRecordingVideo ? 0 : 1)
                    .accessibilityLabel("Đổi camera trước sau")
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 18)
            }
        }
        .onAppear {
            camera.maxVideoDurationSeconds = 300.0
            Task { await camera.checkAndStart() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                camera.stop()
            } else if env.appLock.isUnlocked {
                Task { await camera.checkAndStart() }
            }
        }
        .onChange(of: env.appLock.isUnlocked) { _, unlocked in
            if !unlocked {
                camera.stop()
            } else if scenePhase == .active {
                Task { await camera.checkAndStart() }
            }
        }
        .onDisappear {
            isDismissed = true
            focusHideTask?.cancel()
            camera.stop()
        }
    }

    private var flashIconName: String {
        switch camera.flashMode {
        case .on: return "bolt.fill"
        case .auto: return "bolt"
        case .off: return "bolt.slash"
        @unknown default: return "bolt.slash"
        }
    }

    private var chatCameraFallback: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 38))
                .foregroundStyle(.white.opacity(0.75))
            Text(camera.availabilityState == .denied || camera.availabilityState == .restricted
                 ? "Chưa bật quyền máy ảnh"
                 : (camera.availabilityState == .checking ? "Đang mở máy ảnh..." : "Máy ảnh hiện chưa khả dụng"))
                .font(.headline)
                .foregroundStyle(.white)
            Text("Ảnh hoặc video chụp tại đây chỉ gửi vào cuộc trò chuyện Chat, không đăng lên Khoảnh khắc.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            if camera.availabilityState == .denied || camera.availabilityState == .restricted {
                Button("Mở Cài đặt") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(UsTwoTheme.accent, in: Capsule())
            } else if camera.availabilityState == .configurationFailed || camera.availabilityState == .interrupted {
                Button("Thử mở lại") {
                    Task { await camera.checkAndStart() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(UsTwoTheme.accent, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.06))
    }

    private func showFocusReticle(at point: CGPoint) {
        focusPoint = point
        focusHideTask?.cancel()
        focusHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            focusPoint = nil
        }
    }

    private func capturePhoto() {
        cameraNotice = nil
        Task {
            guard let data = await camera.capturePhoto(), !data.isEmpty else {
                cameraNotice = "Chưa chụp được ảnh. Hãy thử lại."
                return
            }
            guard !isDismissed, scenePhase == .active else { return }
            camera.stop()
            onCapturePhoto(data)
        }
    }

    private func toggleVideo() {
        cameraNotice = nil
        if camera.isRecordingVideo {
            camera.stopVideoRecording()
            return
        }
        Task {
            let recordedURL = await camera.startVideoRecording()
            guard let recordedURL else {
                cameraNotice = "Chưa quay được video. Hãy thử lại."
                return
            }
            guard !isDismissed, scenePhase == .active else {
                try? FileManager.default.removeItem(at: recordedURL)
                return
            }
            let duration = await CameraMediaProcessor.videoDurationSeconds(inputURL: recordedURL) ?? 0
            guard !isDismissed, scenePhase == .active else {
                try? FileManager.default.removeItem(at: recordedURL)
                return
            }
            camera.stop()
            onCaptureVideo(recordedURL, duration)
        }
    }
}

private struct ChatCameraPreviewView: UIViewRepresentable {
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

private struct ChatPhotoLightboxView: View {
    let image: UIImage
    let onClose: () -> Void

    @State private var zoomScale: CGFloat = 1.0
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var dragOffset: CGSize = .zero
    @State private var accumulatedOffset: CGSize = .zero
    @State private var saveNotice: String?
    @State private var isSaving = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoomScale)
                .offset(dragOffset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            zoomScale = min(max(baseZoomScale * value.magnification, 1.0), 4.0)
                        }
                        .onEnded { _ in
                            baseZoomScale = zoomScale
                            if zoomScale <= 1.02 {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    zoomScale = 1.0
                                    baseZoomScale = 1.0
                                    dragOffset = .zero
                                    accumulatedOffset = .zero
                                }
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard zoomScale > 1.05 else { return }
                            dragOffset = CGSize(
                                width: accumulatedOffset.width + value.translation.width,
                                height: accumulatedOffset.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            guard zoomScale > 1.05 else { return }
                            accumulatedOffset = dragOffset
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        if zoomScale > 1.2 {
                            zoomScale = 1.0
                            baseZoomScale = 1.0
                            dragOffset = .zero
                            accumulatedOffset = .zero
                        } else {
                            zoomScale = 2.4
                            baseZoomScale = 2.4
                        }
                    }
                }

            HStack(spacing: 12) {
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel("Đóng ảnh")

                Spacer()

                Button {
                    Task { await saveToPhotoLibrary() }
                } label: {
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text("Lưu")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(.black.opacity(0.48), in: Capsule())
                }
                .disabled(isSaving)
                .accessibilityLabel("Lưu ảnh vào thư viện")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if let saveNotice {
                VStack {
                    Spacer()
                    Text(saveNotice)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.75), in: Capsule())
                        .padding(.bottom, 34)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }

    private func saveToPhotoLibrary() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            showSaveNotice("Hãy cấp quyền Ảnh trong Cài đặt để lưu.")
            return
        }
        let photo = image
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: photo)
            }
            UsTwoHaptics.success()
            showSaveNotice("Đã lưu ảnh vào thư viện")
        } catch {
            showSaveNotice("Chưa lưu được ảnh.")
        }
    }

    private func showSaveNotice(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { saveNotice = text }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if saveNotice == text {
                withAnimation(.easeIn(duration: 0.2)) { saveNotice = nil }
            }
        }
    }
}

private struct ChatFullScreenVideoView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    let mp4Data: Data
    let onClose: () -> Void
    @State private var player: AVPlayer?
    @State private var tempURL: URL?
    @State private var loadError: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else if let loadError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(loadError)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Button {
                player?.pause()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .padding(.leading, 16)
            .padding(.top, 12)
            .accessibilityLabel("Đóng video")
        }
        .task {
            env.voiceHaptic.stopAllPlayback()
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let data = mp4Data
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_vid_\(UUID().uuidString.lowercased()).mp4")
            do {
                try await Task.detached(priority: .userInitiated) {
                    try data.write(to: url, options: [.atomic, .completeFileProtection])
                }.value
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                tempURL = url
                let p = AVPlayer(url: url)
                player = p
                if scenePhase == .active && env.appLock.isUnlocked {
                    p.play()
                }
            } catch {
                try? FileManager.default.removeItem(at: url)
                loadError = "Không thể mở video lúc này."
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { player?.pause() }
        }
        .onChange(of: env.appLock.isUnlocked) { _, unlocked in
            if !unlocked { player?.pause() }
        }
        .onDisappear {
            player?.pause()
            player = nil
            if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        }
    }
}
