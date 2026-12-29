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
                    } else if let session = activeSession, session.status != "cancelled" {
                        activeSessionSection(session)
                    } else {
                        createSessionSection
                    }

                    if let composedPreview {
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
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoPaperPalette.wine)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                        .usTwoCard(cornerRadius: 16)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.sage)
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
        .task {
            await loadActiveSession()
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
                Text("Bạn đã gửi phần của mình. Đang chờ \(env.partnerDisplayLabel) gửi nửa còn lại.")
                    .font(.footnote)
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
            } else {
                PhotosPicker(selection: $selfPhotoItem, matching: .images) {
                    Text(isWorking ? "Đang gửi ảnh…" : "Chọn ảnh phần của bạn")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(UsTwoPaperPalette.wine)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(isWorking)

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

    private func loadActiveSession() async {
        guard let cid = env.couple?.id else {
            isLoadingInitial = false
            return
        }
        errorMessage = nil
        defer { isLoadingInitial = false }
        do {
            let session = try await env.gateway.fetchActiveDuoSession(coupleId: cid)
            activeSession = session
            await loadSlotImagesAndComposeIfReady(session)
        } catch {
            errorMessage = error.localizedDescription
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
