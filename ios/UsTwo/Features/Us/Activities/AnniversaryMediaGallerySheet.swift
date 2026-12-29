import AVKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct AnniversaryPickedVideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { value in
            SentTransferredFile(value.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_anniversary_\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: url)
            return Self(url: url)
        }
    }
}

private struct PendingAnniversaryUpload {
    let mediaId: UUID
    let mediaKind: String
    let mimeType: String
    let mediaData: Data
    let thumbnailData: Data
}

struct AnniversaryMediaGallerySheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    let eventId: UUID?
    let counterDay: Int?
    let title: String

    @State private var attachments: [AnniversaryMediaAttachmentItem] = []
    @State private var pickerItem: PhotosPickerItem?
    @State private var selected: AnniversaryMediaAttachmentItem?
    @State private var removing: AnniversaryMediaAttachmentItem?
    @State private var isLoading = false
    @State private var needsReload = false
    @State private var isAdding = false
    @State private var pendingUpload: PendingAnniversaryUpload?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let errorMessage {
                    UsTwoNoticeBanner(kind: .error, message: errorMessage)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }

                if isLoading && attachments.isEmpty {
                    ProgressView("Đang tải ảnh và video…").tint(UsTwoTheme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if attachments.isEmpty && pendingUpload == nil {
                    UsTwoEmptyStateView(
                        icon: "photo.on.rectangle.angled",
                        title: "Chưa có ảnh hoặc video",
                        subtitle: "Thêm khoảnh khắc vào ngày kỷ niệm này để cùng xem lại trên cả hai iPhone."
                    )
                    .frame(maxHeight: .infinity)
                } else if !attachments.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(attachments) { attachment in
                                Button { selected = attachment } label: {
                                    AnniversaryMediaTile(attachment: attachment)
                                        .aspectRatio(1, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .overlay(alignment: .topTrailing) {
                                            Menu {
                                                Button("Gỡ khỏi ngày kỷ niệm", systemImage: "trash", role: .destructive) { removing = attachment }
                                            } label: {
                                                Image(systemName: "ellipsis").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                                                    .frame(width: 36, height: 36).background(.black.opacity(0.45), in: Circle())
                                                    .frame(width: 44, height: 44)
                                                    .contentShape(Rectangle())
                                            }
                                            .accessibilityLabel("Tùy chọn media kỷ niệm")
                                            .padding(4)
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(attachment.mediaKind == "video" ? "Mở video kỷ niệm" : "Mở ảnh kỷ niệm")
                            }
                        }
                        .padding(16)
                    }
                }

                VStack(spacing: 8) {
                    PhotosPicker(selection: $pickerItem, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                        HStack(spacing: 8) {
                            if isAdding { ProgressView().tint(UsTwoTheme.onAccent) }
                            else { Image(systemName: "plus").font(.body.weight(.semibold)) }
                            Text(isAdding ? "Đang tải lên…" : "Thêm ảnh hoặc video")
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(UsTwoTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .opacity((isAdding || attachments.count >= 20) ? 0.55 : 1.0)
                    }
                    .disabled(isAdding || attachments.count >= 20)

                    Text("Tối đa 20 mục · video dài hơn 15 giây được cắt còn 15 giây đầu")
                        .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    if let pendingUpload {
                        pendingUploadPreview(pendingUpload)
                    }
                    if let pendingUpload {
                        Button("Thử tải lên và gắn lại media") { Task { await uploadAndAttach(pendingUpload) } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoTheme.accent)
                            .frame(minHeight: 40)
                            .disabled(isAdding)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .background(UsTwoTheme.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoTheme.divider) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }
            .usTwoModalChrome()
            .task(id: env.realtime.refreshSequence) { await loadAttachments() }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await add(item) }
            }
            .onChange(of: env.couple?.id) { _, _ in
                attachments = []
                pendingUpload = nil
                dismiss()
            }
            .onChange(of: env.activeUserId) { _, _ in
                attachments = []
                pendingUpload = nil
                dismiss()
            }
            .confirmationDialog("Gỡ media khỏi ngày kỷ niệm?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible) {
                Button("Gỡ media", role: .destructive) {
                    guard let removing else { return }
                    Task { await remove(removing) }
                }
                Button("Hủy", role: .cancel) { removing = nil }
            } message: {
                Text("Media gốc trong Album vẫn được giữ lại.")
            }
            .sheet(item: $selected) { attachment in
                AnniversaryMediaViewer(attachment: attachment)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .preferredColorScheme(.light)
    }

    @MainActor
    private func loadAttachments() async {
        guard let coupleId = env.couple?.id, let userId = env.activeUserId else { return }
        if isLoading { needsReload = true; return }
        isLoading = true
        defer {
            isLoading = false
            if needsReload {
                needsReload = false
                Task { await loadAttachments() }
            }
        }
        do {
            attachments = try await env.gateway.fetchAnniversaryMediaAttachments(
                coupleId: coupleId, eventId: eventId, counterDay: counterDay
            )
            guard isCurrentContext(userId: userId, coupleId: coupleId) else { attachments = []; return }
            errorMessage = nil
        } catch {
            errorMessage = "Chưa tải được media kỷ niệm: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func add(_ item: PhotosPickerItem) async {
        guard !isAdding, let coupleId = env.couple?.id, let userId = env.activeUserId else { return }
        guard pendingUpload == nil else {
            errorMessage = "Hãy thử tải lên và gắn media đang chờ trước khi chọn mục khác."
            pickerItem = nil
            return
        }
        isAdding = true
        errorMessage = nil
        defer { isAdding = false; pickerItem = nil }
        do {
            let isVideo = item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) })
            let mediaId: UUID
            let mediaData: Data
            let thumbnailData: Data
            let mimeType: String
            let durationSeconds: Double?
            if isVideo {
                guard let picked = try await item.loadTransferable(type: AnniversaryPickedVideo.self) else {
                    throw BackendError.forbidden("Không đọc được video đã chọn.")
                }
                defer { try? FileManager.default.removeItem(at: picked.url) }
                guard let processed = await CameraMediaProcessor.processVideo(
                    inputURL: picked.url, maxDurationSeconds: 15, preserveAspectRatio: true
                ) else { throw BackendError.forbidden("Không xử lý được video đã chọn.") }
                mediaData = processed.mp4Data
                thumbnailData = processed.thumbnailJpegData
                mimeType = "video/mp4"
                durationSeconds = processed.durationSeconds
            } else {
                guard let raw = try await item.loadTransferable(type: Data.self) else {
                    throw BackendError.forbidden("Không đọc hoặc xử lý được ảnh đã chọn.")
                }
                let processed = await Task.detached(priority: .utility) {
                    CameraMediaProcessor.sanitizeAndCompress(imageData: raw)
                }.value
                guard let processed else { throw BackendError.forbidden("Không đọc hoặc xử lý được ảnh đã chọn.") }
                mediaData = processed.fullJpegData
                thumbnailData = processed.thumbnailJpegData
                mimeType = "image/jpeg"
                durationSeconds = nil
            }
            mediaId = try await env.gateway.reserveMemoryPinMedia(
                coupleId: coupleId, mediaKind: isVideo ? "video" : "photo", mimeType: mimeType,
                byteCount: Int64(mediaData.count), durationSeconds: durationSeconds
            )
            guard isCurrentContext(userId: userId, coupleId: coupleId) else { return }
            let pending = PendingAnniversaryUpload(
                mediaId: mediaId, mediaKind: isVideo ? "video" : "photo", mimeType: mimeType,
                mediaData: mediaData, thumbnailData: thumbnailData
            )
            pendingUpload = pending
            await uploadAndAttach(pending, expectedUserId: userId, expectedCoupleId: coupleId, alreadyWorking: true)
        } catch {
            errorMessage = "Chưa thêm được ảnh hoặc video: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func uploadAndAttach(
        _ pending: PendingAnniversaryUpload,
        expectedUserId: UUID? = nil,
        expectedCoupleId: UUID? = nil,
        alreadyWorking: Bool = false
    ) async {
        guard (alreadyWorking || !isAdding), let coupleId = env.couple?.id, let userId = env.activeUserId,
              expectedCoupleId == nil || (expectedCoupleId == coupleId && expectedUserId == userId) else { return }
        if !alreadyWorking { isAdding = true }
        defer { if !alreadyWorking { isAdding = false } }
        do {
            try await env.gateway.uploadMemoryPinMedia(
                coupleId: coupleId, mediaId: pending.mediaId, mediaKind: pending.mediaKind,
                mimeType: pending.mimeType, data: pending.mediaData, thumbnailData: pending.thumbnailData
            )
            guard isCurrentContext(userId: userId, coupleId: coupleId) else { return }
            try await env.gateway.addAnniversaryMediaAttachment(
                coupleId: coupleId, eventId: eventId, counterDay: counterDay, mediaId: pending.mediaId
            )
            guard isCurrentContext(userId: userId, coupleId: coupleId) else { return }
            if pending.mediaKind == "photo" {
                env.mediaCache[pending.mediaId] = pending.mediaData
            }
            env.mediaThumbnailCache[pending.mediaId] = pending.thumbnailData
            pendingUpload = nil
            await loadAttachments()
        } catch {
            errorMessage = "Chưa gắn được media. Bản tải lên được giữ để thử lại: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func remove(_ item: AnniversaryMediaAttachmentItem) async {
        guard let coupleId = env.couple?.id, let userId = env.activeUserId else { return }
        do {
            try await env.gateway.removeAnniversaryMediaAttachment(
                coupleId: coupleId, eventId: eventId, counterDay: counterDay, mediaId: item.mediaId
            )
            guard isCurrentContext(userId: userId, coupleId: coupleId) else { attachments = []; return }
            attachments.removeAll { $0.id == item.id }
            errorMessage = nil
        } catch {
            errorMessage = "Chưa gỡ được media: \(error.localizedDescription)"
        }
        removing = nil
    }

    private func isCurrentContext(userId: UUID, coupleId: UUID) -> Bool {
        env.activeUserId == userId && env.couple?.id == coupleId
    }

    private func pendingUploadPreview(_ pending: PendingAnniversaryUpload) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                if let image = UIImage(data: pending.thumbnailData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 72, height: 72)
                        .clipped()
                } else {
                    UsTwoTheme.surfaceElevated
                        .frame(width: 72, height: 72)
                        .overlay { ProgressView().tint(UsTwoTheme.accent) }
                }
                if pending.mediaKind == "video" {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(isAdding
                     ? (pending.mediaKind == "video" ? "Video đang tải lên" : "Ảnh đang tải lên")
                     : (pending.mediaKind == "video" ? "Video đang chờ thử lại" : "Ảnh đang chờ thử lại"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text(isAdding ? "Đang lưu vào ngày kỷ niệm…" : "Media chưa gắn vào ngày kỷ niệm")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct AnniversaryMediaTile: View {
    @Environment(AppEnvironment.self) private var env
    let attachment: AnniversaryMediaAttachmentItem
    @State private var imageData: Data?
    @State private var loadFailed = false

    var body: some View {
        ZStack {
            UsTwoTheme.surfaceElevated
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if loadFailed {
                Image(systemName: "photo.badge.exclamationmark").font(.title2).foregroundStyle(UsTwoTheme.textSecondary)
            } else {
                ProgressView().tint(UsTwoTheme.accent)
            }
            if attachment.mediaKind == "video" {
                Image(systemName: "play.fill").font(.title3.weight(.bold)).foregroundStyle(.white)
                    .padding(13).background(.black.opacity(0.48), in: Circle())
            }
        }
        .clipped()
        .task(id: attachment.mediaId) {
            loadFailed = false
            if let cached = env.mediaThumbnailCache[attachment.mediaId] {
                imageData = cached
                return
            }
            do {
                let data = try await env.gateway.fetchMediaThumbnailData(mediaId: attachment.mediaId)
                imageData = data
                env.mediaThumbnailCache[attachment.mediaId] = data
            } catch { imageData = nil; loadFailed = true }
        }
    }
}

private struct AnniversaryMediaViewer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let attachment: AnniversaryMediaAttachmentItem
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var isMuted = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if attachment.mediaKind == "video", let player {
                VideoPlayer(player: player)
                    .overlay(alignment: .bottomTrailing) {
                        Button {
                            isMuted.toggle()
                            player.isMuted = isMuted
                        } label: {
                            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.black.opacity(0.5), in: Circle()).padding(16)
                        }
                        .accessibilityLabel(isMuted ? "Bật tiếng video" : "Tắt tiếng video")
                    }
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit().padding(8)
            } else {
                VStack(spacing: 10) {
                    if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center) }
                    else { ProgressView().tint(.white); Text("Đang mở media…").font(.caption).foregroundStyle(.white.opacity(0.8)) }
                }
                .padding(24)
            }
            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                            .frame(width: 42, height: 42).background(.black.opacity(0.48), in: Circle())
                    }.accessibilityLabel("Đóng media kỷ niệm")
                }.padding(16)
                Spacer()
            }
        }
        .task(id: attachment.mediaId) { await load() }
        .onDisappear { player?.pause(); cleanup() }
        .preferredColorScheme(.dark)
    }

    @MainActor
    private func load() async {
        guard let coupleId = env.couple?.id, let userId = env.activeUserId else { return }
        do {
            let data = try await env.gateway.fetchMediaData(mediaId: attachment.mediaId)
            guard env.couple?.id == coupleId, env.activeUserId == userId, !Task.isCancelled else { return }
            if attachment.mediaKind == "video" {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ustwo_anniversary_play_\(attachment.mediaId.uuidString).mp4")
                try data.write(to: url, options: .atomic)
                videoURL = url
                player = AVPlayer(url: url)
                player?.isMuted = isMuted
                player?.play()
            } else if let loadedImage = UIImage(data: data) {
                image = loadedImage
            } else {
                errorMessage = "Tệp ảnh kỷ niệm không hợp lệ."
            }
        } catch { errorMessage = "Chưa mở được media: \(error.localizedDescription)" }
    }

    private func cleanup() {
        if let videoURL { try? FileManager.default.removeItem(at: videoURL) }
        videoURL = nil
        player = nil
    }
}
