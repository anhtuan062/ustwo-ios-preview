import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// Tab 3: Chụp — UsTwo V6 Black Camera (mockups/03-Chup.png) & M07 Editorial Review (U11–U15, V6-08, V6-11)
/// - Pure black camera canvas, Flash / "Ảnh" (mode menu -> Ảnh đôi) / Timer top bar.
/// - Rounded 18pt viewfinder with toggleable thin 1/3 grid & real 1×/2× zoom pill (hardware-backed).
/// - Bottom shutter dock: rounded gallery thumb, 76pt double-ring white shutter, dark-circle flip camera.
/// - Reply-Camera context from Home: displays small quoted photo pill, defaults to Chat reply bound to exact source message,
///   cancel returns cleanly to exact Home moment, never leaks widget permission.
public struct CaptureTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveCameraController()

    @State private var capturedData: Data?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var caption = ""
    @State private var sendDestination: SendDestination = .moment
    @State private var allowWidget = true // Default ON for moments (user preference: always show on widget, no toggle clutter)
    @State private var isOneTime = false
    @State private var timerSeconds = 0
    @State private var countdownRemaining = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var showGridLines = true
    @State private var zoomLevel: CGFloat = 1.0

    @State private var isSending = false
    @State private var pendingClientId: String?
    @State private var deliveryStatusText: String?
    @State private var sendError: String?
    @State private var isQueuedOfflineNotice = false
    @FocusState private var isCaptionFocused: Bool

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
            .usTwoKeyboardDismissToolbar(label: "Xong")
            .onAppear {
                if env.cameraReplyContext != nil {
                    sendDestination = .chatOnly
                    allowWidget = false
                } else {
                    sendDestination = .moment
                    allowWidget = true
                }
                if capturedData == nil {
                    Task { await camera.checkAndStart() }
                }
            }
            .onDisappear {
                cancelCountdown()
                camera.stop()
            }
            .onChange(of: env.cameraReplyContext?.id) { _, newId in
                if newId != nil {
                    sendDestination = .chatOnly
                    allowWidget = false
                }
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

    // MARK: - V6 Pure Black Camera (03-Chup.png)

    private var cameraViewfinderView: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Top camera bar: Flash · Ảnh (Menu -> Ảnh đôi & Grid) · Timer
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

                    Menu {
                        Button {
                            showGridLines.toggle()
                        } label: {
                            Label(showGridLines ? "Ẩn lưới 1/3" : "Hiện lưới 1/3", systemImage: "grid")
                        }
                        Button {
                            env.cameraReplyContext = nil
                            env.navigateToUs(.duoPhoto)
                        } label: {
                            Label("Ảnh đôi mỗi ngày", systemImage: "rectangle.split.2x1")
                        }
                    } label: {
                        Text("Ảnh")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Chế độ chụp ảnh và lối tắt Ảnh đôi")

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
                        .foregroundStyle(timerSeconds > 0 ? UsTwoTheme.cameraActiveTint : .white)
                        .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(timerSeconds == 0 ? "Bật hẹn giờ chụp" : "Hẹn giờ \(timerSeconds) giây")
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 6 : 40)
                #else
                .padding(.top, 6)
                #endif

                // Reply-Camera Banner when launched from Home's circular camera button (V6-08)
                if let replyMoment = env.cameraReplyContext {
                    HStack(spacing: 10) {
                        MomentImageView(moment: replyMoment)
                            .frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text("Chụp đáp ảnh của \(env.partnerDisplayLabel)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Button("Hủy") {
                            let targetId = replyMoment.id
                            env.cameraReplyContext = nil
                            env.selectedHomeMomentId = targetId
                            env.selectedTab = .home
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.cameraActiveTint)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                }

                // Large rounded viewfinder matching 03-Chup.png
                ZStack(alignment: .bottom) {
                    if camera.isAuthorized && camera.isCameraHardwareAvailable {
                        CameraPreviewRepresentable(session: camera.session)
                    } else if isPreviewSimulatorFallbackAllowed {
                        previewSimulatedViewfinder
                    } else {
                        cameraFallbackSurface
                    }

                    if showGridLines {
                        RuleOfThirdsGridOverlay()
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

                    // 1× zoom toggle pill inside bottom of viewfinder (03-Chup.png)
                    if (camera.isAuthorized && camera.isCameraHardwareAvailable) || isPreviewSimulatorFallbackAllowed {
                        Button {
                            UsTwoHaptics.light()
                            zoomLevel = (zoomLevel == 1.0) ? 2.0 : 1.0
                            camera.setZoom(factor: zoomLevel)
                        } label: {
                            Text(zoomLevel == 1.0 ? "1×" : "2×")
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                        }
                        .padding(.bottom, 12)
                        .accessibilityLabel("Đổi mức thu phóng \(zoomLevel == 1.0 ? "1 lần" : "2 lần")")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 8)
                .padding(.top, 4)

                // Bottom V6 Shutter Dock: Rounded Gallery Thumb · 76pt Double-Ring White Shutter · Dark Circle Flip
                HStack {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        lastPhotoThumb
                            .frame(width: 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(.white.opacity(0.32), lineWidth: 1)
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
                                .stroke(.white, lineWidth: 3.2)
                                .frame(width: 76, height: 76)
                            Circle()
                                .fill(.white)
                                .frame(width: 62, height: 62)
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
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Circle())
                    }
                    .disabled(!camera.isCameraHardwareAvailable)
                    .opacity(camera.isCameraHardwareAvailable ? 1.0 : 0.65)
                    .accessibilityLabel("Đổi camera trước sau")
                }
                .padding(.horizontal, 30)
                .padding(.top, 18)
                .padding(.bottom, 18)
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
                if let latest = env.partnerMoments.first ?? env.moments.first,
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
                #if USTWO_PREVIEW
                if let catData = PreviewAssetFactory.cameraViewfinderCatData(),
                   let img = UIImage(data: catData) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(zoomLevel == 2.0 ? 1.45 : 1.0)
                }
                #endif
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
            }
        }
    }

    // MARK: - M07 Review & Send Screen (V6 Paper Palette)

    private func reviewAndSendView(image: UIImage, rawData: Data) -> some View {
        let partnerName = env.partnerDisplayLabel
        let replyContext = env.cameraReplyContext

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
                    .disabled(isSending)

                    Spacer()

                    Text("Gửi ảnh")
                        .font(UsTwoTheme.editorialTitle(19))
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
                    VStack(alignment: .leading, spacing: 16) {
                        // Quoted Home moment context when replying with a photo (V6-08)
                        if let replyContext {
                            HStack(spacing: 10) {
                                Rectangle()
                                    .fill(UsTwoTheme.accent)
                                    .frame(width: 3, height: 36)
                                    .clipShape(Capsule())
                                MomentImageView(moment: replyContext)
                                    .frame(width: 36, height: 36)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Đang đáp ảnh của \(partnerName)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    if let cap = replyContext.caption, !cap.isEmpty {
                                        Text(cap)
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(UsTwoTheme.quoteSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        // Clean edge-to-edge rounded photo preview with live Locket-style caption overlay
                        ZStack(alignment: .bottom) {
                            Color.clear
                                .aspectRatio(1.0, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .overlay {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .clipped()

                            if !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(caption)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(.black.opacity(0.56))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .padding(.horizontal, 14)
                                    .padding(.bottom, 14)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(UsTwoTheme.divider, lineWidth: 1)
                        )

                        // Underlined caption input
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField("Viết lời nhắn hiển thị trên ảnh…", text: $caption)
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

                        Text(replyContext != nil
                             ? "Ảnh đáp lại sẽ gửi riêng vào Chat cho \(partnerName)."
                             : "Khoảnh khắc sẽ hiện trên Trang chủ, Album và Widget của \(partnerName).")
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

            if camera.isAuthorized && camera.isCameraHardwareAvailable,
               let data = await camera.capturePhoto(), !Task.isCancelled {
                capturedData = data
                pendingClientId = nil
                sendError = nil
                isQueuedOfflineNotice = false
                camera.stop()
            } else {
                #if USTWO_PREVIEW
                capturedData = PreviewAssetFactory.cameraViewfinderCatData()
                    ?? PreviewAssetFactory.makeSamplePhoto(index: 3, title: "Khoảnh khắc mới", isLandscape: false)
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
        allowWidget = true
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

        // If replying to a moment, ensure source moment wasn't recalled mid-compose (V6-08)
        var resolvedReplyMsgId: UUID?
        if let replyCtx = env.cameraReplyContext {
            guard env.partnerMoments.contains(where: { $0.id == replyCtx.id && $0.recalledAt == nil }) else {
                deliveryStatusText = nil
                sendError = "Ảnh gốc đã bị thu hồi — bạn có thể chụp lại hoặc đổi chế độ gửi mới."
                return
            }
            resolvedReplyMsgId = await env.resolveLinkedMessageId(for: replyCtx)
        }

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
                    replyTo: resolvedReplyMsgId,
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
        allowWidget = true
        isOneTime = false
        pendingClientId = nil
        sendError = nil
        deliveryStatusText = nil
        isQueuedOfflineNotice = false
        env.cameraReplyContext = nil
        sendDestination = .moment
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
            .stroke(Color.white.opacity(0.32), lineWidth: 0.7)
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
