import Photos
import PhotosUI
import SwiftUI
import UIKit

/// F06–F08 — Ảnh đôi mỗi ngày (Real 2-role Duo Session)
/// - Loads active session with loading state (no create-form flicker); displays two distinct slots.
/// - NEVER duplicates one person's photo into both halves; clears stale slot buffers when nil.
/// - Composes side-by-side ONLY when session.isReadyToCompose; supports explicit "Lưu về máy" + ShareLink.
/// - Confirms before cancelling active session and guards double-tap with `isWorking`.
public struct DuoPhotoView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var activeSession: DuoSessionItem?
    @State private var isLoadingInitial = true
    @State private var promptText = "Hôm nay đang làm gì?"
    @State private var selfPhotoItem: PhotosPickerItem?
    @State private var seat1ImageData: Data?
    @State private var seat2ImageData: Data?
    @State private var composedPreview: UIImage?
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var showCancelConfirm = false
    @State private var isSavingToLibrary = false
    @State private var isSavingToAlbum = false
    @State private var savedToAlbum = false
    @State private var showCameraSheet = false
    @State private var showStartNewDraft = false

    private var hasSelfSubmitted: Bool {
        guard let session = activeSession, let uid = env.activeUserId else { return false }
        return session.seat1AuthorId == uid || session.seat2AuthorId == uid
    }

    private var hasPartnerSubmitted: Bool {
        guard let session = activeSession, let uid = env.activeUserId else { return false }
        let s1Partner = session.seat1AuthorId != nil && session.seat1AuthorId != uid
        let s2Partner = session.seat2AuthorId != nil && session.seat2AuthorId != uid
        return s1Partner || s2Partner
    }

    private var isSessionExpired: Bool {
        guard let session = activeSession else { return false }
        return env.clock.now > session.expiresAt && !session.isReadyToCompose
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ảnh đôi mỗi ngày")
                            .font(.system(size: 30, weight: .bold, design: .serif))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        Text("Mỗi người chụp một nửa trong cùng phiên 30 phút. Chỉ khi cả hai đã gửi, ứng dụng mới ghép khung đôi trên máy.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .lineSpacing(3)
                    }

                    if isLoadingInitial {
                        ProgressView("Đang kiểm tra phiên Ảnh đôi…")
                            .tint(UsTwoPaperPalette.wine)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else if !showStartNewDraft, let session = activeSession, session.status != "cancelled" {
                        activeSessionSection(session)
                    } else {
                        createSessionSection
                    }

                    if !showStartNewDraft, let composedPreview {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Khung ảnh đôi hoàn chỉnh")
                                .font(UsTwoTheme.editorialTitle(20))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)

                            Image(uiImage: composedPreview)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
                                )

                            Button {
                                Task { await saveComposedToAlbum(composedPreview) }
                            } label: {
                                HStack(spacing: 6) {
                                    if isSavingToAlbum {
                                        ProgressView().controlSize(.small).tint(.white)
                                    } else {
                                        Image(systemName: savedToAlbum ? "checkmark.circle.fill" : "photo.on.rectangle.angled")
                                    }
                                    Text(isSavingToAlbum ? "Đang lưu vào Album…" : (savedToAlbum ? "Đã lưu vào Album chung" : "Lưu vào Album chung"))
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(savedToAlbum ? UsTwoTheme.sage : UsTwoPaperPalette.wine)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .disabled(isSavingToAlbum || savedToAlbum)

                            HStack(spacing: 10) {
                                Button {
                                    Task { await saveComposedToPhotos(composedPreview) }
                                } label: {
                                    HStack(spacing: 6) {
                                        if isSavingToLibrary {
                                            ProgressView().controlSize(.small).tint(UsTwoPaperPalette.wine)
                                        } else {
                                            Image(systemName: "arrow.down.to.line")
                                        }
                                        Text("Lưu về máy")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoPaperPalette.wineSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .disabled(isSavingToLibrary)

                                ShareLink(
                                    item: Image(uiImage: composedPreview),
                                    preview: SharePreview("Ảnh đôi UsTwo", image: Image(uiImage: composedPreview))
                                ) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "square.and.arrow.up")
                                        Text("Chia sẻ")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoPaperPalette.controlFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }

                            Button {
                                showStartNewDraft = true
                                savedToAlbum = false
                                statusMessage = nil
                                errorMessage = nil
                            } label: {
                                Label("Tạo phiên Ảnh đôi mới", systemImage: "plus.circle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(.plain)
                        }
                        .usTwoCard(cornerRadius: 16)
                    }

                    if let statusMessage {
                        HStack(spacing: 10) {
                            Text(statusMessage)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.sage)
                            if savedToAlbum {
                                Button("Mở Album") {
                                    env.navigateToUs(.albumAndMemoryMap)
                                }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                            }
                        }
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
                .padding(20)
            }
            .refreshable {
                await loadActiveSession()
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .confirmationDialog(
            "Hủy phiên Ảnh đôi này?",
            isPresented: $showCancelConfirm,
            titleVisibility: .visible
        ) {
            Button("Hủy phiên", role: .destructive) {
                if let session = activeSession {
                    Task { await cancelSession(session.id) }
                }
            }
            Button("Giữ lại", role: .cancel) {}
        } message: {
            Text("Phiên chụp hiện tại sẽ kết thúc cho cả hai người.")
        }
        .onChange(of: selfPhotoItem) { _, item in
            guard let item else { return }
            Task { await handlePickedPhoto(item) }
        }
        .fullScreenCover(isPresented: $showCameraSheet) {
            DuoCameraCaptureSheet { image in
                showCameraSheet = false
                if let jpeg = image.jpegData(compressionQuality: 0.92) {
                    Task { await submitPhotoData(jpeg) }
                }
            } onCancel: {
                showCameraSheet = false
            }
            .ignoresSafeArea()
        }
        .task {
            await loadActiveSession()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { break }
                if !isWorking && !showStartNewDraft,
                   let s = activeSession,
                   s.status != "cancelled",
                   !s.isReadyToCompose,
                   env.clock.now <= s.expiresAt {
                    await loadActiveSession(silent: true)
                }
            }
        }
    }

    // MARK: - Create Session (F06)

    private var createSessionSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gợi ý chủ đề (tùy chọn)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.textSecondary)

            TextField("VD: Góc bàn làm việc lúc này", text: $promptText)
                .font(.body)
                .padding(.vertical, 8)
            Divider().overlay(UsTwoPaperPalette.divider)

            UsTwoPrimaryButton("Mời \(env.partnerDisplayLabel) chụp Ảnh đôi", isLoading: isWorking) {
                Task { await createSession() }
            }
            .disabled(isWorking)

            if showStartNewDraft && activeSession != nil {
                Button("Quay lại ảnh đôi vừa ghép") {
                    showStartNewDraft = false
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                .frame(maxWidth: .infinity)
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    // MARK: - Active Session (F07–F08)

    private func activeSessionSection(_ session: DuoSessionItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    if let prompt = session.promptText, !prompt.isEmpty {
                        Text(prompt)
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    } else {
                        Text("Phiên Ảnh đôi đang mở")
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                    }
                    Text(session.isReadyToCompose
                         ? "Cả hai đã hoàn thành"
                         : "Hết hạn lúc \(session.expiresAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                }
                Spacer()
                Button {
                    Task { await loadActiveSession() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                        .contentShape(Rectangle())
                }
                .disabled(isWorking)
                .accessibilityLabel("Làm mới phiên Ảnh đôi")
            }

            HStack(spacing: 10) {
                slotCard(
                    title: env.selfDisplayLabel,
                    submitted: hasSelfSubmitted,
                    imageData: imageDataForAuthor(env.activeUserId, in: session)
                )
                slotCard(
                    title: env.partnerDisplayLabel,
                    submitted: hasPartnerSubmitted,
                    imageData: imageDataForPartner(in: session)
                )
            }

            if isSessionExpired {
                Text("Phiên này đã hết hạn trước khi cả hai gửi ảnh. Hãy tạo phiên mới.")
                    .font(.footnote)
                    .foregroundStyle(UsTwoTheme.statusDanger)
                UsTwoPrimaryButton("Tạo phiên Ảnh đôi mới") {
                    activeSession = nil
                    seat1ImageData = nil
                    seat2ImageData = nil
                    composedPreview = nil
                }
            } else if session.isReadyToCompose {
                Text("Đã đủ ảnh từ cả hai máy và ghép khung đôi trên thiết bị.")
                    .font(.footnote)
                    .foregroundStyle(UsTwoTheme.sage)
            } else if hasSelfSubmitted {
                Text("Bạn đã gửi phần của mình. Đang tự cập nhật khi \(env.partnerDisplayLabel) gửi nửa còn lại…")
                    .font(.footnote)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
            } else {
                HStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            showCameraSheet = true
                        } label: {
                            Label(isWorking ? "Đang gửi…" : "Chụp ảnh ngay", systemImage: "camera.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(UsTwoPaperPalette.wine)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .disabled(isWorking)
                    }

                    PhotosPicker(selection: $selfPhotoItem, matching: .images) {
                        Label(
                            UIImagePickerController.isSourceTypeAvailable(.camera) ? "Thư viện" : (isWorking ? "Đang gửi ảnh…" : "Chọn ảnh phần của bạn"),
                            systemImage: "photo.on.rectangle"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UIImagePickerController.isSourceTypeAvailable(.camera) ? UsTwoPaperPalette.wine : .white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(UIImagePickerController.isSourceTypeAvailable(.camera) ? UsTwoPaperPalette.wineSoft : UsTwoPaperPalette.wine)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isWorking)
                }

                #if USTWO_PREVIEW
                Button("Dùng ảnh mẫu phần của \(env.selfDisplayLabel) (Preview)") {
                    let sample = PreviewAssetFactory.makeSamplePhoto(
                        index: env.activeUserId == PreviewRole.an.userId ? 2 : 5,
                        title: "Ảnh đôi của \(env.selfDisplayLabel)",
                        isLandscape: false
                    )
                    Task { await submitPhotoData(sample) }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .disabled(isWorking)
                #endif
            }

            if !session.isReadyToCompose {
                Button("Hủy phiên này", role: .destructive) {
                    showCancelConfirm = true
                }
                .font(.footnote)
                .disabled(isWorking)
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    private func slotCard(title: String, submitted: Bool, imageData: Data?) -> some View {
        VStack(spacing: 8) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .background(UsTwoPaperPalette.controlFill)
                .overlay {
                    if let imageData, let img = UIImage(data: imageData) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: submitted ? "checkmark.circle" : "clock")
                                .font(.title3)
                                .foregroundStyle(submitted ? UsTwoTheme.sage : UsTwoPaperPalette.textSecondary)
                            Text(submitted ? "Đã gửi" : "Đang chờ")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(UsTwoPaperPalette.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    private func imageDataForAuthor(_ userId: UUID?, in session: DuoSessionItem) -> Data? {
        guard let uid = userId else { return nil }
        if session.seat1AuthorId == uid { return seat1ImageData }
        if session.seat2AuthorId == uid { return seat2ImageData }
        return nil
    }

    private func imageDataForPartner(in session: DuoSessionItem) -> Data? {
        guard let uid = env.activeUserId else { return nil }
        if session.seat1AuthorId != nil && session.seat1AuthorId != uid { return seat1ImageData }
        if session.seat2AuthorId != nil && session.seat2AuthorId != uid { return seat2ImageData }
        return nil
    }

    // MARK: - Actions

    private func loadActiveSession(silent: Bool = false) async {
        guard let cid = env.couple?.id else {
            isLoadingInitial = false
            return
        }
        if !silent { errorMessage = nil }
        defer { isLoadingInitial = false }
        do {
            let wasReady = activeSession?.isReadyToCompose == true
            let session = try await env.gateway.fetchActiveDuoSession(coupleId: cid)
            activeSession = session
            await loadSlotImagesAndComposeIfReady(session)
            if silent && !wasReady && session?.isReadyToCompose == true {
                UsTwoHaptics.success()
                statusMessage = "\(env.partnerDisplayLabel) vừa gửi nửa còn lại — đã ghép khung đôi!"
            }
        } catch {
            if !silent { errorMessage = error.localizedDescription }
        }
    }

    private func createSession() async {
        guard let cid = env.couple?.id, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        let trimmedPrompt = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalPrompt = trimmedPrompt.isEmpty ? "Hôm nay đang làm gì?" : String(trimmedPrompt.prefix(120))
        do {
            activeSession = try await env.gateway.createDuoSession(coupleId: cid, prompt: finalPrompt)
            seat1ImageData = nil
            seat2ImageData = nil
            composedPreview = nil
            savedToAlbum = false
            showStartNewDraft = false
            statusMessage = "Đã mời \(env.partnerDisplayLabel) chụp Ảnh đôi (hạn 30 phút)."
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelSession(_ id: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await env.gateway.cancelDuoSession(sessionId: id)
            activeSession = nil
            seat1ImageData = nil
            seat2ImageData = nil
            composedPreview = nil
            statusMessage = "Đã hủy phiên Ảnh đôi."
            UsTwoHaptics.light()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        defer { selfPhotoItem = nil }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "Không đọc được ảnh đã chọn."
                return
            }
            await submitPhotoData(raw)
        } catch {
            errorMessage = "Chưa tải được ảnh từ thư viện: \(error.localizedDescription)"
        }
    }

    private func submitPhotoData(_ raw: Data) async {
        guard let couple = env.couple, let session = activeSession, !isWorking else { return }
        guard env.clock.now <= session.expiresAt else {
            errorMessage = "Phiên Ảnh đôi đã hết hạn."
            return
        }
        guard !hasSelfSubmitted else {
            errorMessage = "Bạn đã gửi phần ảnh của mình trong phiên này rồi."
            return
        }
        guard let clean = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
            errorMessage = "Không thể xử lý ảnh."
            return
        }

        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        do {
            let mediaId = try await env.gateway.reserveAndUploadMedia(
                coupleId: couple.id,
                kind: "duo",
                mimeType: "image/jpeg",
                data: clean.fullJpegData,
                thumbnailData: clean.thumbnailJpegData,
                durationSeconds: nil,
                isOneTime: false,
                unlockAt: nil
            )
            env.mediaCache[mediaId] = clean.fullJpegData
            let updated = try await env.gateway.submitDuoPhoto(sessionId: session.id, mediaId: mediaId)
            activeSession = updated
            await loadSlotImagesAndComposeIfReady(updated)
            statusMessage = updated.isReadyToCompose
                ? "Cả hai đã gửi xong và ghép ảnh đôi!"
                : "Đã gửi phần của bạn. Chờ \(env.partnerDisplayLabel) chụp nửa còn lại."
            UsTwoHaptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveComposedToAlbum(_ image: UIImage) async {
        guard !isSavingToAlbum, !savedToAlbum, let couple = env.couple, let uid = env.activeUserId else { return }
        isSavingToAlbum = true
        errorMessage = nil
        defer { isSavingToAlbum = false }
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else {
            errorMessage = "Chưa xuất được ảnh đôi."
            return
        }
        let name = "duo_composed_\(UUID().uuidString.lowercased()).jpg"
        do {
            _ = try env.mediaStore.writeProtectedData(jpeg, filename: name)
        } catch {
            errorMessage = "Chưa lưu tạm được ảnh trên máy: \(error.localizedDescription)"
            return
        }
        let captionText: String = {
            if let p = activeSession?.promptText, !p.isEmpty {
                return "Ảnh đôi: \(p)"
            }
            return "Ảnh đôi của hai đứa"
        }()
        let outbox = env.syncEngine.enqueueMoment(
            coupleId: couple.id,
            senderId: uid,
            localMediaFilename: name,
            caption: captionText,
            allowWidget: false
        )
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .confirmed = outcome {
            await env.refreshDelta()
            savedToAlbum = true
            statusMessage = "Đã lưu khung ảnh đôi vào Album chung."
            UsTwoHaptics.success()
        } else {
            statusMessage = "Đã lưu trên máy — sẽ đồng bộ vào Album khi có mạng."
        }
    }

    private func saveComposedToPhotos(_ image: UIImage) async {
        guard !isSavingToLibrary else { return }
        isSavingToLibrary = true
        errorMessage = nil
        defer { isSavingToLibrary = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = "Chưa có quyền lưu vào Thư viện ảnh. Hãy bật trong Cài đặt iPhone."
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            statusMessage = "Đã lưu khung ảnh đôi vào Thư viện ảnh."
            UsTwoHaptics.success()
        } catch {
            errorMessage = "Chưa lưu được ảnh vào máy: \(error.localizedDescription)"
        }
    }

    private func loadSlotImagesAndComposeIfReady(_ session: DuoSessionItem?) async {
        guard let session else {
            seat1ImageData = nil
            seat2ImageData = nil
            composedPreview = nil
            return
        }
        if let m1 = session.seat1MediaId {
            seat1ImageData = await env.loadMediaData(mediaId: m1)
        } else {
            seat1ImageData = nil
        }
        if let m2 = session.seat2MediaId {
            seat2ImageData = await env.loadMediaData(mediaId: m2)
        } else {
            seat2ImageData = nil
        }
        guard session.isReadyToCompose, let d1 = seat1ImageData, let d2 = seat2ImageData else {
            composedPreview = nil
            return
        }
        if let composed = CameraMediaProcessor.composeDuoPhoto(
            leftData: d1,
            rightData: d2,
            dateCaption: env.clock.now.formatted(date: .abbreviated, time: .omitted)
        ) {
            composedPreview = UIImage(data: composed)
        }
    }
}

private struct DuoCameraCaptureSheet: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: DuoCameraCaptureSheet
        init(parent: DuoCameraCaptureSheet) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            } else {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}
