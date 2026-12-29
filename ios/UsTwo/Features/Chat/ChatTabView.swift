import AVFoundation
import AVKit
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
                        .accessibilityValue("\(mediaTime(currentTime)) / \(mediaTime(rangeEnd - rangeStart))")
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
                if seconds.isFinite && seconds < validStart - 0.04 {
                    next.seek(to: CMTime(seconds: validStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                } else if seconds.isFinite && seconds >= validEnd {
                    next.pause()
                    next.seek(to: CMTime(seconds: validStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    Task { @MainActor in
                        currentTime = validStart
                        isPlaying = false
                    }
                } else if seconds.isFinite {
                    let currentlyPlaying = next.rate > 0
                    Task { @MainActor in
                        if !isSeeking { currentTime = min(max(seconds, validStart), validEnd) }
                        isPlaying = currentlyPlaying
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
        if currentTime >= rangeEnd - 0.03 {
            currentTime = rangeStart
            player.seek(to: CMTime(seconds: rangeStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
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

private enum ChatTimelineDragTarget {
    case start
    case end
    case move
}

private struct ChatVideoTimelineControl: View {
    let sourceURL: URL
    let duration: Double
    @Binding var startTime: Double
    @Binding var endTime: Double
    @Binding var wasEdited: Bool
    let onSelectionChanged: () -> Void
    @State private var thumbnails: [UIImage] = []
    @State private var dragTarget: ChatTimelineDragTarget?
    @State private var dragOriginTime = 0.0
    @State private var originalStart = 0.0
    @State private var originalEnd = 0.0

    private let maximumSelection = 15.0

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geometry in
                let width = max(geometry.size.width, 1)
                let validDuration = max(duration, 0.2)
                let left = CGFloat(min(max(startTime / validDuration, 0), 1)) * width
                let right = CGFloat(min(max(endTime / validDuration, 0), 1)) * width
                let selectionWidth = max(20, right - left)
                let frameWidth = max(1, (width - CGFloat(max(0, thumbnails.count - 1) * 2)) / CGFloat(max(1, thumbnails.count)))

                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        if thumbnails.isEmpty {
                            UsTwoTheme.surfaceElevated
                        } else {
                            ForEach(Array(thumbnails.enumerated()), id: \.offset) { entry in
                                Image(uiImage: entry.element)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: frameWidth, height: 62)
                                    .clipped()
                            }
                        }
                    }
                    .frame(width: width, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    HStack(spacing: 0) {
                        Rectangle().fill(Color.black.opacity(0.38)).frame(width: left)
                        Color.clear.frame(width: selectionWidth)
                        Rectangle().fill(Color.black.opacity(0.38))
                    }
                    .frame(width: width, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(UsTwoTheme.accent, lineWidth: 2)
                        .frame(width: selectionWidth, height: 62)
                        .offset(x: min(left, max(0, width - selectionWidth)))
                        .allowsHitTesting(false)

                    Capsule()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 15, height: 62)
                        .overlay(Capsule().stroke(UsTwoTheme.background, lineWidth: 1.5).padding(.horizontal, 4))
                        .offset(x: min(max(0, left - 7.5), width - 15))
                        .allowsHitTesting(false)
                    Capsule()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 15, height: 62)
                        .overlay(Capsule().stroke(UsTwoTheme.background, lineWidth: 1.5).padding(.horizontal, 4))
                        .offset(x: min(max(0, right - 7.5), width - 15))
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration.isFinite, duration >= 0.2 else { return }
                        let point = min(max(Double(value.location.x / width) * duration, 0), duration)
                        if dragTarget == nil {
                            dragOriginTime = point
                            originalStart = startTime
                            originalEnd = endTime
                            let handleTolerance = max(1.0, duration * 0.045)
                            if abs(point - startTime) <= handleTolerance {
                                dragTarget = .start
                            } else if abs(point - endTime) <= handleTolerance {
                                dragTarget = .end
                            } else {
                                dragTarget = .move
                            }
                        }
                        switch dragTarget {
                        case .start:
                            startTime = min(max(0, point), max(0, endTime - 0.2))
                            if endTime - startTime > maximumSelection { startTime = endTime - maximumSelection }
                        case .end:
                            endTime = min(max(startTime + 0.2, point), min(duration, startTime + maximumSelection))
                        case .move:
                            let length = originalEnd - originalStart
                            let moved = min(max(0, originalStart + point - dragOriginTime), max(0, duration - length))
                            startTime = moved
                            endTime = moved + length
                        case nil:
                            break
                        }
                    }
                    .onEnded { _ in
                        let changed = abs(startTime - originalStart) > 0.02 || abs(endTime - originalEnd) > 0.02
                        wasEdited = abs(startTime) > 0.02 || abs(endTime - min(duration, maximumSelection)) > 0.02
                        dragTarget = nil
                        if changed { onSelectionChanged() }
                    })
            }
            .frame(height: 62)
            .accessibilityElement()
            .accessibilityLabel("Đoạn video được chọn")
            .accessibilityValue("Từ \(timeString(startTime)) đến \(timeString(endTime)), \(timeString(endTime - startTime))")
            .accessibilityHint("Vuốt lên hoặc xuống để di chuyển đoạn đã chọn. Dùng nút Chỉnh đoạn để thay riêng điểm đầu và cuối.")
            .accessibilityAdjustableAction { direction in
                let oldStart = startTime
                let oldEnd = endTime
                let step = max(1, duration / 100)
                let length = min(maximumSelection, max(0.2, endTime - startTime))
                switch direction {
                case .increment:
                    let next = min(max(0, startTime + step), max(0, duration - length))
                    startTime = next
                    endTime = next + length
                case .decrement:
                    let next = max(0, startTime - step)
                    startTime = next
                    endTime = next + length
                @unknown default:
                    break
                }
                wasEdited = abs(startTime) > 0.02 || abs(endTime - min(duration, maximumSelection)) > 0.02
                if abs(startTime - oldStart) > 0.02 || abs(endTime - oldEnd) > 0.02 { onSelectionChanged() }
            }

            HStack {
                Text("Đã chọn \(max(0, Int((endTime - startTime).rounded()))) giây")
                Spacer()
                Text("Tối đa 15 giây")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(UsTwoTheme.textSecondary)
            .monospacedDigit()
        }
        .task(id: sourceURL) {
            let data = await CameraMediaProcessor.videoTimelineThumbnails(inputURL: sourceURL, count: 10, maximumDimension: 240)
            guard !Task.isCancelled else { return }
            thumbnails = data.compactMap { UIImage(data: $0) }
        }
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
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pendingSelectedPhoto: PhotosPickerItem?
#if USTWO_PREVIEW
    @State private var showPreviewMediaPicker = false
#endif
    @State private var chatMediaPreparationError: String?
    @State private var selectedChatMediaRequestId = UUID()
    @State private var pendingPhotoData: Data?
    @State private var pendingVideoURL: URL?
    @State private var pendingVideoData: Data?
    @State private var chatVideoSourceURL: URL?
    @State private var chatVideoSourceDuration = 0.0
    @State private var chatVideoTrimStart = 0.0
    @State private var chatVideoTrimEnd = 0.0
    @State private var chatVideoDefaultTrimEnd = 0.0
    @State private var chatVideoTrimWasEdited = false
    @State private var showChatVideoTrim = false
    @State private var pendingPhotoCaption = ""
    @State private var isSendingPhoto = false
    @State private var isProcessingChatVideo = false
    @State private var isOneTimePhotoSend = false
    @State private var showDiscardChatMediaConfirmation = false
    @State private var showChatCaptionEmojiPicker = false
    @State private var chatCaptionEditor: UITextView?

    @State private var expandedTimestampMessageId: UUID?
    @State private var showExpandedComposerActions = false
    @State private var doubleTapHeartMessageId: UUID?

    @State private var fullScreenImageData: Data?
    @State private var pendingOneTimeMessage: ChatMessageItem?
    @State private var openedOneTimeImageData: Data?
    @State private var consumedOneTimeLocalIds: Set<UUID> = []
    @State private var oneTimeError: String?

    @State private var isNearBottom = true
    @State private var hasUnreadBelow = false
    @State private var hasScrolledInitially = false
    @State private var scrollToBottomTrigger = 0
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
            let body = msg.body ?? ""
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
                    Divider().overlay(UsTwoTheme.divider)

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

                    if let oneTimeError {
                        HStack {
                            Text(oneTimeError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer()
                            Button("Đóng") { self.oneTimeError = nil }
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
                                            ForEach(Array(displayedMessages.enumerated()), id: \.element.id) { idx, msg in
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
                            // Keep the newest message attached to the composer as the keyboard changes viewport height.
                            .defaultScrollAnchor(.bottom, for: .initialOffset)
                            .defaultScrollAnchor(.bottom, for: .sizeChanges)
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
                            .contentShape(Rectangle())
                            .onTapGesture {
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
                                guard tab == .chat else { return }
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
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(60))
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                    }
                                    hasUnreadBelow = false
                                }
                            }
                            .onChange(of: isComposerFocused) { _, focused in
                                if focused {
                                    showExpandedComposerActions = false
                                }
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
                                if !hasScrolledInitially || isNearBottom || last.senderId == env.activeUserId {
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(40))
                                        withAnimation(UsTwoTheme.quickAnimation) {
                                            proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        }
                                        isNearBottom = true
                                        hasScrolledInitially = true
                                        hasUnreadBelow = false
                                    }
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

                    composerArea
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
                dismissChatKeyboard()
                activeVoiceRequestId = nil
                env.voiceHaptic.cancelPendingRecordingRequest()
                if env.voiceHaptic.hasRecordingSession {
                    Task { _ = await env.voiceHaptic.finishRecording() }
                }
                env.voiceHaptic.stopAllPlayback()
            }
            .sheet(isPresented: $showChatInfoSheet) {
                chatInfoSheet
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
                        simplePhotoLightbox(image: img, isOneTime: false) {
                            fullScreenImageData = nil
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { openedOneTimeImageData != nil },
                set: { if !$0 { openedOneTimeImageData = nil } }
            )) {
                if let data = openedOneTimeImageData, let img = UIImage(data: data) {
                    simplePhotoLightbox(image: img, isOneTime: true) {
                        openedOneTimeImageData = nil
                    }
                }
            }
            .alert(
                "Mở ảnh chỉ xem 1 lần?",
                isPresented: Binding(
                    get: { pendingOneTimeMessage != nil },
                    set: { if !$0 { pendingOneTimeMessage = nil } }
                )
            ) {
                Button("Hủy", role: .cancel) { pendingOneTimeMessage = nil }
                Button("Mở ngay") {
                    if let target = pendingOneTimeMessage {
                        pendingOneTimeMessage = nil
                        Task { await consumeOneTimeMedia(target) }
                    }
                }
            } message: {
                Text("Ảnh sẽ không thể mở lại sau khi bạn đóng.")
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
        let snippet: String = {
            if let body = current.body, !body.isEmpty { return body }
            if current.kind == "voice" { return "Tin nhắn thoại" }
            if current.kind == "sticker" { return "Nhãn dán" }
            return "Ảnh"
        }()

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
                    ZStack(alignment: isSelf ? .bottomLeading : .bottomTrailing) {
                        Group {
                            if let target = replyTarget {
                                let isBorderlessSticker = msg.kind == "sticker" && msg.recalledAt == nil && !msg.isOneTime
                                VStack(alignment: .leading, spacing: 0) {
                                    Button {
                                        onTapQuote(target.id)
                                    } label: {
                                        attachedQuoteHeader(target: target)
                                    }
                                    .buttonStyle(.plain)

                                    if isBorderlessSticker {
                                        stickerContent(msg)
                                    } else {
                                        bubbleInnerContent(msg, isSelf: isSelf)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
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
                                .frame(maxWidth: 252, alignment: .leading)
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
                            guard !isRecalled else { return }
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
                            guard !isRecalled else { return }
                            UsTwoHaptics.medium()
                            dismissChatKeyboard()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                actionOverlayMessage = msg
                            }
                        }

                        // Meta-style overlapping reaction pill tucked neatly on bottom corner of bubble
                        if showReactions {
                            let emojis = Array(msg.reactions.values)
                            HStack(spacing: 2) {
                                Text(emojis.joined(separator: ""))
                                    .font(.system(size: 13))
                                if emojis.count > 1 {
                                    Text("\(emojis.count)")
                                        .font(.system(size: 11, weight: .semibold))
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
                                    Button("Chưa gửi · Thử lại") {
                                        Task {
                                            await env.syncEngine.flushItem(clientId: msg.clientMessageId, activeSenderId: env.activeUserId)
                                            await env.refreshDelta()
                                        }
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.statusDanger)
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
                                Group {
                                    if let target = replyTarget {
                                        VStack(alignment: .leading, spacing: 0) {
                                            attachedQuoteHeader(target: target)
                                            if msg.kind == "sticker", msg.recalledAt == nil, !msg.isOneTime {
                                                stickerContent(msg)
                                            } else {
                                                bubbleInnerContent(msg, isSelf: isSelf)
                                                    .padding(.horizontal, 14)
                                                    .padding(.vertical, 10)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                                                    .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                            }
                                        }
                                        .frame(maxWidth: 268, alignment: .leading)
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
                                    isComposerFocused = true
                                }
                                Divider().overlay(UsTwoTheme.divider)

                                overlayActionButton(
                                    title: msg.isPinned ? "Bỏ ghim" : "Ghim tin nhắn",
                                    icon: msg.isPinned ? "pin.slash" : "pin"
                                ) {
                                    actionOverlayMessage = nil
                                    Task { await togglePin(msg) }
                                }

                                if let body = msg.body, !body.isEmpty {
                                    Divider().overlay(UsTwoTheme.divider)
                                    overlayActionButton(title: "Sao chép", icon: "doc.on.doc") {
                                        UIPasteboard.general.string = body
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

    private func attachedQuoteHeader(target: ChatMessageItem) -> some View {
        let senderLabel = target.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let snippet: String = {
            if target.recalledAt != nil { return "Tin nhắn đã thu hồi" }
            if target.isOneTime { return "Ảnh chỉ xem 1 lần" }
            if let body = target.body, !body.isEmpty { return body }
            return target.kind == "voice" ? "Tin nhắn thoại" : "Ảnh"
        }()

        return HStack(spacing: 9) {
            Capsule()
                .fill(UsTwoTheme.accent)
                .frame(width: 2.5, height: 38)

            // Never leak thumbnail for recalled or one-time media!
            if target.recalledAt == nil && !target.isOneTime, let mediaId = target.mediaId {
                ChatMediaThumbnailView(mediaId: mediaId, width: 42, height: 42) { _ in }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            VStack(alignment: .leading, spacing: 0) {
                ChatMediaThumbnailView(mediaId: mediaId, width: 256, height: 228) { data in
                    fullScreenImageData = data
                }
                if let body = msg.body, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 16))
                        .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(width: 256, alignment: .leading)
                        .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isComposerFocused { dismissChatKeyboard() }
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
            let consumed = consumedOneTimeLocalIds.contains(msg.id)
            Button {
                guard !consumed else { return }
                pendingOneTimeMessage = msg
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: consumed ? "checkmark.circle" : "1.circle")
                        .font(.body)
                    Text(consumed ? "Đã xem (chỉ xem 1 lần)" : "Ảnh chỉ xem 1 lần")
                        .font(.subheadline.weight(.medium))
                }
            }
            .disabled(consumed)
        } else if msg.kind == "voice" {
            voiceBubbleContent(msg, isSelf: isSelf)
        } else if msg.kind == "sticker" {
            stickerContent(msg)
        } else {
            Text(msg.body ?? "")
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
                    let active = isThisPlaying ? (frac <= progress) : true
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
        VStack(spacing: 6) {
            if let reply = env.replyingToMessage {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 2.5, height: 18)
                    Text("Trả lời: \(reply.body ?? "Khoảnh khắc")")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button { env.replyingToMessage = nil } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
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
                        env.pendingOpenCameraSheet = true
                        env.selectedTab = .capture
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 32, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Mở máy ảnh Khoảnh khắc")

                    PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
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
                                    ChatMediaThumbnailView(mediaId: mid, width: 104, height: 104) { data in
                                        showChatInfoSheet = false
                                        fullScreenImageData = data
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
                                        Text(msg.body ?? (msg.kind == "voice" ? "Tin nhắn thoại" : "Ảnh"))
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
            .navigationTitle("Thông tin trò chuyện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showChatInfoSheet = false }
                }
            }
        }
    }

    private func simplePhotoLightbox(image: UIImage, isOneTime: Bool, onClose: @escaping () -> Void) -> some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            VStack {
                HStack {
                    if isOneTime {
                        Text("Ảnh chỉ xem 1 lần")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Đóng ảnh")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Spacer()
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                Spacer()
            }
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

    /// Strict U20 read-receipt gate: only marks read when active, unlocked, enabled in PrivacySettings, near bottom, and not searching.
    private func markLatestPartnerMessageReadIfPermitted() async {
        guard scenePhase == .active,
              env.appLock.isUnlocked,
              env.selectedTab == .chat,
              env.sharingSettings.shareReadReceipts,
              isNearBottom,
              !showSearch else { return }
        if let lastPartner = env.messages.last(where: { $0.senderId != env.activeUserId }) {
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
        } else {
            oneTimeError = "Không tải được đoạn thoại này."
        }
    }

    private func consumeOneTimeMedia(_ msg: ChatMessageItem) async {
        oneTimeError = nil
        do {
            let data = try await env.gateway.openOneTimeMedia(messageId: msg.id)
            consumedOneTimeLocalIds.insert(msg.id)
            openedOneTimeImageData = data
        } catch {
            oneTimeError = error.localizedDescription
        }
    }

    private func sendTextMessage() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let rawText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else { return }
        draftText = ""
        let replyMsg = env.replyingToMessage
        env.replyingToMessage = nil

        // Synthetic moment references ("moment-ref:...") have no row in public.messages -> avoid FK violation
        let isSyntheticMomentRef = replyMsg?.clientMessageId.hasPrefix("moment-ref:") == true
        let replyId: UUID? = isSyntheticMomentRef ? nil : replyMsg?.id
        let text: String = {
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
        let optimistic = ChatMessageItem(
            id: UUID(), seq: env.lastSeq + 1, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "text", body: text, mediaId: nil, momentId: nil,
            replyToMessageId: replyId, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil,
            scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: env.clock.now
        )
        env.mergeMessages([optimistic])

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
            oneTimeError = "Chưa gửi được tin nhắn: \(reason)"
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
        oneTimeError = nil
        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            oneTimeError = target.error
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
            oneTimeError = "Chưa lưu được nhãn dán. Thử lại nhé."
            return
        }

        let optimistic = ChatMessageItem(
            id: UUID(), seq: env.lastSeq + 1, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "sticker", body: nil, mediaId: nil, momentId: nil,
            replyToMessageId: target.id, stickerKey: sticker.key, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil,
            scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: env.clock.now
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
            oneTimeError = "Chưa gửi được nhãn dán: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func resolveReplyTarget(_ reply: ChatMessageItem?) -> (id: UUID?, error: String?) {
        guard let reply else { return (nil, nil) }
        guard !reply.clientMessageId.hasPrefix("moment-ref:") else {
            return (nil, "Hãy bỏ liên kết Khoảnh khắc trước khi gửi nhãn dán hoặc tin thoại.")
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
        } else if showChatVideoTrim, let sourceURL = chatVideoSourceURL {
            VideoTrimEditorView(
                sourceURL: sourceURL,
                initialStartTime: chatVideoTrimStart,
                initialEndTime: chatVideoTrimEnd,
                preserveAspectRatio: true,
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
                    oneTimeError = nil
                } catch {
                    try? FileManager.default.removeItem(at: outputURL)
                    oneTimeError = "Chưa lưu được đoạn video. Hãy thử lại."
                    showChatVideoTrim = false
                }
            }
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
        pendingPhotoCaption = referenceScene ? "Bé ngủ quên rồi nè" : ""
        isOneTimePhotoSend = referenceScene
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
                    isOneTimePhotoSend = false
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
                                PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
                                    Text("Chọn lại")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(minHeight: 40)
                                }
                            }
                        }
                    }
                    if let oneTimeError, chatMediaPreparationError == nil {
                        Text(oneTimeError)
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
                            Image(systemName: "arrowshape.turn.up.left")
                                .foregroundStyle(UsTwoTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Đang trả lời \(reply.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(reply.recalledAt != nil
                                     ? "Tin nhắn đã được thu hồi"
                                     : (reply.isOneTime
                                        ? "Ảnh xem một lần"
                                        : (reply.body ?? (reply.kind == "photo" ? "Ảnh" : (reply.kind == "voice" ? "Tin nhắn thoại" : "Tin nhắn")))))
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
                        .background(UsTwoTheme.quoteSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let videoURL = pendingVideoURL ?? chatVideoSourceURL {
                        let isTrimmedOutput = pendingVideoURL != nil && pendingVideoURL != chatVideoSourceURL
                        let previewStart = isTrimmedOutput ? 0 : chatVideoTrimStart
                        let previewEnd = isTrimmedOutput
                            ? max(0.2, chatVideoTrimEnd - chatVideoTrimStart)
                            : chatVideoTrimEnd
                        ChatMediaVideoPreview(url: videoURL, startTime: previewStart, endTime: previewEnd)
                    } else if let data = pendingPhotoData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 340)
                            .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .onTapGesture { fullScreenImageData = data }
                            .accessibilityHint("Chạm để xem ảnh lớn")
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
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: "1.circle")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(isOneTimePhotoSend ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                            Toggle("Chỉ xem 1 lần", isOn: $isOneTimePhotoSend)
                                .tint(UsTwoTheme.accent)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 50)
                        Text(isOneTimePhotoSend ? "\(env.partnerDisplayLabel) chỉ mở được ảnh này một lần." : "\(env.partnerDisplayLabel) có thể xem lại ảnh này.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.leading, 42)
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
                    PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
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
                Text("Lời nhắn, đoạn video và chế độ riêng tư sẽ bị bỏ. Bản nháp tin nhắn trong Chat vẫn được giữ.")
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
            PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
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
            oneTime: isOneTimePhotoSend,
            videoRangeChanged: chatVideoTrimWasEdited
        )
    }

    private func prepareSelectedChatPhoto(item: PhotosPickerItem, requestId: UUID) async {
        defer {
            if selectedChatMediaRequestId == requestId { selectedPhoto = nil }
        }
        guard selectedChatMediaRequestId == requestId else { return }
        isProcessingChatVideo = true
        oneTimeError = nil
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
                pendingVideoURL = picked.url
                pendingVideoData = nil
                chatVideoSourceURL = picked.url
                chatVideoSourceDuration = duration
                chatVideoTrimStart = 0
                chatVideoTrimEnd = min(duration, 15)
                chatVideoDefaultTrimEnd = min(duration, 15)
                chatVideoTrimWasEdited = false
                if !hadExistingDraft { pendingPhotoCaption = "" }
                if isOneTimePhotoSend {
                    isOneTimePhotoSend = false
                    oneTimeError = "Video không hỗ trợ chế độ xem một lần. Đã tắt chế độ này cho video."
                } else {
                    isOneTimePhotoSend = false
                }
                chatMediaPreparationError = nil
                pendingSelectedPhoto = nil
                pickedURL = nil
            } catch {
                if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
                if selectedChatMediaRequestId == requestId {
                    chatMediaPreparationError = "Không thể tải video này. Hãy thử lại hoặc chọn video khác."
                    oneTimeError = chatMediaPreparationError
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
                guard let result = CameraMediaProcessor.sanitizeAndCompress(imageData: source, maxDimension: 2048, quality: 0.86) else {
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
            pendingVideoURL = nil
            pendingVideoData = nil
            chatVideoSourceURL = nil
            chatVideoSourceDuration = 0
            chatVideoTrimStart = 0
            chatVideoTrimEnd = 0
            chatVideoDefaultTrimEnd = 0
            chatVideoTrimWasEdited = false
            if !hadExistingDraft { pendingPhotoCaption = "" }
                isOneTimePhotoSend = ChatMediaDraftPolicy.keepsOneTimePrivacy(
                    isVideo: false,
                    replacingExistingMedia: hadExistingDraft,
                    previousValue: isOneTimePhotoSend
                )
            chatMediaPreparationError = nil
            pendingSelectedPhoto = nil
            if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
        } catch {
            if let pickedURL { try? FileManager.default.removeItem(at: pickedURL) }
            if selectedChatMediaRequestId == requestId {
                chatMediaPreparationError = "Chưa tải được ảnh. Hãy thử lại hoặc chọn ảnh khác."
                oneTimeError = chatMediaPreparationError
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
        pendingVideoURL = nil
        pendingVideoData = nil
        chatVideoSourceURL = nil
        chatVideoSourceDuration = 0
        chatVideoTrimStart = 0
        chatVideoTrimEnd = 0
        chatVideoDefaultTrimEnd = 0
        chatVideoTrimWasEdited = false
        pendingPhotoCaption = ""
        isOneTimePhotoSend = false
        pendingSelectedPhoto = nil
        selectedPhoto = nil
        chatMediaPreparationError = nil
        oneTimeError = nil
    }

    private func sendPendingChatPhoto() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        guard !isSendingPhoto, !isProcessingChatVideo else { return }
        isSendingPhoto = true
        oneTimeError = nil
        defer { isSendingPhoto = false }

        let trimmed = pendingPhotoCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ChatMediaDraftPolicy.isCaptionWithinLimit(trimmed) else {
            oneTimeError = "Lời nhắn không được vượt quá 4.000 ký tự. Nội dung vẫn được giữ lại."
            return
        }

        let isVideo = chatVideoSourceURL != nil
        let kind = isVideo ? "video" : "photo"
        guard isVideo ? (chatVideoSourceURL != nil) : (pendingPhotoData != nil) else { return }
        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            oneTimeError = target.error
            return
        }
        let requestId = selectedChatMediaRequestId
        let oneTime = !isVideo && isOneTimePhotoSend

        var mediaData: Data?
        if isVideo {
            if let pendingVideoData {
                mediaData = pendingVideoData
            } else if let sourceURL = chatVideoSourceURL {
                let start = max(0, chatVideoTrimStart)
                let end = min(chatVideoSourceDuration, chatVideoTrimEnd)
                guard start.isFinite, end.isFinite, end > start, end - start <= 15.001 else {
                    oneTimeError = "Đoạn video không hợp lệ. Hãy chọn lại đoạn muốn gửi."
                    return
                }
                let range = CMTimeRange(
                    start: CMTime(seconds: start, preferredTimescale: 600),
                    duration: CMTime(seconds: end - start, preferredTimescale: 600)
                )
                guard let processed = await CameraMediaProcessor.processVideo(
                    inputURL: sourceURL,
                    selectedTimeRange: range,
                    maxDurationSeconds: 15,
                    preserveAspectRatio: true
                ), CameraMediaProcessor.isMP4VideoData(processed.mp4Data),
                   processed.durationSeconds.isFinite, processed.durationSeconds > 0,
                   processed.durationSeconds <= 15.001 else {
                    oneTimeError = "Chưa thể xuất đoạn video đã chọn. Hãy thử lại hoặc chọn đoạn ngắn hơn."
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
            oneTimeError = "Phiên Chat đã thay đổi. Hãy mở lại media trước khi gửi."
            return
        }
        if isVideo && !CameraMediaProcessor.isMP4VideoData(mediaData) {
            oneTimeError = "Tệp video không hợp lệ. Hãy chọn lại video."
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
                oneTimeError = "Phiên Chat đã thay đổi. Hãy mở lại media trước khi gửi."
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
            oneTimeError = "Chưa lưu được media. Hãy thử lại; nội dung và trả lời vẫn được giữ."
            return
        }

        var optimistic = ChatMessageItem(
            id: UUID(), seq: env.lastSeq + 1, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: kind, body: trimmed.isEmpty ? nil : trimmed,
            mediaId: nil, momentId: nil, replyToMessageId: target.id, stickerKey: nil,
            isPinned: false, isFavorite: false, isOneTime: oneTime, disappearAfterSeconds: nil,
            expiresAt: nil, scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: env.clock.now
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
            oneTimeError = "Chưa gửi được media: \(reason)"
        } else {
            if env.couple?.id == couple.id && env.activeUserId == uid {
                await env.refreshDelta()
            }
        }
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        oneTimeError = nil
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
            oneTimeError = "Chưa lưu được bản ghi. Hãy thử lại."
            return
        }
        guard !data.isEmpty,
              let actualSeconds = await VoiceAndHapticService.audioDuration(for: url),
              VoiceRecordingPolicy.isValidDuration(actualSeconds) else {
            oneTimeError = "Bản ghi không hợp lệ. Hãy ghi lại rồi thử gửi."
            return
        }

        let reply = env.replyingToMessage
        let target = resolveReplyTarget(reply)
        guard target.error == nil else {
            oneTimeError = target.error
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
            oneTimeError = "Chưa lưu được bản ghi. Hãy thử lại."
            return
        }

        let optimistic = ChatMessageItem(
            id: UUID(), seq: env.lastSeq + 1, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "voice", body: formatDuration(max(1, actualSeconds.rounded())),
            mediaId: nil, momentId: nil, replyToMessageId: target.id, stickerKey: nil,
            isPinned: false, isFavorite: false, isOneTime: false, disappearAfterSeconds: nil,
            expiresAt: nil, scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: env.clock.now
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
            oneTimeError = "Chưa gửi được tin nhắn thoại: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func recall(_ msg: ChatMessageItem) async {
        oneTimeError = nil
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
            oneTimeError = "Chưa thu hồi được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func react(_ msg: ChatMessageItem, emoji: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        oneTimeError = nil
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].reactions[uid] = emoji
        }
        do {
            try await env.gateway.reactToMessage(coupleId: couple.id, messageId: msg.id, emoji: emoji)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            oneTimeError = "Chưa thả cảm xúc được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func togglePin(_ msg: ChatMessageItem) async {
        oneTimeError = nil
        let nextState = !msg.isPinned
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].isPinned = nextState
        }
        do {
            try await env.gateway.togglePinMessage(messageId: msg.id, isPinned: nextState)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            oneTimeError = "Chưa ghim được tin nhắn: \(error.localizedDescription)"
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
private struct ChatMediaThumbnailView: View {
    @Environment(AppEnvironment.self) private var env
    let mediaId: UUID
    let width: CGFloat
    let height: CGFloat
    let onTap: (Data) -> Void
    @State private var loadedData: Data?
    @State private var videoPoster: UIImage?

    init(mediaId: UUID, width: CGFloat = 210, height: CGFloat = 220, onTap: @escaping (Data) -> Void) {
        self.mediaId = mediaId
        self.width = width
        self.height = height
        self.onTap = onTap
    }

    var body: some View {
        Group {
            if let data = loadedData ?? env.mediaCache[mediaId] {
                if CameraMediaProcessor.isMP4VideoData(data) {
                    ZStack {
                        if let poster = videoPoster {
                            Image(uiImage: poster)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.black.opacity(0.85)
                        }
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: min(44, width * 0.25)))
                            .foregroundStyle(.white.opacity(0.94))
                            .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    }
                    .frame(width: width, height: height)
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onTap(data)
                    }
                } else if let uiImage = UIImage(data: data) {
                    Color.clear
                        .frame(width: width, height: height)
                        .overlay {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onTap(data)
                        }
                } else {
                    ZStack {
                        UsTwoTheme.surfaceElevated
                        Image(systemName: "photo")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    .frame(width: width, height: height)
                }
            } else {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    ProgressView()
                        .tint(UsTwoTheme.textSecondary)
                }
                .frame(width: width, height: height)
            }
        }
        .task(id: mediaId) {
            let resolved: Data?
            if let existing = loadedData ?? env.mediaCache[mediaId] {
                resolved = existing
            } else {
                resolved = await env.loadMediaData(mediaId: mediaId)
            }
            loadedData = resolved
            if let data = resolved, CameraMediaProcessor.isMP4VideoData(data),
               let thumbBytes = CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 360) {
                videoPoster = UIImage(data: thumbBytes)
            }
        }
    }
}

private struct ChatFullScreenVideoView: View {
    let mp4Data: Data
    let onClose: () -> Void
    @State private var player: AVPlayer?
    @State private var tempURL: URL?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                ProgressView().tint(.white)
            }
            Button {
                player?.pause()
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(18)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_vid_\(UUID().uuidString.lowercased()).mp4")
            try? mp4Data.write(to: url, options: .atomic)
            tempURL = url
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
            if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        }
    }
}
