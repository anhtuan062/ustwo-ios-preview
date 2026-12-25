import AVFoundation
import PhotosUI
import SwiftUI

/// Tab 3: Chụp (T02 / T05 / AC05 / AC06)
/// - Direct camera preview when authorized (no recipient picker).
/// - Front/back switch, flash toggle, 3s timer, PhotosPicker fallback.
/// - Auto-stops AVCaptureSession when leaving tab or moving to background.
/// - Clear 3 send outcomes:
///   1) "Gửi khoảnh khắc" -> Album + Chat (with independent "Cho phép hiện trên widget" switch)
///   2) "Chỉ gửi trong chat" -> NEVER enters Album or Widget (AC06)
///   3) Optional "Chỉ xem 1 lần" for chat-only photo
public struct CaptureTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = LiveCameraController()

    @State private var capturedData: Data?
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var caption = ""
    @State private var selectedSticker = ""
    @State private var sendDestination: SendDestination = .moment
    @State private var allowWidget = true
    @State private var isOneTime = false
    @State private var timerSeconds = 0
    @State private var countdownRemaining = 0
    @State private var isSending = false
    @State private var sendError: String?

    enum SendDestination: String, CaseIterable, Identifiable {
        case moment
        case chatOnly
        var id: String { rawValue }
    }

    private let stickers = ["", "☀️", "🌷", "☕️", "✨", "🫶", "🍜"]

    public var body: some View {
        NavigationStack {
            Group {
                if let rawData = capturedData, let uiImage = UIImage(data: rawData) {
                    previewAndSendView(image: uiImage, rawData: rawData)
                } else {
                    cameraCaptureView
                }
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle("Chụp")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                Task { await camera.checkAndStart() }
            }
            .onDisappear {
                camera.stop()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    camera.stop()
                } else if env.selectedTab == .capture && capturedData == nil {
                    Task { await camera.checkAndStart() }
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        capturedData = data
                        camera.stop()
                    }
                }
            }
        }
    }

    private var cameraCaptureView: some View {
        VStack(spacing: 16) {
            ZStack {
                if camera.isAuthorized {
                    CameraPreviewRepresentable(session: camera.session)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
                } else {
                    UsTwoEmptyStateView(
                        icon: "camera.fill",
                        title: "Chưa cấp quyền Máy ảnh",
                        subtitle: "Bạn vẫn có thể chọn ảnh từ thư viện hoặc mở Cài đặt để bật máy ảnh bất kỳ lúc nào.",
                        actionTitle: "Mở Cài đặt"
                    ) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .usTwoCard()
                }

                if countdownRemaining > 0 {
                    Text("\(countdownRemaining)")
                        .font(.system(size: 72, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(radius: 8)
                }
            }
            .frame(maxHeight: 480)
            .padding(.horizontal, 16)

            // Controls bar
            HStack(spacing: 24) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    VStack(spacing: 4) {
                        Image(systemName: "photo.on.rectangle.angled").font(.title3)
                        Text("Thư viện").font(.caption2)
                    }
                    .frame(minWidth: 56, minHeight: UsTwoTheme.minTouchSize)
                }

                Button {
                    triggerCaptureWithTimer()
                } label: {
                    ZStack {
                        Circle().stroke(UsTwoTheme.accent, lineWidth: 4).frame(width: 72, height: 72)
                        Circle().fill(UsTwoTheme.accent).frame(width: 60, height: 60)
                    }
                }
                .disabled(!camera.isAuthorized || countdownRemaining > 0)
                .accessibilityLabel("Chụp ảnh")

                Button {
                    camera.flipCamera()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera").font(.title3)
                        Text("Đổi cam").font(.caption2)
                    }
                    .frame(minWidth: 56, minHeight: UsTwoTheme.minTouchSize)
                }
                .disabled(!camera.isAuthorized)
            }

            HStack(spacing: 16) {
                Button {
                    camera.flashMode = (camera.flashMode == .off) ? .on : .off
                } label: {
                    Label(camera.flashMode == .on ? "Flash bật" : "Flash tắt", systemImage: camera.flashMode == .on ? "bolt.fill" : "bolt.slash")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .frame(minHeight: UsTwoTheme.minTouchSize)

                Button {
                    timerSeconds = (timerSeconds == 0) ? 3 : 0
                } label: {
                    Label(timerSeconds == 0 ? "Hẹn giờ: Tắt" : "Hẹn giờ: 3 giây", systemImage: "timer")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .frame(minHeight: UsTwoTheme.minTouchSize)
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    private func previewAndSendView(image: UIImage, rawData: Data) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
                    if !selectedSticker.isEmpty {
                        Text(selectedSticker)
                            .font(.system(size: 44))
                            .padding(14)
                    }
                }

                // Sticker selector
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(stickers, id: \.self) { st in
                            Button {
                                selectedSticker = st
                            } label: {
                                Text(st.isEmpty ? "Không" : st)
                                    .font(st.isEmpty ? .caption : .title2)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(selectedSticker == st ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                TextField("Thêm chú thích ngắn...", text: $caption)
                    .padding(12)
                    .background(UsTwoTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))

                // Clear 3 send outcomes (AC05 / AC06)
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Nơi gửi", selection: $sendDestination) {
                        Text("Gửi khoảnh khắc").tag(SendDestination.moment)
                        Text("Chỉ gửi trong chat").tag(SendDestination.chatOnly)
                    }
                    .pickerStyle(.segmented)

                    if sendDestination == .moment {
                        Toggle("Cho phép hiện trên widget của người ấy", isOn: $allowWidget)
                        Text("Ảnh sẽ vào Album chung và hiện trong Trò chuyện. Metadata GPS/EXIF luôn được xóa tự động trước khi tải lên.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        Toggle("Chỉ xem 1 lần (không lưu vào album/widget)", isOn: $isOneTime)
                        Text("Ảnh chỉ gửi trong Trò chuyện không bao giờ đưa vào Album chung hoặc Widget ngoài màn hình chính.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .usTwoCard()

                if let sendError {
                    Text(sendError).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                }

                HStack(spacing: 12) {
                    Button("Chụp lại") {
                        capturedData = nil
                        sendError = nil
                        Task { await camera.checkAndStart() }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: UsTwoTheme.minTouchSize)

                    UsTwoPrimaryButton(
                        sendDestination == .moment ? "Gửi khoảnh khắc" : "Gửi trong chat",
                        systemImage: "paperplane.fill",
                        isLoading: isSending
                    ) {
                        Task { await sendProcessedPhoto(rawData: rawData) }
                    }
                }
            }
            .padding(16)
        }
    }

    private func triggerCaptureWithTimer() {
        Task {
            if timerSeconds > 0 {
                for sec in stride(from: timerSeconds, through: 1, by: -1) {
                    countdownRemaining = sec
                    try? await Task.sleep(for: .seconds(1))
                }
                countdownRemaining = 0
            }
            if let data = await camera.capturePhoto() {
                capturedData = data
                camera.stop()
            }
        }
    }

    private func sendProcessedPhoto(rawData: Data) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSending = true
        sendError = nil
        defer { isSending = false }

        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: rawData) else {
            sendError = "Không thể xử lý ảnh. Vui lòng thử chọn ảnh khác."
            return
        }

        let finalCaption = [caption.trimmingCharacters(in: .whitespaces), selectedSticker]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let filename = "upload_\(UUID().uuidString.lowercased()).jpg"
        do {
            _ = try env.mediaStore.writeProtectedData(processed.fullJpegData, filename: filename)
            if sendDestination == .moment {
                _ = env.syncEngine.enqueueMoment(
                    coupleId: couple.id,
                    senderId: uid,
                    localMediaFilename: filename,
                    caption: finalCaption.isEmpty ? nil : finalCaption,
                    allowWidget: allowWidget
                )
            } else {
                // Chat-only photo: NEVER sets allowWidget or enters moments/album (AC06)
                _ = env.syncEngine.enqueueMessage(
                    coupleId: couple.id,
                    senderId: uid,
                    kind: "photo",
                    body: finalCaption.isEmpty ? nil : finalCaption,
                    localMediaFilename: filename,
                    isOneTime: isOneTime
                )
            }
            await env.syncEngine.flushAllPending()
            await env.refreshDelta()
            capturedData = nil
            caption = ""
            selectedSticker = ""
            env.selectedTab = (sendDestination == .moment) ? .home : .chat
        } catch {
            sendError = error.localizedDescription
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
