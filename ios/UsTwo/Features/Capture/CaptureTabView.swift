import AVFoundation
import PhotosUI
import SwiftUI

/// Tab 3: Chụp — Editorial Camera Studio (T02 / T05 / AC05 / AC06)
/// - 4:5 framed viewfinder with frosted glass Flash/Timer controls & sculpted concentric shutter button.
/// - Clean two-card Send Destination selector (Gửi khoảnh khắc vs Chỉ gửi trong chat) preserving AC05/AC06.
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
            ZStack {
                UsTwoAmbientBackground()
                Group {
                    if let rawData = capturedData, let uiImage = UIImage(data: rawData) {
                        previewAndSendView(image: uiImage, rawData: rawData)
                    } else {
                        cameraCaptureView
                    }
                }
            }
            .navigationTitle("Chụp khoảnh khắc")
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
        VStack(spacing: 20) {
            ZStack {
                if camera.isAuthorized {
                    CameraPreviewRepresentable(session: camera.session)
                        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                } else {
                    studioFallbackView
                }

                // Floating top frosted controls (Flash + Timer)
                VStack {
                    HStack {
                        Button {
                            UsTwoHaptics.light()
                            camera.flashMode = (camera.flashMode == .off) ? .on : .off
                        } label: {
                            Label(
                                camera.flashMode == .on ? "Flash bật" : "Flash tắt",
                                systemImage: camera.flashMode == .on ? "bolt.fill" : "bolt.slash"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.45))
                            .clipShape(Capsule())
                        }
                        .frame(minHeight: UsTwoTheme.minTouchSize)

                        Spacer()

                        Button {
                            UsTwoHaptics.light()
                            timerSeconds = (timerSeconds == 0) ? 3 : 0
                        } label: {
                            Label(timerSeconds == 0 ? "Tắt hẹn giờ" : "3 giây", systemImage: "timer")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(timerSeconds > 0 ? UsTwoTheme.accent : .black.opacity(0.45))
                                .clipShape(Capsule())
                        }
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .padding(14)
                    Spacer()
                }

                if countdownRemaining > 0 {
                    Text("\(countdownRemaining)")
                        .font(.system(size: 82, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.45), radius: 12)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 440)
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .stroke(UsTwoTheme.divider, lineWidth: 1)
            )
            .shadow(color: UsTwoTheme.cardShadow, radius: 18, y: 8)
            .padding(.horizontal, 16)

            // Sculpted Pro Shutter Dock
            HStack(spacing: 32) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    VStack(spacing: 5) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title3)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 52, height: 52)
                            .background(UsTwoTheme.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                            .shadow(color: UsTwoTheme.cardShadow, radius: 8, y: 3)
                        Text("Thư viện")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .accessibilityLabel("Chọn ảnh từ thư viện")

                Button {
                    UsTwoHaptics.medium()
                    triggerCaptureWithTimer()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(UsTwoTheme.accent.opacity(0.35), lineWidth: 5)
                            .frame(width: 82, height: 82)
                        Circle()
                            .fill(UsTwoTheme.accentGradient)
                            .frame(width: 66, height: 66)
                            .shadow(color: UsTwoTheme.accent.opacity(0.40), radius: 12, y: 5)
                        Image(systemName: "camera.aperture")
                            .font(.title2.weight(.medium))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .disabled(!camera.isAuthorized || countdownRemaining > 0)
                .opacity(camera.isAuthorized ? 1.0 : 0.45)
                .accessibilityLabel("Chụp ảnh")

                Button {
                    UsTwoHaptics.light()
                    camera.flipCamera()
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.title3)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 52, height: 52)
                            .background(UsTwoTheme.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                            .shadow(color: UsTwoTheme.cardShadow, radius: 8, y: 3)
                        Text("Đổi cam")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .disabled(!camera.isAuthorized)
                .opacity(camera.isAuthorized ? 1.0 : 0.45)
                .accessibilityLabel("Đổi camera trước sau")
            }

            #if USTWO_PREVIEW
            Button {
                UsTwoHaptics.light()
                capturedData = PreviewAssetFactory.makeSamplePhoto(
                    index: Int.random(in: 0..<10),
                    title: "Khoảnh khắc mới",
                    isLandscape: false
                )
            } label: {
                Label("Chụp ảnh mẫu (Mô phỏng Preview)", systemImage: "wand.and.stars")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(UsTwoTheme.accentSoft)
                    .clipShape(Capsule())
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            #endif

            Spacer()
        }
        .padding(.top, 8)
    }

    private var studioFallbackView: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.13, blue: 0.15), Color(red: 0.24, green: 0.17, blue: 0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(.white.opacity(0.10))
                        .frame(width: 78, height: 78)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.9))
                }
                Text("Chưa bật máy ảnh trực tiếp")
                    .font(UsTwoTheme.editorialTitle(20))
                    .foregroundStyle(.white)
                Text("Chọn ảnh từ Thư viện bên dưới hoặc mở Cài đặt iPhone để cấp quyền máy ảnh.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Mở Cài đặt")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.white.opacity(0.18))
                        .clipShape(Capsule())
                }
                .frame(minHeight: UsTwoTheme.minTouchSize)
            }
        }
    }

    private func previewAndSendView(image: UIImage, rawData: Data) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                // Polaroid preview frame
                VStack(spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        if !selectedSticker.isEmpty {
                            Text(selectedSticker)
                                .font(.system(size: 46))
                                .padding(14)
                        }
                    }

                    TextField("Viết một dòng kỷ niệm nhỏ...", text: $caption)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .usTwoCard(cornerRadius: 26, padding: 14)

                // Sticker strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(stickers, id: \.self) { st in
                            Button {
                                UsTwoHaptics.light()
                                selectedSticker = st
                            } label: {
                                Text(st.isEmpty ? "Không nhãn" : st)
                                    .font(st.isEmpty ? .caption.weight(.semibold) : .title2)
                                    .foregroundStyle(selectedSticker == st ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(selectedSticker == st ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().stroke(selectedSticker == st ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(UsTwoTactileButtonStyle())
                        }
                    }
                }

                // Clear two-card Destination Selector (AC05 / AC06)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        destinationChoiceCard(
                            title: "Gửi khoảnh khắc",
                            subtitle: "Album & Trang chủ",
                            icon: "sparkles",
                            selected: sendDestination == .moment
                        ) {
                            UsTwoHaptics.light()
                            sendDestination = .moment
                        }
                        destinationChoiceCard(
                            title: "Chỉ trong chat",
                            subtitle: "Riêng tư, không widget",
                            icon: "bubble.left.fill",
                            selected: sendDestination == .chatOnly
                        ) {
                            UsTwoHaptics.light()
                            sendDestination = .chatOnly
                        }
                    }

                    if sendDestination == .moment {
                        Toggle("Cho phép hiện trên widget của người ấy", isOn: $allowWidget)
                            .font(.subheadline)
                        Text("Metadata GPS/EXIF luôn được xóa tự động trước khi tải lên.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        Toggle("Chỉ xem 1 lần (không lưu vào album/widget)", isOn: $isOneTime)
                            .font(.subheadline)
                        Text("Ảnh chỉ gửi trong Trò chuyện không bao giờ đưa vào Album chung hoặc Widget.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .usTwoCard(cornerRadius: 22)

                if let sendError {
                    Text(sendError)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }

                HStack(spacing: 12) {
                    Button {
                        UsTwoHaptics.light()
                        capturedData = nil
                        sendError = nil
                        Task { await camera.checkAndStart() }
                    } label: {
                        Text("Chụp lại")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(minWidth: 96, minHeight: 50)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())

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

    private func destinationChoiceCard(
        title: String,
        subtitle: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? UsTwoTheme.accent : UsTwoTheme.textSecondary.opacity(0.4))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? UsTwoTheme.accentSoft : UsTwoTheme.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? UsTwoTheme.accent : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(UsTwoTactileButtonStyle())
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
            UsTwoHaptics.success()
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
