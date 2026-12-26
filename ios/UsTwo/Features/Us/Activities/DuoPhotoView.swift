import PhotosUI
import SwiftUI
import UIKit

/// U35 / B02 — Ảnh đôi mỗi ngày (Real 2-role Duo Session)
/// - Loads active session on appear; displays two distinct slots (self & partner).
/// - NEVER duplicates one person's photo into both halves!
/// - Composes side-by-side ONLY when session.isReadyToCompose (two distinct authors & two distinct media blobs downloaded).
public struct DuoPhotoView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var activeSession: DuoSessionItem?
    @State private var promptText = "Hôm nay đang làm gì?"
    @State private var selfPhotoItem: PhotosPickerItem?
    @State private var seat1ImageData: Data?
    @State private var seat2ImageData: Data?
    @State private var composedPreview: UIImage?
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isWorking = false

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
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ảnh đôi mỗi ngày")
                            .font(UsTwoTheme.editorialDisplay(28))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Mỗi người chụp một nửa trong cùng phiên 30 phút. Chỉ khi cả hai đã gửi, ứng dụng mới ghép khung đôi trên máy.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineSpacing(3)
                    }

                    if let session = activeSession, session.status != "cancelled" {
                        activeSessionSection(session)
                    } else {
                        createSessionSection
                    }

                    if let composedPreview {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Khung ảnh đôi hoàn chỉnh")
                                .font(UsTwoTheme.editorialTitle(20))
                                .foregroundStyle(UsTwoTheme.textPrimary)

                            Image(uiImage: composedPreview)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(UsTwoTheme.divider, lineWidth: 1)
                                )

                            ShareLink(
                                item: Image(uiImage: composedPreview),
                                preview: SharePreview("Ảnh đôi UsTwo", image: Image(uiImage: composedPreview))
                            ) {
                                Text("Lưu hoặc chia sẻ khung ảnh đôi")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .onChange(of: selfPhotoItem) { _, item in
            guard let item else { return }
            Task { await handlePickedPhoto(item) }
        }
        .task {
            await loadActiveSession()
        }
    }

    // MARK: - Create Session

    private var createSessionSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gợi ý chủ đề (tùy chọn)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)

            TextField("VD: Góc bàn làm việc lúc này", text: $promptText)
                .font(.body)
                .padding(.vertical, 8)
            Divider().overlay(UsTwoTheme.divider)

            UsTwoPrimaryButton("Mời \(env.partnerDisplayLabel) chụp Ảnh đôi", isLoading: isWorking) {
                Task { await createSession() }
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    // MARK: - Active Session (Two Separate Slots)

    private func activeSessionSection(_ session: DuoSessionItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    if let prompt = session.promptText, !prompt.isEmpty {
                        Text(prompt)
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    } else {
                        Text("Phiên Ảnh đôi đang mở")
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                    Text(session.isReadyToCompose
                         ? "Cả hai đã hoàn thành"
                         : "Hết hạn lúc \(session.expiresAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer()
                Button {
                    Task { await loadActiveSession() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Làm mới phiên Ảnh đôi")
            }

            // Two distinct side-by-side slots: Self vs Partner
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
                    composedPreview = nil
                }
            } else if session.isReadyToCompose {
                Text("Đã đủ ảnh từ cả hai máy và ghép khung đôi trên thiết bị.")
                    .font(.footnote)
                    .foregroundStyle(UsTwoTheme.sage)
            } else if hasSelfSubmitted {
                Text("Bạn đã gửi phần của mình. Đang chờ \(env.partnerDisplayLabel) gửi nửa còn lại.")
                    .font(.footnote)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            } else {
                PhotosPicker(selection: $selfPhotoItem, matching: .images) {
                    Text("Chọn ảnh phần của bạn")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(UsTwoTheme.accent)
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
                .foregroundStyle(UsTwoTheme.accent)
                #endif
            }

            if !session.isReadyToCompose {
                Button("Hủy phiên này", role: .destructive) {
                    Task { await cancelSession(session.id) }
                }
                .font(.footnote)
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    private func slotCard(title: String, submitted: Bool, imageData: Data?) -> some View {
        VStack(spacing: 8) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .background(UsTwoTheme.surfaceElevated)
                .overlay {
                    if let imageData, let img = UIImage(data: imageData) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: submitted ? "checkmark.circle" : "clock")
                                .font(.title3)
                                .foregroundStyle(submitted ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                            Text(submitted ? "Đã gửi" : "Đang chờ")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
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
        guard let cid = env.couple?.id else { return }
        errorMessage = nil
        do {
            let session = try await env.gateway.fetchActiveDuoSession(coupleId: cid)
            activeSession = session
            await loadSlotImagesAndComposeIfReady(session)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createSession() async {
        guard let cid = env.couple?.id else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            activeSession = try await env.gateway.createDuoSession(coupleId: cid, prompt: promptText)
            seat1ImageData = nil
            seat2ImageData = nil
            composedPreview = nil
            statusMessage = "Đã mời \(env.partnerDisplayLabel) chụp Ảnh đôi (hạn 30 phút)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelSession(_ id: UUID) async {
        do {
            try await env.gateway.cancelDuoSession(sessionId: id)
            activeSession = nil
            seat1ImageData = nil
            seat2ImageData = nil
            composedPreview = nil
            statusMessage = "Đã hủy phiên Ảnh đôi."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            errorMessage = "Không đọc được ảnh đã chọn."
            return
        }
        selfPhotoItem = nil
        await submitPhotoData(raw)
    }

    private func submitPhotoData(_ raw: Data) async {
        guard let couple = env.couple, let session = activeSession else { return }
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// B02: Composes ONLY when session.isReadyToCompose AND both distinct media blobs are fetched.
    private func loadSlotImagesAndComposeIfReady(_ session: DuoSessionItem?) async {
        guard let session else {
            composedPreview = nil
            return
        }
        if let m1 = session.seat1MediaId {
            seat1ImageData = await env.loadMediaData(mediaId: m1)
        }
        if let m2 = session.seat2MediaId {
            seat2ImageData = await env.loadMediaData(mediaId: m2)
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
