import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// Tab 3: Chụp — M02 Minimal Black Camera + M07 Editorial Review & Send (U11–U15 / B04–B05)
/// - Pure black M02 camera viewfinder (4:5 with rule-of-thirds grid), Flash/Ảnh/Timer top bar,
///   cancellable timer task on tab leave/background/lock/PhotosPicker, white concentric shutter.
/// - M07 warm ivory review screen with real 90° rotate edit, underlined caption, segmented destination,
///   allowWidget DEFAULT OFF (false), and exact outbox clientId status tracking (no false success).
public struct CaptureTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveCameraController()

    @State private var capturedData: Data?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var caption = ""
    @State private var sendDestination: SendDestination = .moment
    @State private var allowWidget = false // M07 / U13: default OFF
    @State private var isOneTime = false
    @State private var timerSeconds = 0
    @State private var countdownRemaining = 0
    @State private var countdownTask: Task<Void, Never>?

    @State private var isSending = false
    @State private var pendingClientId: String?
    @State private var deliveryStatusText: String?
    @State private var sendError: String?
    @State private var isQueuedOfflineNotice = false

    enum SendDestination: String, CaseIterable, Identifiable {
        case moment
        case chatOnly
        var id: String { rawValue }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let rawData = capturedData, let uiImage = UIImage(data: rawData) {
                    reviewAndSendView(image: uiImage, rawData: rawData)
                } else {
                    cameraViewfinderView
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                if capturedData == nil {
                    Task { await camera.checkAndStart() }
                }
            }
            .onDisappear {
                cancelCountdown()
                camera.stop()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    cancelCountdown()
                    camera.stop()
                } else if env.selectedTab == .capture && capturedData == nil && env.appLock.isUnlocked {
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: env.appLock.isUnlocked) { _, unlocked in
                if !unlocked {
                    cancelCountdown()
                    camera.stop()
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                cancelCountdown()
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        capturedData = data
                        pendingClientId = nil
                        sendError = nil
                        isQueuedOfflineNotice = false
                        camera.stop()
                    }
                    selectedPhotoItem = nil
                }
            }
        }
    }

    // MARK: - M02 Pure Black Camera

    private var cameraViewfinderView: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top camera bar (Flash · Ảnh · Timer)
                HStack {
                    Button {
                        UsTwoHaptics.light()
                        camera.flashMode = (camera.flashMode == .off) ? .on : .off
                    } label: {
                        Image(systemName: camera.flashMode == .on ? "bolt.fill" : "bolt.slash")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(camera.flashMode == .on ? .yellow : .white)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(camera.flashMode == .on ? "Tắt đèn flash" : "Bật đèn flash")

                    Spacer()

                    Text("Ảnh")
                        .font(.headline.weight(.medium))
                        .foregroundStyle(.white)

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
                        .foregroundStyle(timerSeconds > 0 ? UsTwoTheme.accent : .white)
                        .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(timerSeconds == 0 ? "Bật hẹn giờ chụp" : "Hẹn giờ \(timerSeconds) giây")
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 8 : 44)
                #else
                .padding(.top, 8)
                #endif

                Spacer(minLength: 10)

                // 4:5 Viewfinder with subtle rule-of-thirds grid
                ZStack {
                    if camera.isAuthorized && camera.isCameraHardwareAvailable {
                        CameraPreviewRepresentable(session: camera.session)
                    } else if isPreviewSimulatorFallbackAllowed {
                        previewSimulatedViewfinder
                    } else {
                        cameraFallbackSurface
                    }

                    RuleOfThirdsGridOverlay()
                        .allowsHitTesting(false)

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
                    }
                }
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Spacer(minLength: 16)

                // Bottom M02 Shutter Dock: Last Photo Thumb · Concentric White Shutter · Flip
                HStack {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        lastPhotoThumb
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(.white.opacity(0.35), lineWidth: 1)
                            )
                    }
                    .frame(width: 56, height: 56)
                    .accessibilityLabel("Chọn ảnh từ thư viện")

                    Spacer()

                    Button {
                        UsTwoHaptics.medium()
                        triggerCaptureWithTimer()
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(.white, lineWidth: 3)
                                .frame(width: 78, height: 78)
                            Circle()
                                .fill(.white)
                                .frame(width: 64, height: 64)
                        }
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(countdownRemaining > 0 || (!(camera.isAuthorized && camera.isCameraHardwareAvailable) && !isPreviewSimulatorFallbackAllowed))
                    .opacity(((camera.isAuthorized && camera.isCameraHardwareAvailable) || isPreviewSimulatorFallbackAllowed) ? 1.0 : 0.4)
                    .accessibilityLabel("Chụp ảnh")

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        camera.flipCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                    }
                    .disabled(!(camera.isAuthorized && camera.isCameraHardwareAvailable))
                    .opacity((camera.isAuthorized && camera.isCameraHardwareAvailable) ? 1.0 : 0.4)
                    .accessibilityLabel("Đổi camera trước sau")
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 22)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var isPreviewSimulatorFallbackAllowed: Bool {
        #if USTWO_PREVIEW
        return true
        #else
        return false
        #endif
    }

    private var lastPhotoThumb: some View {
        Color.clear
            .background(Color.white.opacity(0.14))
            .overlay {
                if let latest = env.moments.first,
                   let data = latest.localThumbnailData ?? env.mediaCache[latest.mediaId],
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .clipped()
    }

    private var previewSimulatedViewfinder: some View {
        Color(white: 0.08)
            .overlay {
                if let previewMoment = env.moments.dropFirst().first ?? env.moments.first,
                   let data = previewMoment.localThumbnailData ?? env.mediaCache[previewMoment.mediaId],
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .opacity(0.72)
                }
            }
            .clipped()
    }

    private var cameraFallbackSurface: some View {
        ZStack {
            Color(white: 0.11)
            VStack(spacing: 14) {
                Image(systemName: "camera")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Chưa có quyền máy ảnh")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Bạn có thể chọn ảnh sẵn có từ thư viện hoặc bật quyền máy ảnh trong Cài đặt.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                // U11: Library picker is FIRST primary action when camera denied
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Text("Chọn từ thư viện")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                        .background(.white)
                        .clipShape(Capsule())
                }

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Mở Cài đặt")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                }

                #if USTWO_PREVIEW
                Button {
                    capturedData = PreviewAssetFactory.makeSamplePhoto(
                        index: Int.random(in: 0..<10),
                        title: "Khoảnh khắc mới",
                        isLandscape: false
                    )
                } label: {
                    Text("Dùng ảnh mẫu Preview")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .underline()
                }
                #endif
            }
        }
    }

    // MARK: - M07 Review & Send Screen

    private func reviewAndSendView(image: UIImage, rawData: Data) -> some View {
        let partnerName = env.partnerDisplayLabel

        return ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: Chụp lại | Gửi ảnh | Xoay 90° (real working edit button!)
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
                    .disabled(isSending)

                    Spacer()

                    Text("Gửi ảnh")
                        .font(.headline)
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        if let rotated = rotateImage90Degrees(rawData) {
                            capturedData = rotated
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
                    VStack(alignment: .leading, spacing: 18) {
                        // Clean photo preview — ZERO text overlay on image
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(UsTwoTheme.divider, lineWidth: 1)
                            )

                        // Underlined caption input + pencil icon (M07)
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Thêm chú thích…", text: $caption)
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Image(systemName: "pencil")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        // Segmented destination selector: Khoảnh khắc | Chỉ trong chat (M07)
                        Picker("Nơi gửi", selection: $sendDestination) {
                            Text("Khoảnh khắc").tag(SendDestination.moment)
                            Text("Chỉ trong chat").tag(SendDestination.chatOnly)
                        }
                        .pickerStyle(.segmented)

                        // Destination-specific honest toggle & explanation
                        VStack(alignment: .leading, spacing: 8) {
                            if sendDestination == .moment {
                                Toggle("Hiện trên widget", isOn: $allowWidget)
                                    .font(.body)
                                    .tint(UsTwoTheme.accent)

                                Text(allowWidget
                                     ? "\(partnerName) sẽ thấy ảnh trong chat, album và widget."
                                     : "\(partnerName) sẽ thấy ảnh trong chat và album.")
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            } else {
                                Toggle("Chỉ xem 1 lần", isOn: $isOneTime)
                                    .font(.body)
                                    .tint(UsTwoTheme.accent)

                                Text("Ảnh chỉ hiển thị trong Chat, không lưu vào Album hay Widget.")
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }

                        // Real delivery feedback (U15 / B04)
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

            if camera.isAuthorized && camera.isCameraHardwareAvailable,
               let data = await camera.capturePhoto(), !Task.isCancelled {
                capturedData = data
                pendingClientId = nil
                sendError = nil
                isQueuedOfflineNotice = false
                camera.stop()
            } else {
                #if USTWO_PREVIEW
                capturedData = PreviewAssetFactory.makeSamplePhoto(
                    index: 2,
                    title: "Khoảnh khắc mới",
                    isLandscape: false
                )
                pendingClientId = nil
                sendError = nil
                isQueuedOfflineNotice = false
                #endif
            }
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = 0
    }

    private func resetAfterCancelOrDiscard() {
        capturedData = nil
        caption = ""
        allowWidget = false
        isOneTime = false
        pendingClientId = nil
        sendError = nil
        deliveryStatusText = nil
        isQueuedOfflineNotice = false
        Task { await camera.checkAndStart() }
    }

    private func sendProcessedPhoto(rawData: Data) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSending = true
        sendError = nil
        deliveryStatusText = "Đang gửi..."
        defer { isSending = false }

        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: rawData) else {
            deliveryStatusText = nil
            sendError = "Không thể xử lý ảnh. Hãy thử chọn ảnh khác."
            return
        }

        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = "upload_\(UUID().uuidString.lowercased()).jpg"

        do {
            _ = try env.mediaStore.writeProtectedData(processed.fullJpegData, filename: filename)
            let outbox: OutboxItem
            if sendDestination == .moment {
                outbox = env.syncEngine.enqueueMoment(
                    coupleId: couple.id,
                    senderId: uid,
                    localMediaFilename: filename,
                    caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
                    allowWidget: allowWidget,
                    existingClientId: pendingClientId
                )
            } else {
                outbox = env.syncEngine.enqueueMessage(
                    coupleId: couple.id,
                    senderId: uid,
                    kind: "photo",
                    body: trimmedCaption.isEmpty ? nil : trimmedCaption,
                    localMediaFilename: filename,
                    isOneTime: isOneTime,
                    existingClientId: pendingClientId
                )
            }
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
        let dest = sendDestination
        capturedData = nil
        caption = ""
        allowWidget = false
        isOneTime = false
        pendingClientId = nil
        sendError = nil
        deliveryStatusText = nil
        isQueuedOfflineNotice = false
        env.selectedTab = (dest == .moment) ? .home : .chat
    }

    private func rotateImage90Degrees(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let newSize = CGSize(width: image.size.height, height: image.size.width)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let rotated = renderer.image { ctx in
            ctx.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.cgContext.rotate(by: .pi / 2)
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height
            ))
        }
        return rotated.jpegData(compressionQuality: 0.90)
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
            .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
        }
    }
}

private struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
