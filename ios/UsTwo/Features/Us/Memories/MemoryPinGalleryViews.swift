import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import MapKit
import UIKit
import UniformTypeIdentifiers

private struct PinPickedVideoTransferable: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { value in
            SentTransferredFile(value.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_pin_\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: url)
            return Self(url: url)
        }
    }
}

private enum PinPhotoTransferState: String, Equatable {
    case waiting = "Đang chờ"
    case loading = "Đang lấy ảnh"
    case processing = "Đang xử lý"
    case uploading = "Đang tải lên"
    case uploaded = "Đã tải lên"
    case failed = "Cần thử lại"
}

private struct PinDraftPhoto: Identifiable {
    let id: UUID
    var mediaId: UUID?
    var mediaKind: String
    var pickerItem: PhotosPickerItem?
    var videoURL: URL?
    var localIdentifier: String?
    var previewData: Data?
    var state: PinPhotoTransferState
    var failure: String?

    init(mediaId: UUID, mediaKind: String = "photo") {
        id = UUID(); self.mediaId = mediaId; self.mediaKind = mediaKind == "video" ? "video" : "photo"
        pickerItem = nil; videoURL = nil; localIdentifier = nil; previewData = nil
        state = .uploaded; failure = nil
    }

    init(item: PhotosPickerItem) {
        id = UUID(); mediaId = nil
        mediaKind = item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) ? "video" : "photo"
        pickerItem = item; videoURL = nil; localIdentifier = item.itemIdentifier; previewData = nil
        state = .waiting; failure = nil
    }

    init(restoredID: UUID, mediaId: UUID?, mediaKind: String?, localIdentifier: String?, isUploaded: Bool) {
        id = restoredID; self.mediaId = mediaId; self.mediaKind = mediaKind == "video" ? "video" : "photo"
        pickerItem = nil; videoURL = nil; self.localIdentifier = localIdentifier; previewData = nil
        state = isUploaded ? .uploaded : .failed
        failure = isUploaded ? nil : (localIdentifier == nil
            ? "Mục chưa tải lên. Hãy chọn lại ảnh hoặc video từ iPhone."
            : "Tệp tạm đã hết hạn. Hãy chọn lại ảnh hoặc video từ iPhone.")
    }
}

private struct PinEditDraft {
    var pin: MemoryPinItem
    var photos: [PinDraftPhoto]
    let isNew: Bool
    var baseRevision: Int?
    var locationWasSelected: Bool
    private var operationId = UUID()
    private var operationSignature: String?
    private(set) var originalMediaIds: Set<UUID>

    init(pin: MemoryPinItem, isNew: Bool = false, locationWasSelected: Bool = false) {
        self.pin = pin
        self.photos = pin.orderedPhotoMediaIds.map { PinDraftPhoto(mediaId: $0, mediaKind: pin.mediaKind(for: $0)) }
        self.isNew = isNew
        self.baseRevision = pin.revision
        self.locationWasSelected = locationWasSelected
        self.originalMediaIds = Set(pin.orderedPhotoMediaIds)
    }

    var selectedMediaIds: [UUID] { photos.compactMap(\.mediaId) }
    var pendingPhotoCount: Int { photos.filter { $0.state != .uploaded }.count }

    mutating func operationIdForCurrentPayload() -> UUID {
        let signature = currentPayloadSignature
        if signature != operationSignature {
            operationSignature = signature
            operationId = UUID()
        }
        return operationId
    }

    private var currentPayloadSignature: String {
        [
            pin.id.uuidString, "revision:\(baseRevision ?? -1)", pin.title, pin.note ?? "", pin.status,
            String(format: "%.7f", pin.latitude), String(format: "%.7f", pin.longitude),
            pin.visitedDate?.timeIntervalSince1970.description ?? "", pin.addressText ?? "",
            photos.map { "\($0.mediaId?.uuidString ?? "local:\($0.id.uuidString)"):\($0.mediaKind)" }.joined(separator: ",")
        ].joined(separator: "|")
    }

    mutating func restoreOperationId(_ id: UUID) {
        operationId = id
        operationSignature = currentPayloadSignature
    }

    mutating func replacePhotos(_ photos: [PinDraftPhoto]) {
        self.photos = photos
    }

    mutating func accept(_ pin: MemoryPinItem) {
        let previews = Dictionary(uniqueKeysWithValues: photos.compactMap { photo in
            photo.mediaId.map { ($0, photo.previewData) }
        })
        self.pin = pin
        self.baseRevision = pin.revision
        self.originalMediaIds = Set(pin.orderedPhotoMediaIds)
        self.photos = pin.orderedPhotoMediaIds.map { id in
            var photo = PinDraftPhoto(mediaId: id, mediaKind: pin.mediaKind(for: id))
            photo.previewData = previews[id] ?? nil
            return photo
        }
        operationSignature = nil
    }
}

private struct StoredPinDraftPhoto: Codable {
    let id: UUID
    let mediaId: UUID?
    let mediaKind: String?
    let localIdentifier: String?
    let isUploaded: Bool
}

private struct StoredPinDraftCheckpoint: Codable {
    let version: Int
    let userId: UUID
    let coupleId: UUID
    let pin: MemoryPinItem
    let isNew: Bool
    let baseRevision: Int?
    let photos: [StoredPinDraftPhoto]
    let operationId: UUID
    let locationWasSelected: Bool
    let updatedAt: Date

    func makeDraft() -> PinEditDraft {
        var draft = PinEditDraft(pin: pin, isNew: isNew, locationWasSelected: locationWasSelected)
        draft.baseRevision = baseRevision
        draft.replacePhotos(photos.map { item in
            return PinDraftPhoto(restoredID: item.id, mediaId: item.mediaId, mediaKind: item.mediaKind, localIdentifier: item.localIdentifier, isUploaded: item.isUploaded)
        })
        draft.restoreOperationId(operationId)
        return draft
    }
}

private enum PinDraftCheckpointStore {
    static func key(userId: UUID, coupleId: UUID, pinId: UUID?, isNew: Bool) -> String {
        "ustwo.memory_pin_draft.\(userId.uuidString).\(coupleId.uuidString).\(isNew ? "new" : pinId?.uuidString ?? "unknown")"
    }

    static func load(key: String, userId: UUID, coupleId: UUID, from store: SecureStoreProtocol) -> StoredPinDraftCheckpoint? {
        guard let encoded = store.getString(forKey: key),
              let data = Data(base64Encoded: encoded),
              let checkpoint = try? JSONDecoder().decode(StoredPinDraftCheckpoint.self, from: data),
              checkpoint.version == 1, checkpoint.userId == userId, checkpoint.coupleId == coupleId else { return nil }
        return checkpoint
    }

    static func save(_ draft: PinEditDraft, operationId: UUID? = nil, locationWasSelected: Bool? = nil,
                     userId: UUID, coupleId: UUID, key: String, to store: SecureStoreProtocol) {
        var operationDraft = draft
        let operation = operationId ?? operationDraft.operationIdForCurrentPayload()
        let checkpoint = StoredPinDraftCheckpoint(
            version: 1, userId: userId, coupleId: coupleId, pin: draft.pin,
            isNew: draft.isNew, baseRevision: draft.baseRevision,
            photos: draft.photos.map { StoredPinDraftPhoto(id: $0.id, mediaId: $0.mediaId, mediaKind: $0.mediaKind, localIdentifier: $0.localIdentifier, isUploaded: $0.state == .uploaded) },
            operationId: operation, locationWasSelected: locationWasSelected ?? draft.locationWasSelected, updatedAt: Date()
        )
        guard let data = try? JSONEncoder().encode(checkpoint) else { return }
        try? store.setString(data.base64EncodedString(), forKey: key)
    }

    static func delete(key: String, from store: SecureStoreProtocol) {
        store.delete(forKey: key)
    }
}

private enum PinGalleryRoute: Identifiable, Equatable {
    case manage, add, progress, viewer(UUID)
    var id: String {
        switch self {
        case .manage: "manage"
        case .add: "add"
        case .progress: "progress"
        case .viewer(let id): "viewer-\(id.uuidString)"
        }
    }
    var isViewer: Bool { if case .viewer = self { true } else { false } }
}

private struct PinPhotoThumbnail: View {
    @EnvironmentObject private var env: AppEnvironment
    let photo: PinDraftPhoto
    var size: CGFloat = 64
    var width: CGFloat? = nil
    var height: CGFloat? = nil
    @State private var remoteData: Data?
    @State private var remoteMediaID: UUID?
    @State private var loadFailed = false

    private var thumbnailData: Data? {
        photo.previewData ?? photo.mediaId.flatMap { mediaId in
            env.mediaThumbnailCache[mediaId] ?? (photo.mediaKind == "photo" ? env.mediaCache[mediaId] : nil)
        }
            ?? (photo.mediaId == remoteMediaID ? remoteData : nil)
    }

    var body: some View {
        Group {
            if let data = thumbnailData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
                    .overlay(alignment: .bottomTrailing) {
                        if photo.mediaKind == "video" {
                            Image(systemName: "play.fill")
                                .font(.caption2.weight(.bold)).foregroundStyle(.white)
                                .padding(5).background(.black.opacity(0.58), in: Circle()).padding(4)
                        }
                    }
            } else {
                ZStack {
                    UsTwoPaperPalette.wineSoft
                    if photo.state == .waiting || photo.state == .loading || photo.state == .processing || photo.state == .uploading
                        || (photo.mediaId != nil && !loadFailed) {
                        ProgressView().tint(UsTwoPaperPalette.wine)
                    } else {
                        Image(systemName: photo.state == .failed ? "exclamationmark.triangle.fill" : "photo")
                            .foregroundStyle(photo.state == .failed ? UsTwoTheme.statusDanger : UsTwoPaperPalette.wine)
                    }
                }
            }
        }
        .frame(width: width ?? size, height: height ?? size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityLabel(photo.state == .failed ? "Mục media lỗi, cần thử lại" : (photo.mediaKind == "video" ? "Video kỷ niệm" : "Ảnh kỷ niệm"))
        .task(id: photo.mediaId) {
            guard let mediaId = photo.mediaId,
                  env.mediaThumbnailCache[mediaId] == nil,
                  (photo.mediaKind == "video" || env.mediaCache[mediaId] == nil),
                  photo.previewData == nil else { return }
            remoteData = nil; remoteMediaID = nil; loadFailed = false
            do {
                let data = try await env.gateway.fetchMediaThumbnailData(mediaId: mediaId)
                guard photo.mediaId == mediaId else { return }
                remoteData = data; remoteMediaID = mediaId
                env.mediaThumbnailCache[mediaId] = data
            } catch {
                guard photo.mediaId == mediaId else { return }
                loadFailed = true
            }
        }
    }
}

private struct MemoryPinSaveProgressSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: PinEditDraft
    let onSaved: (MemoryPinItem) -> Void
    let onCancel: () -> Void
    let onAccessLost: () -> Void

    @State private var isWorking = false
    @State private var isCommitting = false
    @State private var stopRequested = false
    @State private var hasStarted = false
    @State private var saveError: String?
    @State private var isCommitted = false
    @State private var remoteSnapshot: MemoryPinItem?
    @State private var remoteWasDeleted = false
    @State private var checkpointUserId: UUID?
    @State private var checkpointCoupleId: UUID?
    @State private var abandonedForContextChange = false

    private var checkpointKey: String? {
        guard let userId = checkpointUserId ?? env.activeUserId,
              let coupleId = checkpointCoupleId ?? env.couple?.id else { return nil }
        return PinDraftCheckpointStore.key(userId: userId, coupleId: coupleId, pinId: draft.pin.id, isNew: draft.isNew)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    progressHeaderSection
                    progressPhotoRowsSection
                    progressErrorSection
                    Spacer(minLength: 0)
                    progressActionSection
                }
                .padding(20)
            }
            .background(UsTwoPaperPalette.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isWorking && !isCommitting {
                        Button("Dừng và sửa") { stopRequested = true }.foregroundStyle(UsTwoPaperPalette.wine)
                    } else {
                        Button("Đóng") { dismiss() }
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .disabled(isWorking)
                    }
                }
            }
            .usTwoModalChrome()
            .interactiveDismissDisabled(isWorking)
            .usTwoOnChange(of: draft.pin) { _, _ in persistCheckpoint() }
            .usTwoOnChange(of: draft.selectedMediaIds) { _, _ in persistCheckpoint() }
            .usTwoOnChange(of: env.activeUserId) { _, userId in
                if let checkpointUserId, userId != checkpointUserId { closeAfterAccessLoss() }
            }
            .usTwoOnChange(of: env.couple?.id) { _, coupleId in
                if let checkpointCoupleId, coupleId != checkpointCoupleId { closeAfterAccessLoss() }
            }
            .task {
                guard !hasStarted else { return }
                hasStarted = true
                await save()
            }
        }
        .preferredColorScheme(.light)
    }

    @ViewBuilder
    private var progressHeaderSection: some View {
        Text("Lưu thay đổi")
            .font(UsTwoTheme.editorialTitle(28))
            .foregroundStyle(UsTwoPaperPalette.wine)
        Text(draft.pin.title.isEmpty ? "Địa điểm mới" : draft.pin.title)
            .font(.headline)
            .foregroundStyle(UsTwoPaperPalette.ink)
        Text(draft.pendingPhotoCount > 0 ? "Đang thêm \(draft.pendingPhotoCount) mục media" : "Đang lưu thông tin địa điểm")
            .font(.subheadline)
            .foregroundStyle(UsTwoPaperPalette.secondary)
    }

    @ViewBuilder
    private var progressPhotoRowsSection: some View {
        if draft.photos.isEmpty {
            Label("Chưa có ảnh hoặc video. Địa điểm vẫn được lưu bình thường.", systemImage: "photo")
                .font(.subheadline).foregroundStyle(UsTwoPaperPalette.secondary)
        }
        ForEach(Array(draft.photos.enumerated()), id: \.element.id) { index, photo in
            progressPhotoRow(index: index, photo: photo)
        }
    }

    private func progressPhotoRow(index: Int, photo: PinDraftPhoto) -> some View {
        HStack(spacing: 12) {
            PinPhotoThumbnail(photo: photo, size: 56)
            VStack(alignment: .leading, spacing: 5) {
                Text("\(photo.mediaKind == "video" ? "Video" : "Ảnh") \(index + 1)").font(.subheadline.weight(.semibold))
                Text(photo.failure ?? photo.state.rawValue)
                    .font(.caption).foregroundStyle(photo.state == .failed ? UsTwoTheme.statusDanger : UsTwoPaperPalette.secondary)
            }
            Spacer(minLength: 4)
            if photo.state == .failed {
                Button("Thử lại") { Task { await save(retryOnly: photo.id) } }
                    .font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
            } else if photo.state == .uploaded {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(UsTwoTheme.sage)
            } else {
                ProgressView().tint(UsTwoPaperPalette.wine)
            }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(UsTwoPaperPalette.divider).frame(height: 1) }
    }

    @ViewBuilder
    private var progressErrorSection: some View {
        if let saveError {
            Text(saveError).font(.subheadline).foregroundStyle(UsTwoTheme.statusDanger)
                .accessibilityAddTraits(.isStaticText)
            if saveError.contains("MEMORY_PIN_CONFLICT") || saveError.contains("thiết bị kia") {
                Button("Tải bản mới để so sánh") { Task { await loadRemoteSnapshot() } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
            }
            if remoteWasDeleted {
                Text("Địa điểm này đã được gỡ trên thiết bị kia. Bản nháp không được tự tạo lại.")
                    .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
            } else if let remoteSnapshot {
                remoteConflictCard(remoteSnapshot)
            }
        }
    }

    private func remoteConflictCard(_ remoteSnapshot: MemoryPinItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Bản đang có trên thiết bị kia").font(.caption.weight(.semibold))
            Text(remoteSnapshot.title).font(.subheadline.weight(.semibold))
            Text("\(remoteSnapshot.orderedPhotoMediaIds.count) mục media · \(remoteSnapshot.status == "visited" ? "Đã đến" : "Muốn đi") · phiên bản \(remoteSnapshot.revision ?? 0)")
                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
            if let note = remoteSnapshot.note, !note.isEmpty { Text(note).font(.caption).lineLimit(3) }
            Button("Dùng bản mới trên thiết bị kia") {
                draft.accept(remoteSnapshot)
                if let checkpointKey { PinDraftCheckpointStore.delete(key: checkpointKey, from: env.secureStore) }
                onSaved(remoteSnapshot)
                dismiss()
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Button("Ghi đè bằng bản nháp này") {
                draft.baseRevision = remoteSnapshot.revision
                draft.pin.revision = remoteSnapshot.revision
                self.remoteSnapshot = nil
                saveError = nil
                persistCheckpoint()
                Task { await save() }
            }
            .buttonStyle(PinPrimaryButtonStyle())
            Text("Lưu bản nháp sẽ thay danh sách ảnh và thông tin đang có bằng nội dung hiện tại.")
                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var progressActionSection: some View {
        if isWorking {
            HStack {
                ProgressView().tint(UsTwoPaperPalette.wine)
                Text(isCommitting ? "Đang lưu địa điểm…" : "Đang tải ảnh và video…").font(.subheadline)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
        } else if isCommitted {
            Label("Đã lưu", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(UsTwoTheme.sage).frame(maxWidth: .infinity, minHeight: 50)
        } else if draft.photos.contains(where: { $0.state == .failed }) {
            let keptOriginalCount = draft.photos.filter { photo in
                guard let id = photo.mediaId else { return false }
                return draft.originalMediaIds.contains(id)
            }.count
            Text("\(keptOriginalCount) mục cũ vẫn được giữ nguyên. Không thể lưu một phần gallery.")
                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
            Button("Thử lại media lỗi") { Task { await save() } }
                .buttonStyle(PinPrimaryButtonStyle())
            Button("Quay lại chỉnh sửa", action: onCancel)
                .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
                .frame(maxWidth: .infinity, minHeight: 44)
        } else if saveError != nil {
            Button("Thử lưu lại") { Task { await save() } }
                .buttonStyle(PinPrimaryButtonStyle())
            Button("Quay lại chỉnh sửa", action: onCancel)
                .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    @MainActor
    private func save(retryOnly: UUID? = nil) async {
        guard !isWorking, !isCommitted else { return }
        isWorking = true
        isCommitting = false
        stopRequested = false
        saveError = nil
        defer { isWorking = false; isCommitting = false }
        guard let coupleId = env.couple?.id else {
            saveError = "Không còn cặp đang hoạt động. Hãy tải lại địa điểm trước khi lưu."
            return
        }
        guard let userId = env.activeUserId else {
            closeAfterAccessLoss()
            return
        }
        if checkpointUserId == nil { checkpointUserId = userId }
        if checkpointCoupleId == nil { checkpointCoupleId = coupleId }
        guard checkpointUserId == userId, checkpointCoupleId == coupleId else {
            closeAfterAccessLoss()
            return
        }
        persistCheckpoint()

        for photoId in draft.photos.map(\.id) {
            guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                closeAfterAccessLoss()
                return
            }
            if stopRequested { break }
            if let retryOnly, photoId != retryOnly { continue }
            guard let index = draft.photos.firstIndex(where: { $0.id == photoId }), draft.photos[index].state != .uploaded else { continue }
            guard let item = draft.photos[index].pickerItem else {
                draft.photos[index].state = .failed
                draft.photos[index].failure = "Tệp không còn khả dụng. Hãy chọn lại ảnh hoặc video."
                continue
            }
            do {
                draft.photos[index].state = .loading
                guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                    closeAfterAccessLoss()
                    return
                }
                draft.photos[index].state = .processing
                let mediaData: Data
                let thumbnailData: Data
                let mimeType: String
                let durationSeconds: Double?
                if draft.photos[index].mediaKind == "video" {
                    guard let picked = try await item.loadTransferable(type: PinPickedVideoTransferable.self) else {
                        throw BackendError.forbidden("Không đọc được video đã chọn.")
                    }
                    draft.photos[index].videoURL = picked.url
                    guard let processed = await CameraMediaProcessor.processVideo(
                        inputURL: picked.url, maxDurationSeconds: 15, preserveAspectRatio: true
                    ) else {
                        try? FileManager.default.removeItem(at: picked.url)
                        draft.photos[index].videoURL = nil
                        throw BackendError.forbidden("Không xử lý được video đã chọn.")
                    }
                    try? FileManager.default.removeItem(at: picked.url)
                    draft.photos[index].videoURL = nil
                    mediaData = processed.mp4Data
                    thumbnailData = processed.thumbnailJpegData
                    mimeType = "video/mp4"
                    durationSeconds = processed.durationSeconds
                } else {
                    guard let raw = try await item.loadTransferable(type: Data.self) else {
                        throw BackendError.forbidden("Không đọc được ảnh đã chọn.")
                    }
                    let processed = await Task.detached(priority: .utility) {
                        CameraMediaProcessor.sanitizeAndCompress(imageData: raw)
                    }.value
                    guard let processed else { throw BackendError.forbidden("Không xử lý được ảnh này.") }
                    mediaData = processed.fullJpegData
                    thumbnailData = processed.thumbnailJpegData
                    mimeType = "image/jpeg"
                    durationSeconds = nil
                }
                guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                    closeAfterAccessLoss()
                    return
                }
                if stopRequested {
                    draft.photos[index].state = .waiting
                    persistCheckpoint()
                    break
                }
                draft.photos[index].state = .uploading
                let mediaId: UUID
                if let existingReservation = draft.photos[index].mediaId {
                    mediaId = existingReservation
                } else {
                    mediaId = try await env.gateway.reserveMemoryPinMedia(
                        coupleId: coupleId, mediaKind: draft.photos[index].mediaKind,
                        mimeType: mimeType, byteCount: Int64(mediaData.count), durationSeconds: durationSeconds
                    )
                    guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                        closeAfterAccessLoss()
                        return
                    }
                    draft.photos[index].mediaId = mediaId
                    draft.photos[index].state = .uploading
                    persistCheckpoint()
                }
                if stopRequested {
                    draft.photos[index].state = .waiting
                    persistCheckpoint()
                    break
                }
                try await env.gateway.uploadMemoryPinMedia(
                    coupleId: coupleId, mediaId: mediaId, mediaKind: draft.photos[index].mediaKind,
                    mimeType: mimeType, data: mediaData, thumbnailData: thumbnailData
                )
                guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                    closeAfterAccessLoss()
                    return
                }
                if draft.photos[index].mediaKind == "photo" {
                    env.mediaCache[mediaId] = mediaData
                }
                env.mediaThumbnailCache[mediaId] = thumbnailData
                draft.photos[index].mediaId = mediaId
                draft.photos[index].previewData = thumbnailData
                draft.photos[index].state = .uploaded
                draft.photos[index].failure = nil
                persistCheckpoint()
            } catch {
                guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                    closeAfterAccessLoss()
                    return
                }
                draft.photos[index].state = .failed
                draft.photos[index].failure = error.localizedDescription
                persistCheckpoint()
            }
        }
        if abandonedForContextChange { return }
        if stopRequested {
            stopRequested = false
            onCancel()
            return
        }
        guard !draft.photos.contains(where: { $0.state != .uploaded }) else {
            saveError = "Một ảnh hoặc video chưa tải được. Thử lại mục đó hoặc gỡ khỏi bản nháp."
            return
        }

        var candidate = draft.pin
        candidate.title = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = candidate.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        candidate.note = note.isEmpty ? nil : note
        if candidate.status == "planned" { candidate.visitedDate = nil }
        candidate.photoMediaIds = draft.selectedMediaIds
        candidate.mediaKindsById = Dictionary(uniqueKeysWithValues: draft.photos.compactMap { photo in
            photo.mediaId.map { ($0.uuidString, photo.mediaKind) }
        })
        candidate.mediaId = candidate.photoMediaIds?.first
        do {
            guard draftContextIsCurrent(userId: userId, coupleId: coupleId) else {
                closeAfterAccessLoss()
                return
            }
            isCommitting = true
            let operationId = draft.operationIdForCurrentPayload()
            persistCheckpoint(operationId: operationId)
            let saved = try await env.gateway.saveMemoryPinGallery(
                coupleId: coupleId, pin: candidate,
                expectedRevision: draft.isNew ? nil : draft.baseRevision,
                operationId: operationId
            )
            draft.accept(saved)
            if let checkpointKey { PinDraftCheckpointStore.delete(key: checkpointKey, from: env.secureStore) }
            isCommitted = true
            UsTwoHaptics.success()
            onSaved(saved)
            dismiss()
        } catch {
            saveError = error.localizedDescription.contains("MEMORY_PIN_CONFLICT")
                ? "Địa điểm vừa được thay đổi trên thiết bị kia. Bản nháp vẫn được giữ lại; hãy tải bản mới trước khi áp dụng."
                : "Chưa xác nhận được lần lưu. Bản nháp và ảnh đã tải lên vẫn được giữ; thử lưu lại để kiểm tra cùng yêu cầu.\n\(error.localizedDescription)"
        }
    }

    private func persistCheckpoint(operationId: UUID? = nil) {
        guard let userId = checkpointUserId ?? env.activeUserId,
              let coupleId = checkpointCoupleId ?? env.couple?.id,
              env.activeUserId == userId, env.couple?.id == coupleId,
              let checkpointKey else { return }
        PinDraftCheckpointStore.save(draft, operationId: operationId, userId: userId, coupleId: coupleId,
                                     key: checkpointKey, to: env.secureStore)
    }

    @MainActor
    private func loadRemoteSnapshot() async {
        guard let coupleId = checkpointCoupleId ?? env.couple?.id else { return }
        guard let userId = checkpointUserId ?? env.activeUserId else {
            closeAfterAccessLoss()
            return
        }
        do {
            let activeCouple = try await env.gateway.fetchCoupleSummary()
            guard env.activeUserId == userId, env.couple?.id == coupleId,
                  activeCouple.id == coupleId,
                  activeCouple.status == "active",
                  activeCouple.selfConfirmed, activeCouple.partnerConfirmed else {
                closeAfterAccessLoss()
                return
            }
            let pins = try await env.gateway.fetchMemoryPins(coupleId: coupleId)
            guard env.activeUserId == userId, env.couple?.id == coupleId else {
                closeAfterAccessLoss()
                return
            }
            remoteSnapshot = pins.first { $0.id == draft.pin.id }
            remoteWasDeleted = remoteSnapshot == nil
        } catch let error as BackendError {
            switch error {
            case .unauthenticated, .deviceRevoked, .forbidden(_):
                closeAfterAccessLoss()
            default:
                remoteSnapshot = nil
                remoteWasDeleted = false
                saveError = "Chưa tải được bản mới: \(error.localizedDescription)"
            }
        } catch {
            remoteSnapshot = nil
            remoteWasDeleted = false
            saveError = "Chưa tải được bản mới: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func draftContextIsCurrent(userId: UUID, coupleId: UUID) -> Bool {
        env.activeUserId == userId && env.couple?.id == coupleId
    }

    @MainActor
    private func closeAfterAccessLoss() {
        guard !abandonedForContextChange else { return }
        abandonedForContextChange = true
        stopRequested = true
        if let userId = checkpointUserId, let coupleId = checkpointCoupleId {
            let key = PinDraftCheckpointStore.key(userId: userId, coupleId: coupleId, pinId: draft.pin.id, isNew: draft.isNew)
            PinDraftCheckpointStore.delete(key: key, from: env.secureStore)
        }
        remoteSnapshot = nil
        remoteWasDeleted = false
        onAccessLost()
    }
}

private struct PinPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(UsTwoTheme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                configuration.isPressed ? UsTwoPaperPalette.winePressed : UsTwoPaperPalette.wine,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(reduceMotion ? nil : UsTwoTheme.quickAnimation, value: configuration.isPressed)
    }
}

private struct MemoryPinSelectPhotosSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: PinEditDraft
    let availableMoments: [MomentItem]
    let onDone: () -> Void
    let onCancel: () -> Void

    @State private var source = "shared"
    @State private var systemSelection: [PhotosPickerItem] = []
    @State private var albumItems: [MomentItem]
    @State private var isLoadingMore = false
    @State private var hasMore = true
    @State private var loadError: String?
    @State private var nextCursorMoment: MomentItem?
    @State private var checkpointPhotos: [PinDraftPhoto]
    @State private var previewLoadTask: Task<Void, Never>?
    @State private var showConfirmPreview = false
    @State private var confirmPreviewSelectedID: UUID?
    private let originalPhotoIDs: Set<UUID>
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

    init(draft: Binding<PinEditDraft>, availableMoments: [MomentItem], onDone: @escaping () -> Void, onCancel: @escaping () -> Void) {
        _draft = draft
        self.availableMoments = availableMoments
        self.onDone = onDone
        self.onCancel = onCancel
        let sorted = availableMoments.filter { $0.recalledAt == nil && $0.mediaId != nil && ($0.mediaKind == "photo" || $0.mediaKind == "video") }
            .sorted { $0.createdAt > $1.createdAt }
        _albumItems = State(initialValue: sorted)
        _nextCursorMoment = State(initialValue: sorted.last)
        _hasMore = State(initialValue: sorted.count >= 60)
        _checkpointPhotos = State(initialValue: draft.wrappedValue.photos)
        originalPhotoIDs = draft.wrappedValue.originalMediaIds
    }

    private var room: Int { max(0, 10 - draft.photos.count) }
    private var pendingReselectCount: Int {
        draft.photos.filter { $0.state == .failed && $0.pickerItem == nil && $0.localIdentifier != nil }.count
    }
    private var newlySelectedPhotos: [PinDraftPhoto] {
        let checkpointIDs = Set(checkpointPhotos.map(\.id))
        let checkpointFailedIDs = Set(checkpointPhotos.filter { $0.state == .failed }.map(\.id))
        return draft.photos.filter { photo in
            !checkpointIDs.contains(photo.id) || (checkpointFailedIDs.contains(photo.id) && photo.state == .waiting)
        }
    }
    private var newlySelectedCount: Int { newlySelectedPhotos.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                UsTwoSegmentedControl(
                    selection: $source,
                    options: [
                        UsTwoSegmentedOption("shared", title: "Album chung"),
                        UsTwoSegmentedOption("iphone", title: "iPhone")
                    ]
                )
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)

                if source == "shared" {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 5) {
                            ForEach(albumItems) { moment in
                                albumCell(moment)
                            }
                            if hasMore {
                                ProgressView().tint(UsTwoPaperPalette.wine)
                                    .frame(maxWidth: .infinity).gridCellColumns(3)
                                    .task { await loadMoreAlbum() }
                            }
                        }
                        .padding(.horizontal, 12).padding(.bottom, 16)
                        if let loadError {
                            VStack(spacing: 8) {
                                Text(loadError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger)
                                Button("Thử tải lại") { Task { await loadMoreAlbum(force: true) } }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                            }.padding()
                        }
                        if albumItems.isEmpty && !isLoadingMore {
                            UsTwoContentUnavailableView(
                                "Album chưa có ảnh hoặc video",
                                systemImage: "photo.on.rectangle.angled",
                                description: "Ảnh và video được chia sẻ vào Album sẽ xuất hiện tại đây."
                            )
                            .padding(.top, 40)
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        PhotosPicker(selection: $systemSelection, maxSelectionCount: max(1, room + pendingReselectCount), matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                            Label("Chọn ảnh hoặc video từ iPhone", systemImage: "photo.badge.plus")
                                .font(.headline).foregroundStyle(UsTwoPaperPalette.wine)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(room == 0 && pendingReselectCount == 0)
                        if room == 0 && pendingReselectCount == 0 {
                            Text(draft.photos.count > 10 ? "Địa điểm cũ đang có hơn 10 mục; không bị cắt. Gỡ mục để thêm mục mới." : "Đã đủ 10 ảnh hoặc video.")
                                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
                        } else if room == 0 {
                            Text("Chọn lại ảnh đang chờ tải lên để tiếp tục.")
                                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
                        } else {
                            Text("Ảnh và video được thêm theo đúng thứ tự bạn chọn. iCloud có thể cần tải tệp trước khi lưu. Video dài hơn sẽ được cắt còn 15 giây đầu.")
                                .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
                        }
                        selectedPreviewStrip
                        Spacer()
                    }.padding(18)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Đã chọn \(newlySelectedCount) mục").font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.ink)
                        Text("\(draft.photos.count)/10 mục").font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
                    }
                    Spacer()
                    Button {
                        confirmPreviewSelectedID = newlySelectedPhotos.first?.id
                        showConfirmPreview = true
                    } label: {
                        Text("Xem trước (\(newlySelectedCount))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(UsTwoPaperPalette.wine, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .opacity(newlySelectedCount > 0 ? 1.0 : 0.45)
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(newlySelectedCount == 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            }
            .navigationTitle("Thêm ảnh hoặc video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { draft.photos = checkpointPhotos; onCancel() }.foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .usTwoModalChrome()
            .sheet(isPresented: $showConfirmPreview) {
                MemoryPinConfirmPreviewSheet(
                    draft: $draft,
                    checkpointPhotoIDs: Set(checkpointPhotos.map(\.id)),
                    initialPhotoID: confirmPreviewSelectedID,
                    onBackToPicker: { showConfirmPreview = false },
                    onConfirmUpload: {
                        showConfirmPreview = false
                        onDone()
                    }
                )
            }
            .usTwoOnChange(of: systemSelection) { _, selected in
                guard !selected.isEmpty else { return }
                var seenIdentifiers = Set(draft.photos.compactMap(\.localIdentifier))
                var previewRequests: [(UUID, PhotosPickerItem)] = []
                for item in selected {
                    if let identifier = item.itemIdentifier {
                        if let existingIndex = draft.photos.firstIndex(where: { $0.localIdentifier == identifier }) {
                            if draft.photos[existingIndex].state != .uploaded {
                                draft.photos[existingIndex].pickerItem = item
                                draft.photos[existingIndex].mediaKind = item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) ? "video" : "photo"
                                draft.photos[existingIndex].videoURL = nil
                                draft.photos[existingIndex].localIdentifier = identifier
                                draft.photos[existingIndex].state = .waiting
                                draft.photos[existingIndex].failure = nil
                                previewRequests.append((draft.photos[existingIndex].id, item))
                            }
                            continue
                        }
                        guard seenIdentifiers.insert(identifier).inserted else { continue }
                    }
                    guard draft.photos.count < 10 else { break }
                    let photo = PinDraftPhoto(item: item)
                    draft.photos.append(photo)
                    previewRequests.append((photo.id, item))
                }
                systemSelection = []
                guard !previewRequests.isEmpty else { return }
                previewLoadTask?.cancel()
                previewLoadTask = Task { @MainActor in
                    for (photoId, item) in previewRequests {
                        guard !Task.isCancelled else { break }
                        await loadPreview(for: item, photoId: photoId)
                    }
                    if !Task.isCancelled {
                        previewLoadTask = nil
                        if !newlySelectedPhotos.isEmpty {
                            confirmPreviewSelectedID = newlySelectedPhotos.first?.id
                            showConfirmPreview = true
                        }
                    }
                }
            }
            .onDisappear {
                previewLoadTask?.cancel()
                previewLoadTask = nil
            }
        }
        .preferredColorScheme(.light)
    }

    @MainActor
    private func loadPreview(for item: PhotosPickerItem, photoId: UUID) async {
        let previewData: Data?
        let isVideo = item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) })
        if isVideo {
            guard let picked = try? await item.loadTransferable(type: PinPickedVideoTransferable.self) else { return }
            defer { try? FileManager.default.removeItem(at: picked.url) }
            let videoURL = picked.url
            previewData = await Task.detached(priority: .utility) {
                let asset = AVURLAsset(url: videoURL)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 480, height: 480)
                guard let image = try? generator.copyCGImage(
                    at: CMTime(seconds: 0.1, preferredTimescale: 600),
                    actualTime: nil
                ) else { return nil }
                return UIImage(cgImage: image).jpegData(compressionQuality: 0.74)
            }.value
        } else {
            guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
            previewData = await Task.detached(priority: .utility) {
                CameraMediaProcessor.sanitizeAndCompress(imageData: raw)?.thumbnailJpegData
            }.value
        }
        guard !Task.isCancelled, let previewData,
              let index = draft.photos.firstIndex(where: { $0.id == photoId }) else { return }
        draft.photos[index].previewData = previewData
    }

    @ViewBuilder
    private var selectedPreviewStrip: some View {
        if !draft.photos.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ảnh và video đã chọn · \(draft.photos.count)/10")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(draft.photos.enumerated()), id: \.element.id) { index, photo in
                            Button {
                                confirmPreviewSelectedID = photo.id
                                if newlySelectedPhotos.contains(where: { $0.id == photo.id }) {
                                    showConfirmPreview = true
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    PinPhotoThumbnail(photo: photo, size: 76)
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(index == 0 ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider, lineWidth: 1.5))
                                    Text(photo.state == .failed ? "Cần chọn lại" : "\(index + 1)")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(photo.state == .failed ? UsTwoTheme.statusDanger : UsTwoPaperPalette.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Mục \(index + 1), \(photo.mediaKind == "video" ? "video" : "ảnh")")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func albumCell(_ moment: MomentItem) -> some View {
        let mediaId = moment.mediaId
        let alreadyInDraft = draft.selectedMediaIds.contains(mediaId)
        Button {
            if let index = draft.photos.firstIndex(where: { $0.mediaId == mediaId }) {
                if !originalPhotoIDs.contains(mediaId) { draft.photos.remove(at: index) }
            } else if draft.photos.count < 10 {
                let mediaKind = moment.mediaKind ?? (moment.isVideoMedia ? "video" : "photo")
                draft.photos.append(PinDraftPhoto(mediaId: mediaId, mediaKind: mediaKind))
            }
        } label: {
            MomentImageView(moment: moment, contentMode: .fill, autoplayVideo: false)
                .aspectRatio(1, contentMode: .fill)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if alreadyInDraft {
                        Image(systemName: originalPhotoIDs.contains(mediaId) ? "checkmark.circle.fill" : "1.circle.fill")
                            .font(.title3).foregroundStyle(.white).shadow(radius: 2).padding(5)
                    }
                }
                .overlay {
                    if originalPhotoIDs.contains(mediaId ?? UUID()) {
                        Color.black.opacity(0.28)
                        Text("Đã thêm").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(mediaId == nil || originalPhotoIDs.contains(mediaId ?? UUID()) || (!alreadyInDraft && draft.photos.count >= 10))
        .accessibilityLabel(alreadyInDraft ? "Media đã chọn" : "Thêm ảnh hoặc video từ Album")
    }

    @MainActor
    private func loadMoreAlbum(force: Bool = false) async {
        guard let coupleId = env.couple?.id, !isLoadingMore, force || hasMore else { return }
        guard let cursor = nextCursorMoment else { hasMore = false; return }
        isLoadingMore = true
        loadError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await env.gateway.fetchAlbumMomentsPage(
                coupleId: coupleId, beforeCreatedAt: cursor.createdAt, beforeId: cursor.id, limit: 60
            )
            let existing = Set(albumItems.map(\.id))
            albumItems.append(contentsOf: page.items.filter { $0.recalledAt == nil && ($0.mediaKind == "photo" || $0.mediaKind == "video") && !existing.contains($0.id) })
            albumItems.sort { $0.createdAt > $1.createdAt }
            nextCursorMoment = albumItems.last
            hasMore = page.hasMore
        } catch {
            loadError = "Chưa tải thêm được Album. Lựa chọn hiện tại vẫn được giữ."
            hasMore = false
        }
    }
}

private struct MemoryPinConfirmPreviewSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Binding var draft: PinEditDraft
    let checkpointPhotoIDs: Set<UUID>
    let initialPhotoID: UUID?
    let onBackToPicker: () -> Void
    let onConfirmUpload: () -> Void

    @State private var activeID: UUID?
    @State private var fullImage: UIImage?
    @State private var videoPlayer: AVPlayer?
    @State private var tempVideoURL: URL?
    @State private var isLoadingMedia = false
    @State private var isMuted = false

    private var pendingItems: [PinDraftPhoto] {
        draft.photos.filter { !checkpointPhotoIDs.contains($0.id) }
    }

    private var currentItem: PinDraftPhoto? {
        if let activeID, let found = pendingItems.first(where: { $0.id == activeID }) {
            return found
        }
        return pendingItems.first
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let item = currentItem {
                    mainPreviewStage(for: item)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    if pendingItems.count > 1 {
                        thumbnailStrip
                    }

                    Text(item.mediaKind == "video"
                         ? "Video sẽ được cắt tối đa 15 giây đầu khi lưu vào địa điểm."
                         : "Kiểm tra ảnh trước khi thêm vào địa điểm kỷ niệm.")
                        .font(.footnote)
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                } else {
                    UsTwoEmptyStateView(
                        icon: "photo.on.rectangle.angled",
                        title: "Chưa có mục nào được chọn",
                        subtitle: "Quay lại để chọn ảnh hoặc video muốn thêm vào địa điểm."
                    )
                }
                Spacer(minLength: 0)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    UsTwoSecondaryButton("Chọn lại", minHeight: 50, action: onBackToPicker)
                    UsTwoPrimaryButton(
                        pendingItems.count > 1 ? "Xác nhận (\(pendingItems.count) mục)" : "Xác nhận thêm",
                        systemImage: "checkmark",
                        action: onConfirmUpload
                    )
                    .disabled(pendingItems.isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            }
            .navigationTitle("Xem trước (\(pendingItems.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chọn lại", action: onBackToPicker)
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .usTwoModalChrome()
            .onAppear {
                if activeID == nil {
                    activeID = initialPhotoID ?? pendingItems.first?.id
                }
            }
            .task(id: currentItem?.id) {
                await loadFullPreview(for: currentItem)
            }
            .onDisappear { cleanPlayer() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func mainPreviewStage(for item: PinDraftPhoto) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if item.mediaKind == "video", let videoPlayer {
                VideoPlayer(player: videoPlayer)
                    .frame(maxWidth: .infinity)
                    .frame(height: 340)
                    .background(Color.black)

                Button {
                    isMuted.toggle()
                    videoPlayer.isMuted = isMuted
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .padding(12)
                .accessibilityLabel(isMuted ? "Bật tiếng video" : "Tắt tiếng video")
            } else if let fullImage {
                Image(uiImage: fullImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .background(UsTwoPaperPalette.controlSurface)
            } else if let data = item.previewData, let thumb = UIImage(data: data) {
                Image(uiImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .background(UsTwoPaperPalette.controlSurface)
                    .overlay {
                        if isLoadingMedia {
                            ProgressView()
                                .tint(.white)
                                .padding(12)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                    }
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(UsTwoPaperPalette.controlSurface)
                    .frame(maxWidth: .infinity, minHeight: 280)
                    .overlay { ProgressView().tint(UsTwoPaperPalette.wine) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
        }
    }

    private var thumbnailStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(pendingItems) { item in
                    let isSelected = item.id == currentItem?.id
                    ZStack(alignment: .topTrailing) {
                        Button {
                            UsTwoHaptics.light()
                            activeID = item.id
                        } label: {
                            PinPhotoThumbnail(photo: item, size: 68)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(isSelected ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider, lineWidth: isSelected ? 2 : 1)
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            UsTwoHaptics.light()
                            draft.photos.removeAll { $0.id == item.id }
                            if activeID == item.id {
                                activeID = pendingItems.first?.id
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white, UsTwoTheme.statusDanger)
                        }
                        .offset(x: 6, y: -6)
                        .accessibilityLabel("Bỏ mục này")
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @MainActor
    private func loadFullPreview(for item: PinDraftPhoto?) async {
        cleanPlayer()
        fullImage = nil
        guard let item else { return }
        isLoadingMedia = true
        defer { isLoadingMedia = false }

        if item.mediaKind == "video" {
            if let pickerItem = item.pickerItem {
                if let picked = try? await pickerItem.loadTransferable(type: PinPickedVideoTransferable.self), !Task.isCancelled {
                    tempVideoURL = picked.url
                    let avPlayer = AVPlayer(url: picked.url)
                    avPlayer.isMuted = isMuted
                    videoPlayer = avPlayer
                    avPlayer.play()
                    return
                }
            } else if let mediaId = item.mediaId {
                if let data = try? await env.gateway.fetchMediaData(mediaId: mediaId), !Task.isCancelled {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ustwo_pin_confirm_\(mediaId.uuidString).mp4")
                    if (try? data.write(to: url, options: .atomic)) != nil {
                        tempVideoURL = url
                        let avPlayer = AVPlayer(url: url)
                        avPlayer.isMuted = isMuted
                        videoPlayer = avPlayer
                        avPlayer.play()
                        return
                    }
                }
            }
        } else {
            if let pickerItem = item.pickerItem {
                if let raw = try? await pickerItem.loadTransferable(type: Data.self), !Task.isCancelled {
                    let img = await Task.detached(priority: .utility) {
                        CameraMediaProcessor.sanitizeAndCompress(imageData: raw).flatMap { UIImage(data: $0.fullJpegData) }
                    }.value
                    if !Task.isCancelled { fullImage = img }
                    return
                }
            } else if let mediaId = item.mediaId {
                if let cached = env.mediaCache[mediaId], let img = UIImage(data: cached) {
                    fullImage = img
                    return
                }
                if let data = try? await env.gateway.fetchMediaData(mediaId: mediaId), !Task.isCancelled, let img = UIImage(data: data) {
                    env.mediaCache[mediaId] = data
                    fullImage = img
                    return
                }
            }
        }
    }

    private func cleanPlayer() {
        videoPlayer?.pause()
        videoPlayer = nil
        if let tempVideoURL {
            try? FileManager.default.removeItem(at: tempVideoURL)
        }
        tempVideoURL = nil
    }
}

private struct MemoryPinManagePhotosSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: PinEditDraft
    let onAdd: () -> Void
    let onView: (UUID) -> Void
    let onSave: () -> Void
    @State private var checkpoint: [PinDraftPhoto]
    @State private var removed: (PinDraftPhoto, Int)?
    @State private var showUndo = false

    init(draft: Binding<PinEditDraft>, onAdd: @escaping () -> Void, onView: @escaping (UUID) -> Void, onSave: @escaping () -> Void) {
        _draft = draft; self.onAdd = onAdd; self.onView = onView; self.onSave = onSave
        _checkpoint = State(initialValue: draft.wrappedValue.photos)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(draft.pin.title.isEmpty ? "Địa điểm mới" : draft.pin.title)
                        .font(UsTwoTheme.editorialTitle(28)).foregroundStyle(UsTwoPaperPalette.wine)
                    Text("\(draft.photos.count)/10 mục media").font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.secondary)
                    if let cover = draft.photos.first {
                        HStack(spacing: 10) {
                            Button { onView(cover.id) } label: {
                            ZStack(alignment: .bottomLeading) {
                                PinPhotoThumbnail(photo: cover, size: 150)
                                    .frame(maxWidth: .infinity).frame(height: 150)
                                    .clipped()
                                Text(cover.mediaKind == "video" ? "Video bìa" : "Ảnh bìa").font(.caption.weight(.semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(.black.opacity(0.48), in: Capsule()).padding(10)
                            }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }.buttonStyle(.plain)
                            Menu {
                                Button("Xem media") { onView(cover.id) }
                                Button("Gỡ media bìa", role: .destructive) { remove(cover.id) }
                            } label: {
                                Image(systemName: "ellipsis").font(.headline).foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("Tùy chọn ảnh bìa")
                        }
                    } else {
                        Text("Chưa có ảnh hoặc video · Thêm media đầu tiên").font(.subheadline).foregroundStyle(UsTwoPaperPalette.secondary)
                            .frame(maxWidth: .infinity, minHeight: 92).background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    ForEach(Array(draft.photos.enumerated()).dropFirst(), id: \.element.id) { index, photo in
                        HStack(spacing: 12) {
                            Button { onView(photo.id) } label: { PinPhotoThumbnail(photo: photo, size: 82) }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(photo.mediaKind == "video" ? "Video" : "Ảnh") \(index + 1)").font(.subheadline.weight(.semibold))
                                Button("Đặt làm ảnh bìa") { moveToCover(photo.id) }
                                    .font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
                                if let failure = photo.failure { Text(failure).font(.caption2).foregroundStyle(UsTwoTheme.statusDanger).lineLimit(2) }
                            }
                            Spacer(minLength: 2)
                            Menu {
                                Button("Xem media") { onView(photo.id) }
                                Button("Di chuyển lên") { move(photo.id, by: -1) }.disabled(index <= 1)
                                Button("Di chuyển xuống") { move(photo.id, by: 1) }.disabled(index >= draft.photos.count - 1)
                                Button("Gỡ khỏi địa điểm", role: .destructive) { remove(photo.id) }
                            } label: {
                                Image(systemName: "ellipsis").font(.headline).foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("Tùy chọn ảnh \(index + 1)")
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(UsTwoPaperPalette.divider).frame(height: 1) }
                        .accessibilityElement(children: .contain)
                        .accessibilityAction(named: "Di chuyển lên") { move(photo.id, by: -1) }
                        .accessibilityAction(named: "Di chuyển xuống") { move(photo.id, by: 1) }
                        .draggable(photo.id.uuidString)
                        .dropDestination(for: String.self) { values, _ in
                            guard let raw = values.first, let source = UUID(uuidString: raw) else { return false }
                            move(source, before: photo.id)
                            return true
                        }
                    }
                    if showUndo, let removed {
                        HStack {
                            Text("Đã gỡ ảnh khỏi bản nháp").font(.caption).foregroundStyle(UsTwoPaperPalette.ink)
                            Spacer()
                            Button("Hoàn tác") { draft.photos.insert(removed.0, at: min(removed.1, draft.photos.count)); showUndo = false; self.removed = nil }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }.padding(12).background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    UsTwoSecondaryButton(draft.photos.isEmpty ? "Thêm ảnh đầu tiên" : "Thêm ảnh", systemImage: "plus", variant: .outlined, minHeight: 50, action: onAdd)
                        .disabled(draft.photos.count >= 10)
                    if draft.photos.count >= 10 { Text("Đã đủ 10 ảnh.").font(.caption).foregroundStyle(UsTwoPaperPalette.secondary) }
                }
                .padding(16)
            }
            .navigationTitle("Quản lý media")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { draft.photos = checkpoint; dismiss() }.foregroundStyle(UsTwoPaperPalette.wine)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong", action: onSave).fontWeight(.semibold).foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .usTwoModalChrome()
            .interactiveDismissDisabled(true)
        }
    }

    private func moveToCover(_ id: UUID) {
        guard let index = draft.photos.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            let photo = draft.photos.remove(at: index)
            draft.photos.insert(photo, at: 0)
        }
        UsTwoHaptics.light()
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = draft.photos.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let destination = index + offset
        guard destination > 0, destination < draft.photos.count else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { draft.photos.swapAt(index, destination) }
        UsTwoHaptics.light()
    }

    private func move(_ sourceId: UUID, before targetId: UUID) {
        guard let source = draft.photos.firstIndex(where: { $0.id == sourceId }),
              let target = draft.photos.firstIndex(where: { $0.id == targetId }), source > 0, target > 0, source != target else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            let photo = draft.photos.remove(at: source)
            let nextTarget = draft.photos.firstIndex(where: { $0.id == targetId }) ?? (draft.photos.count - 1)
            draft.photos.insert(photo, at: nextTarget)
        }
        UsTwoHaptics.light()
    }

    private func remove(_ id: UUID) {
        guard let index = draft.photos.firstIndex(where: { $0.id == id }) else { return }
        removed = (draft.photos.remove(at: index), index)
        showUndo = true
    }
}

private struct MemoryPinPhotoViewer: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: PinEditDraft
    @Binding var photoId: UUID
    let canEdit: Bool
    @State private var fullPhoto: Data?
    @State private var loadedId: UUID?
    @State private var videoPlayer: AVPlayer?
    @State private var videoURL: URL?
    @State private var isMuted = false
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var showControls = true

    private var photo: PinDraftPhoto? { draft.photos.first { $0.id == photoId } }
    private var index: Int { draft.photos.firstIndex { $0.id == photoId } ?? 0 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $photoId) {
                ForEach(draft.photos) { item in
                    Group {
                        if item.mediaKind == "video" {
                            if item.id == photoId, let videoPlayer {
                                VideoPlayer(player: videoPlayer)
                                    .overlay(alignment: .bottomTrailing) {
                                        Button {
                                            isMuted.toggle()
                                            videoPlayer.isMuted = isMuted
                                        } label: {
                                            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                                .frame(width: 42, height: 42).background(.black.opacity(0.52), in: Circle())
                                        }
                                        .accessibilityLabel(isMuted ? "Bật tiếng video" : "Tắt tiếng video")
                                        .padding(18)
                                    }
                            } else {
                                VStack(spacing: 10) {
                                    ProgressView().tint(.white)
                                    Text(isLoading ? "Đang tải video…" : "Video chưa sẵn sàng")
                                        .font(.caption).foregroundStyle(.white.opacity(0.8))
                                }
                            }
                        } else if let data = item.id == loadedId ? fullPhoto : item.previewData ?? item.mediaId.flatMap({ env.mediaThumbnailCache[$0] ?? env.mediaCache[$0] }),
                           let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .scaleEffect(item.id == photoId ? zoom : 1)
                                .offset(item.id == photoId ? pan : .zero)
                                .gesture(MagnificationGesture().onChanged { value in if item.id == photoId { zoom = min(4, max(1, value)) } }.onEnded { _ in zoom = min(4, max(1, zoom)) })
                                .simultaneousGesture(DragGesture().onChanged { value in if item.id == photoId && zoom > 1 { pan = value.translation } }.onEnded { _ in if zoom <= 1 { pan = .zero } })
                                .onTapGesture(count: 2) { withAnimation(.easeOut(duration: 0.18)) { zoom = zoom > 1 ? 1 : 2 } }
                        } else {
                            VStack(spacing: 10) {
                                ProgressView().tint(.white)
                                Text(isLoading ? "Đang tải ảnh…" : "Ảnh chưa sẵn sàng")
                                    .font(.caption).foregroundStyle(.white.opacity(0.8))
                            }
                        }
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .scrollDisabled(zoom > 1)
        .usTwoOnChange(of: photoId) { _, _ in
            cleanVideoPlayer()
            zoom = 1; pan = .zero; fullPhoto = nil; loadedId = nil; loadError = nil
        }
            .task(id: photoId) { await loadCurrentPhoto() }
        .onDisappear { cleanVideoPlayer() }

            if showControls {
                VStack {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                        }.accessibilityLabel("Đóng ảnh")
                        Spacer()
                        Text("\(index + 1)/\(draft.photos.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.45), in: Capsule())
                        Spacer()
                        if photo?.mediaKind == "video" {
                            Button {
                                isMuted.toggle()
                                videoPlayer?.isMuted = isMuted
                            } label: {
                                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.headline).foregroundStyle(.white)
                                    .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                            }.accessibilityLabel(isMuted ? "Bật tiếng video" : "Tắt tiếng video")
                        }
                        Menu {
                            if canEdit {
                                if draft.photos.count > 1 { Button("Đặt làm ảnh bìa") { setCover() } }
                                Button("Gỡ khỏi địa điểm", role: .destructive) { removeCurrent() }
                            }
                            if let loadError { Button("Thử tải lại") { Task { await loadCurrentPhoto(force: true) } } }
                        } label: {
                            Image(systemName: "ellipsis").font(.headline).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
                        }.accessibilityLabel("Tùy chọn media")
                    }.padding(.horizontal, 18).padding(.top, 12)
                    Spacer()
                    if let loadError {
                        Button("Thử tải lại") { Task { await loadCurrentPhoto(force: true) } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.5), in: Capsule())
                    }
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(draft.photos.enumerated()), id: \.element.id) { ix, item in
                                    Button { photoId = item.id } label: {
                                        PinPhotoThumbnail(photo: item, size: 58)
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(item.id == photoId ? .white : .clear, lineWidth: 2))
                                    }.buttonStyle(.plain).id(item.id).accessibilityLabel("\(item.mediaKind == "video" ? "Video" : "Ảnh") \(ix + 1) trên \(draft.photos.count)")
                                }
                            }.padding(.horizontal, 16)
                        }.usTwoOnChange(of: photoId) { _, id in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) } }
                    }
                    .padding(.bottom, 24)
                }
                .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { showControls.toggle() } }
        .accessibilityAction(named: "Đóng ảnh") { dismiss() }
        .usTwoOnChange(of: draft.photos.map(\.id)) { oldIds, newIds in
            guard !newIds.contains(photoId) else { return }
            guard !newIds.isEmpty else { dismiss(); return }
            let oldIndex = oldIds.firstIndex(of: photoId) ?? 0
            photoId = newIds[min(oldIndex, newIds.count - 1)]
        }
        .simultaneousGesture(DragGesture(minimumDistance: 90).onEnded { value in
            if zoom == 1 && value.translation.height > 130 { dismiss() }
        })
        .preferredColorScheme(.dark)
    }

    @MainActor private func loadCurrentPhoto(force: Bool = false) async {
        guard let item = photo else { return }
        guard force || loadedId != item.id else { return }
        isLoading = true; loadError = nil
        defer { isLoading = false }
        if let mediaId = item.mediaId {
            do {
                let data = try await env.gateway.fetchMediaData(mediaId: mediaId)
                guard photo?.id == item.id else { return }
                if item.mediaKind == "video" {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ustwo_pin_play_\(mediaId.uuidString).mp4")
                    try data.write(to: url, options: .atomic)
                    guard photo?.id == item.id else { try? FileManager.default.removeItem(at: url); return }
                    videoURL = url
                    videoPlayer = AVPlayer(url: url)
                    videoPlayer?.isMuted = isMuted
                    videoPlayer?.play()
                    loadedId = item.id
                } else {
                    env.mediaCache[mediaId] = data
                    fullPhoto = data; loadedId = item.id
                }
            } catch {
                guard photo?.id == item.id else { return }
                loadError = error.localizedDescription
            }
            return
        }
        guard let pickerItem = item.pickerItem else { loadError = "Tệp không còn khả dụng."; return }
        do {
            if item.mediaKind == "video" {
                guard let picked = try await pickerItem.loadTransferable(type: PinPickedVideoTransferable.self) else {
                    throw BackendError.forbidden("Không xử lý được video đã chọn.")
                }
                defer { try? FileManager.default.removeItem(at: picked.url) }
                guard let processed = await CameraMediaProcessor.processVideo(inputURL: picked.url, maxDurationSeconds: 15, preserveAspectRatio: true) else {
                    throw BackendError.forbidden("Không xử lý được video đã chọn.")
                }
                guard photo?.id == item.id else { return }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ustwo_pin_preview_\(item.id.uuidString).mp4")
                try processed.mp4Data.write(to: url, options: .atomic)
                videoURL = url
                videoPlayer = AVPlayer(url: url)
                videoPlayer?.isMuted = isMuted
                videoPlayer?.play()
                loadedId = item.id
                return
            }
            guard let raw = try await pickerItem.loadTransferable(type: Data.self) else { throw BackendError.forbidden("Không đọc được ảnh đã chọn.") }
            let processed = await Task.detached(priority: .utility) { CameraMediaProcessor.sanitizeAndCompress(imageData: raw) }.value
            guard let processed else { throw BackendError.forbidden("Không xử lý được ảnh đã chọn.") }
            guard photo?.id == item.id else { return }
            fullPhoto = processed.fullJpegData; loadedId = item.id
        } catch {
            guard photo?.id == item.id else { return }
            loadError = error.localizedDescription
        }
    }

    private func cleanVideoPlayer() {
        videoPlayer?.pause()
        videoPlayer = nil
        if let videoURL { try? FileManager.default.removeItem(at: videoURL) }
        videoURL = nil
    }

    private func setCover() {
        guard let idx = draft.photos.firstIndex(where: { $0.id == photoId }) else { return }
        let current = draft.photos.remove(at: idx); draft.photos.insert(current, at: 0)
    }

    private func removeCurrent() {
        guard let idx = draft.photos.firstIndex(where: { $0.id == photoId }) else { return }
        draft.photos.remove(at: idx)
        if draft.photos.isEmpty { dismiss() }
        else { photoId = draft.photos[min(idx, draft.photos.count - 1)].id }
    }
}

struct MemoryPinDetailSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ustwo.map.preferredStyle") private var mapStylePreference = "standard"
    let pin: MemoryPinItem
    let initialPhotoData: Data?
    let availableMoments: [MomentItem]
    let onPhotoUpdated: (UUID?, Data?) -> Void
    let onPinUpdated: (MemoryPinItem) -> Void
    let onDeleted: () -> Void

    @State private var draft: PinEditDraft
    @State private var route: PinGalleryRoute?
    @State private var returnAfterAdd: PinGalleryRoute?
    @State private var returnAfterProgress: PinGalleryRoute?
    @State private var selectedPhotoId: UUID?
    @State private var displayedData: Data?
    @State private var displayedPhotoId: UUID?
    @State private var isEditing = false
    @State private var editCheckpoint: PinEditDraft?
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var locationQuery = ""
    @State private var locationResults: [MKMapItem] = []
    @State private var locationSearchError: String?
    @State private var locationGeneration = UUID()
    @State private var locationChangedWithoutSelection = false
    @State private var savedVisitDate: Date?
    @State private var pendingCheckpoint: StoredPinDraftCheckpoint?
    @State private var showRestoreCheckpoint = false
    @State private var checkpointWriteTask: Task<Void, Never>?
    @State private var hasJustCommitted = false

    init(pin: MemoryPinItem, initialPhotoData: Data?, availableMoments: [MomentItem], onPhotoUpdated: @escaping (UUID?, Data?) -> Void, onPinUpdated: @escaping (MemoryPinItem) -> Void, onDeleted: @escaping () -> Void) {
        self.pin = pin; self.initialPhotoData = initialPhotoData; self.availableMoments = availableMoments
        self.onPhotoUpdated = onPhotoUpdated; self.onPinUpdated = onPinUpdated; self.onDeleted = onDeleted
        let initialDraft = PinEditDraft(pin: pin)
        _draft = State(initialValue: initialDraft)
        _selectedPhotoId = State(initialValue: initialDraft.photos.first?.id)
        _displayedData = State(initialValue: initialPhotoData)
        _displayedPhotoId = State(initialValue: nil)
        _savedVisitDate = State(initialValue: pin.visitedDate)
    }

    private var currentPhoto: PinDraftPhoto? {
        if let selectedPhotoId, let photo = draft.photos.first(where: { $0.id == selectedPhotoId }) { return photo }
        return draft.photos.first
    }

    private var checkpointKey: String? {
        guard let userId = env.activeUserId, let coupleId = env.couple?.id else { return nil }
        return PinDraftCheckpointStore.key(userId: userId, coupleId: coupleId, pinId: pin.id, isNew: false)
    }

    private var hasUncommittedChanges: Bool {
        draft.pin.title != pin.title || draft.pin.note != pin.note || draft.pin.status != pin.status
            || draft.pin.latitude != pin.latitude || draft.pin.longitude != pin.longitude
            || draft.pin.visitedDate != pin.visitedDate || draft.pin.addressText != pin.addressText
            || draft.selectedMediaIds != pin.orderedPhotoMediaIds
            || draft.photos.contains { photo in pin.mediaKind(for: photo.mediaId ?? UUID()) != photo.mediaKind }
    }

    private var sheetRouteBinding: Binding<PinGalleryRoute?> {
        Binding<PinGalleryRoute?>(
            get: { sheetRouteValue },
            set: { updateSheetRoute($0) }
        )
    }

    private var sheetRouteValue: PinGalleryRoute? {
        guard let route, !route.isViewer else { return nil }
        return route
    }

    private func updateSheetRoute(_ value: PinGalleryRoute?) {
        guard value == nil, let route, !route.isViewer else { return }
        self.route = nil
    }

    private var viewerRouteBinding: Binding<PinGalleryRoute?> {
        Binding<PinGalleryRoute?>(
            get: { viewerRouteValue },
            set: { updateViewerRoute($0) }
        )
    }

    private var viewerRouteValue: PinGalleryRoute? {
        guard let route, route.isViewer else { return nil }
        return route
    }

    private func updateViewerRoute(_ value: PinGalleryRoute?) {
        guard value == nil, let route, route.isViewer else { return }
        self.route = nil
    }

    private var checkpointTaskId: String {
        "\(env.activeUserId?.uuidString ?? "")-\(env.couple?.id.uuidString ?? "")-\(pin.id.uuidString)"
    }

    private func handlePinRevisionChange() {
        guard !isEditing, route == nil || route?.isViewer == true else { return }
        let previouslySelected = selectedPhotoId
        draft = PinEditDraft(pin: pin)
        selectedPhotoId = previouslySelected.flatMap { oldId in draft.photos.first(where: { $0.id == oldId })?.id }
            ?? draft.photos.first?.id
        if draft.photos.isEmpty, route?.isViewer == true { route = nil }
        displayedData = nil
        displayedPhotoId = nil
    }

    private func loadPendingCheckpointIfNeeded() {
        guard let userId = env.activeUserId, let coupleId = env.couple?.id, let checkpointKey,
              let checkpoint = PinDraftCheckpointStore.load(key: checkpointKey, userId: userId, coupleId: coupleId, from: env.secureStore),
              checkpoint.pin.id == pin.id else { return }
        pendingCheckpoint = checkpoint
        showRestoreCheckpoint = true
    }

    private func detailViewerCoverContent(_ active: PinGalleryRoute) -> some View {
        Group {
            if case .viewer(let id) = active {
                MemoryPinPhotoViewer(
                    draft: $draft,
                    photoId: Binding(get: { selectedPhotoId ?? id }, set: { selectedPhotoId = $0 }),
                    canEdit: true
                )
            }
        }
    }

    private var detailMainView: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            detailScrollContent
        }
        .navigationTitle(isEditing ? "Sửa địa điểm" : "Địa điểm kỷ niệm")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { detailToolbarContent }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .usTwoModalChrome()
        .confirmationDialog("Gỡ \(draft.pin.title) khỏi bản đồ?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Gỡ địa điểm", role: .destructive) { Task { await deletePin() } }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Media gốc trong Album và thư viện iPhone vẫn được giữ lại.")
        }
        .sheet(item: sheetRouteBinding) { active in
            detailSheetContent(active)
        }
        .fullScreenCover(item: viewerRouteBinding) { active in
            detailViewerCoverContent(active)
        }
    }

    var body: some View {
        NavigationStack {
            detailMainView
                .task(id: currentPhoto?.id) {
                    if let currentPhoto { await loadPhoto(currentPhoto) }
                }
                .task(id: checkpointTaskId) {
                    loadPendingCheckpointIfNeeded()
                }
                .usTwoOnChange(of: draft.pin) { _, _ in scheduleCheckpointPersistence() }
                .usTwoOnChange(of: draft.photos.map(\.id)) { _, _ in scheduleCheckpointPersistence() }
                .usTwoOnChange(of: draft.selectedMediaIds) { _, _ in scheduleCheckpointPersistence() }
                .usTwoOnChange(of: pin.revision) { _, _ in handlePinRevisionChange() }
                .alert("Có bản nháp chưa lưu", isPresented: $showRestoreCheckpoint) {
                    Button("Khôi phục bản nháp") { restoreCheckpoint() }
                    Button("Bỏ bản nháp", role: .destructive) { clearCheckpoint(); pendingCheckpoint = nil }
                } message: {
                    Text("Bản nháp chỉ lưu trên thiết bị này. Ảnh iPhone chưa tải lên cần được chọn lại; ảnh đã tải lên sẽ được giữ trong bản nháp.")
                }
                .interactiveDismissDisabled(isDeleting)
        }
        .preferredColorScheme(.light)
    }

    private var detailScrollContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                hero
                detailPhotoStrip
                if isEditing {
                    editorFields
                } else {
                    detailFields
                }
                if let deleteError {
                    Text(deleteError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .padding(.horizontal, 16)
                }
                if !isEditing {
                    UsTwoPrimaryButton("Chỉ đường") { openInMaps() }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                }
            }
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var detailPhotoStrip: some View {
        if !draft.photos.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(draft.photos.enumerated()), id: \.element.id) { index, photo in
                        Button {
                            selectedPhotoId = photo.id
                            Task { await loadPhoto(photo) }
                        } label: {
                            PinPhotoThumbnail(photo: photo, size: 64)
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(photo.id == currentPhoto?.id ? UsTwoPaperPalette.wine : .clear, lineWidth: 2))
                                .overlay(alignment: .bottomTrailing) {
                                    if draft.photos.count > 1 {
                                        Text("\(index + 1)/\(draft.photos.count)")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(3)
                                            .background(.black.opacity(0.55), in: Capsule())
                                            .padding(3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(photo.mediaKind == "video" ? "Video" : "Ảnh") \(index + 1) trên \(draft.photos.count)\(index == 0 ? ", media bìa" : "")")
                    }
                    Button { beginAddPhotos(returnTo: isEditing ? nil : .progress) } label: {
                        Image(systemName: "plus")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(width: 64, height: 64)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UsTwoPaperPalette.divider, style: StrokeStyle(lineWidth: 1, dash: [4])))
                    }
                    .disabled(draft.photos.count >= 10)
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ToolbarContentBuilder
    private var detailToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(isEditing ? "Hủy" : "Đóng") {
                if isEditing, let editCheckpoint {
                    draft = editCheckpoint
                    isEditing = false
                    clearCheckpoint()
                } else {
                    dismiss()
                }
            }
            .foregroundStyle(UsTwoPaperPalette.wine)
        }
        ToolbarItem(placement: .confirmationAction) {
            if isEditing {
                Button("Lưu") { returnAfterProgress = nil; route = .progress }
                    .fontWeight(.semibold)
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .disabled(!isDraftValid)
            } else {
                Menu {
                    Button("Thêm ảnh hoặc video", systemImage: "plus") { beginAddPhotos(returnTo: .progress) }
                    Button("Quản lý media", systemImage: "photo.stack") { route = .manage }
                    Button("Sửa địa điểm", systemImage: "pencil") {
                        editCheckpoint = draft
                        isEditing = true
                    }
                    Divider()
                    Button("Gỡ địa điểm", systemImage: "trash", role: .destructive) { showDeleteConfirm = true }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.title3)
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
                .accessibilityLabel("Tùy chọn địa điểm")
            }
        }
    }

    @ViewBuilder
    private func detailSheetContent(_ active: PinGalleryRoute) -> some View {
        switch active {
        case .manage:
            MemoryPinManagePhotosSheet(
                draft: $draft,
                onAdd: { beginAddPhotos(returnTo: .manage) },
                onView: { route = .viewer($0) },
                onSave: { returnAfterProgress = .manage; route = .progress }
            )
        case .add:
            MemoryPinSelectPhotosSheet(
                draft: $draft,
                availableMoments: availableMoments,
                onDone: { route = returnAfterAdd },
                onCancel: { route = returnAfterAdd == .manage ? .manage : nil }
            )
        case .progress:
            MemoryPinSaveProgressSheet(
                draft: $draft,
                onSaved: { saved in
                    hasJustCommitted = true
                    draft.accept(saved)
                    isEditing = false
                    clearCheckpoint()
                    onPinUpdated(saved)
                    onPhotoUpdated(saved.mediaId, draft.photos.first?.previewData)
                    route = nil
                },
                onCancel: { route = returnAfterProgress; returnAfterProgress = nil },
                onAccessLost: { dismiss() }
            )
        case .viewer:
            EmptyView()
        }
    }

    private var hero: some View {
        Button {
            guard let photo = currentPhoto else { beginAddPhotos(returnTo: .progress); return }
            selectedPhotoId = photo.id
            route = .viewer(photo.id)
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let data = displayedData ?? currentPhoto?.previewData ?? currentPhoto?.mediaId.flatMap({ env.mediaThumbnailCache[$0] ?? env.mediaCache[$0] }), let image = UIImage(data: data) {
                    GeometryReader { geometry in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    }
                    .frame(height: 268)
                } else {
                    RoundedRectangle(cornerRadius: 16).fill(UsTwoPaperPalette.controlSurface)
                        .frame(maxWidth: .infinity).frame(height: draft.photos.isEmpty ? 150 : 268)
                        .overlay {
                            if draft.photos.isEmpty { VStack(spacing: 8) { Image(systemName: "photo.badge.plus").font(.title2); Text("Thêm ảnh hoặc video kỷ niệm") }.foregroundStyle(UsTwoPaperPalette.wine) }
                            else { ProgressView().tint(UsTwoPaperPalette.wine) }
                        }
                }
                if !draft.photos.isEmpty {
                    Text(draft.photos.count > 1 ? "\((currentPhoto.flatMap { selected in draft.photos.firstIndex(where: { $0.id == selected.id }) } ?? 0) + 1)/\(draft.photos.count)" : (currentPhoto?.mediaKind == "video" ? "Video bìa" : "Ảnh bìa"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.black.opacity(0.52), in: Capsule()).padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var detailFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Text(draft.pin.title).font(UsTwoTheme.editorialTitle(28)).foregroundStyle(UsTwoPaperPalette.wine)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(draft.pin.status == "visited" ? "Đã đến" : "Muốn đi")
                    .font(.caption.weight(.semibold)).foregroundStyle(draft.pin.status == "visited" ? UsTwoTheme.sage : UsTwoTheme.honey)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(UsTwoPaperPalette.controlSurface, in: Capsule())
            }
            if let date = draft.pin.visitedDate, draft.pin.status == "visited" {
                Label(date.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(UsTwoPaperPalette.secondary)
            }
            if let note = draft.pin.note, !note.isEmpty {
                Text(note).font(.body).foregroundStyle(UsTwoPaperPalette.ink).fixedSize(horizontal: false, vertical: true)
            }
            if let address = draft.pin.addressText, !address.isEmpty {
                Label(address, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(UsTwoPaperPalette.secondary)
            }
            VietnamMemoryPinsWebMapView(
                googleMapsApiKey: env.googleMapsApiKey,
                pins: [VietnamMemoryPinsWebMapView.MemoryPinPayload(
                    id: draft.pin.id,
                    lat: draft.pin.latitude,
                    lng: draft.pin.longitude,
                    title: draft.pin.title,
                    status: draft.pin.status,
                    photoBase64: nil
                )],
                isSatellite: mapStylePreference == "satellite"
            )
            .frame(height: 160)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(String(format: "%.5f, %.5f", draft.pin.latitude, draft.pin.longitude))
                .font(.caption2.monospacedDigit()).foregroundStyle(UsTwoPaperPalette.secondary)
        }.padding(.horizontal, 16)
    }

    private var editorFields: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tên địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
                TextField("Tên địa điểm", text: $draft.pin.title)
                    .font(.body)
                    .usTwoInputField()
                Text("\(draft.pin.title.trimmingCharacters(in: .whitespacesAndNewlines).count)/100")
                    .font(.caption2).foregroundStyle(UsTwoPaperPalette.secondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
            UsTwoSegmentedControl(
                selection: $draft.pin.status,
                options: [
                    UsTwoSegmentedOption("visited", title: "Đã đến"),
                    UsTwoSegmentedOption("planned", title: "Muốn đi")
                ]
            )
            .usTwoOnChange(of: draft.pin.status) { old, new in
                if new == "planned" { savedVisitDate = draft.pin.visitedDate ?? savedVisitDate; draft.pin.visitedDate = nil }
                else if old == "planned" && draft.pin.visitedDate == nil { draft.pin.visitedDate = savedVisitDate ?? env.clock.now }
            }
            if draft.pin.status == "visited" {
                DatePicker("Ngày đến", selection: Binding(get: { draft.pin.visitedDate ?? env.clock.now }, set: { draft.pin.visitedDate = $0 }), in: ...env.clock.now, displayedComponents: .date)
                    .font(.body)
                    .tint(UsTwoPaperPalette.wine)
                    .usTwoInputField()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Ghi chú").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
                TextField("Thêm vài dòng kỷ niệm", text: Binding(get: { draft.pin.note ?? "" }, set: { draft.pin.note = $0.isEmpty ? nil : String($0.prefix(500)) }), axis: .vertical)
                    .font(.body)
                    .lineLimit(3...6)
                    .usTwoInputField(minHeight: 88)
                Text("Tối đa 500 ký tự").font(.caption2).foregroundStyle(UsTwoPaperPalette.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Vị trí").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
                HStack(spacing: 8) {
                    TextField(draft.pin.addressText ?? "Tìm địa chỉ", text: $locationQuery)
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .usTwoOnChange(of: locationQuery) { _, value in
                            locationGeneration = UUID()
                            locationResults = []
                            locationSearchError = nil
                            if !value.isEmpty && value != draft.pin.addressText { locationChangedWithoutSelection = true }
                            if value.isEmpty { locationChangedWithoutSelection = false }
                        }
                    if draft.pin.addressText != nil || !locationQuery.isEmpty {
                        Button("Xóa địa chỉ", systemImage: "xmark.circle.fill") {
                            draft.pin.addressText = nil
                            locationQuery = ""
                            locationChangedWithoutSelection = false
                            locationResults = []
                        }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    }
                }
                .usTwoInputField()
                ForEach(locationResults, id: \.self) { item in
                    Button {
                        locationGeneration = UUID()
                        draft.pin.latitude = item.placemark.coordinate.latitude
                        draft.pin.longitude = item.placemark.coordinate.longitude
                        draft.pin.addressText = item.name ?? item.placemark.title
                        draft.locationWasSelected = true
                        locationQuery = draft.pin.addressText ?? ""
                        locationChangedWithoutSelection = false
                        locationResults = []
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "Địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
                            if let title = item.placemark.title { Text(title).font(.caption).foregroundStyle(UsTwoPaperPalette.secondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }.buttonStyle(.plain)
                }
                if let locationSearchError { Text(locationSearchError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger) }
                let ownFix = env.locationService.lastOwnFix
                if let fix = ownFix?.coordinate, LocationPrivacyService.isOwnFixFresh(ownFix, now: env.clock.now) {
                    Button("Dùng vị trí hiện tại") {
                        draft.pin.latitude = fix.latitude; draft.pin.longitude = fix.longitude
                        draft.locationWasSelected = true
                        draft.pin.addressText = "Vị trí hiện tại của bạn"; locationQuery = ""
                        locationChangedWithoutSelection = false
                        locationResults = []; locationSearchError = nil
                    }.font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine).frame(minHeight: 44)
                } else if env.locationService.authorizationStatus == .denied || env.locationService.authorizationStatus == .restricted {
                    Text("Vị trí hiện tại bị tắt. Bạn vẫn có thể tìm và chọn địa chỉ.")
                        .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
                } else {
                    Button(env.locationService.authorizationStatus == .notDetermined ? "Yêu cầu quyền vị trí hiện tại" : "Cập nhật vị trí hiện tại") {
                        if env.locationService.authorizationStatus == .notDetermined {
                            env.locationService.requestWhenInUsePermission()
                        } else {
                            env.locationService.requestLocationRefresh()
                        }
                    }
                        .font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine).frame(minHeight: 44)
                }
                Text(String(format: "%.5f, %.5f", draft.pin.latitude, draft.pin.longitude)).font(.caption2.monospacedDigit()).foregroundStyle(UsTwoPaperPalette.secondary)
            }
        }.padding(.horizontal, 16)
            .task(id: locationQuery) { await searchLocation(locationQuery) }
    }

    private var isDraftValid: Bool {
        let title = draft.pin.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...100).contains(title.count) && (draft.pin.note?.count ?? 0) <= 500
            && (draft.pin.addressText?.count ?? 0) <= 300
            && draft.pin.latitude.isFinite && (-90...90).contains(draft.pin.latitude)
            && draft.pin.longitude.isFinite && (-180...180).contains(draft.pin.longitude)
            && !isDeleting && !locationChangedWithoutSelection
    }

    private func beginAddPhotos(returnTo: PinGalleryRoute?) {
        self.returnAfterAdd = returnTo
        route = .add
    }

    @MainActor private func loadPhoto(_ photo: PinDraftPhoto) async {
        guard let mediaId = photo.mediaId, displayedPhotoId != photo.id else { return }
        displayedData = nil
        displayedPhotoId = photo.id
        do {
            let data = try await env.gateway.fetchMediaThumbnailData(mediaId: mediaId)
            guard currentPhoto?.id == photo.id else { return }
            displayedData = data
        } catch { displayedData = photo.previewData }
    }

    @MainActor private func searchLocation(_ query: String) async {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { locationResults = []; return }
        let requestId = UUID(); locationGeneration = requestId
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        guard locationGeneration == requestId, query == locationQuery else { return }
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = query
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard locationGeneration == requestId, query == locationQuery else { return }
            locationResults = Array(response.mapItems.prefix(5))
            locationSearchError = locationResults.isEmpty ? "Không tìm thấy địa chỉ phù hợp." : nil
        } catch {
            guard locationGeneration == requestId else { return }
            locationSearchError = "Không tìm được địa chỉ lúc này. Tọa độ hiện tại vẫn được giữ."
        }
    }

    @MainActor private func deletePin() async {
        guard !isDeleting else { return }
        isDeleting = true; deleteError = nil
        defer { isDeleting = false }
        do {
            try await env.gateway.deleteMemoryPin(id: draft.pin.id, expectedRevision: draft.baseRevision ?? 0)
            clearCheckpoint()
            onDeleted(); UsTwoHaptics.success(); dismiss()
        } catch {
            deleteError = error.localizedDescription.contains("MEMORY_PIN_CONFLICT")
                ? "Địa điểm vừa thay đổi trên thiết bị kia. Tải lại rồi xác nhận gỡ lần nữa."
                : "Chưa gỡ được địa điểm: \(error.localizedDescription)"
        }
    }

    private func scheduleCheckpointPersistence() {
        checkpointWriteTask?.cancel()
        checkpointWriteTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !hasJustCommitted,
                  let userId = env.activeUserId, let coupleId = env.couple?.id, let checkpointKey else { return }
            if hasUncommittedChanges {
                PinDraftCheckpointStore.save(draft, userId: userId, coupleId: coupleId, key: checkpointKey, to: env.secureStore)
            } else {
                PinDraftCheckpointStore.delete(key: checkpointKey, from: env.secureStore)
            }
        }
    }

    private func restoreCheckpoint() {
        guard let pendingCheckpoint else { return }
        draft = pendingCheckpoint.makeDraft()
        selectedPhotoId = draft.photos.first?.id
        savedVisitDate = draft.pin.visitedDate
        locationQuery = draft.pin.addressText ?? ""
        isEditing = true
        editCheckpoint = PinEditDraft(pin: pin)
    }

    private func clearCheckpoint() {
        checkpointWriteTask?.cancel()
        if let checkpointKey { PinDraftCheckpointStore.delete(key: checkpointKey, from: env.secureStore) }
    }

    private func openInMaps() {
        let lat = draft.pin.latitude, lng = draft.pin.longitude
        if let appURL = URL(string: "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=driving"), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)&travelmode=driving") {
            UIApplication.shared.open(url)
        }
    }
}

struct MemoryPinPickerSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    let availableMoments: [MomentItem]
    let onSaved: (MemoryPinItem, Data?) -> Void

    @State private var draft: PinEditDraft
    @State private var route: PinGalleryRoute?
    @State private var returnAfterAdd: PinGalleryRoute?
    @State private var selectedCoordinate: CLLocationCoordinate2D?
    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var discardConfirmation = false
    @State private var locationChangedWithoutSelection = false
    @State private var savedVisitDate: Date?
    @State private var pendingCheckpoint: StoredPinDraftCheckpoint?
    @State private var showRestoreCheckpoint = false
    @State private var checkpointWriteTask: Task<Void, Never>?
    @State private var hasJustCommitted = false

    init(availableMoments: [MomentItem], onSaved: @escaping (MemoryPinItem, Data?) -> Void) {
        self.availableMoments = availableMoments; self.onSaved = onSaved
        let today = Date()
        let initial = PinEditDraft(pin: MemoryPinItem(
            id: UUID(), title: "", note: nil, status: "visited", latitude: 0, longitude: 0,
            visitedDate: today, photoMediaIds: [], revision: nil
        ), isNew: true)
        _draft = State(initialValue: initial)
        _savedVisitDate = State(initialValue: today)
    }

    private var hasChanges: Bool {
        !draft.pin.title.isEmpty || !(draft.pin.note ?? "").isEmpty || selectedCoordinate != nil || !draft.photos.isEmpty
    }
    private var canSave: Bool {
        let title = draft.pin.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(title.count), let coordinate = selectedCoordinate else { return false }
        return !locationChangedWithoutSelection && coordinate.latitude.isFinite && (-90...90).contains(coordinate.latitude)
            && coordinate.longitude.isFinite && (-180...180).contains(coordinate.longitude)
            && (draft.pin.addressText?.count ?? 0) <= 300
    }

    private var checkpointKey: String? {
        guard let userId = env.activeUserId, let coupleId = env.couple?.id else { return nil }
        return PinDraftCheckpointStore.key(userId: userId, coupleId: coupleId, pinId: nil, isNew: true)
    }

    var body: some View {
        NavigationStack {
            addPinScrollContent
                .navigationTitle("Thêm địa điểm")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { addPinToolbar }
                .usTwoKeyboardDismissToolbar(label: "Ẩn")
                .usTwoModalChrome()
                .confirmationDialog("Bỏ thay đổi?", isPresented: $discardConfirmation, titleVisibility: .visible) {
                    Button("Tiếp tục sửa", role: .cancel) {}
                    Button("Bỏ thay đổi", role: .destructive) { clearCheckpoint(); dismiss() }
                }
                .sheet(item: Binding(get: { route.flatMap { $0.isViewer ? nil : $0 } }, set: { if $0 == nil && route?.isViewer == false { route = nil } })) { active in
                    addPinSheetContent(active)
                }
                .fullScreenCover(item: Binding(get: { route.flatMap { $0.isViewer ? $0 : nil } }, set: { if $0 == nil && route?.isViewer == true { route = nil } })) { active in
                    if case .viewer(let id) = active { MemoryPinPhotoViewer(draft: $draft, photoId: Binding(get: { id }, set: { route = .viewer($0) }), canEdit: true) }
                }
                .task(id: searchQuery) { await searchPlaces(searchQuery) }
                .task(id: "\(env.activeUserId?.uuidString ?? "")-\(env.couple?.id.uuidString ?? "")") {
                    guard let userId = env.activeUserId, let coupleId = env.couple?.id, let checkpointKey,
                          let checkpoint = PinDraftCheckpointStore.load(key: checkpointKey, userId: userId, coupleId: coupleId, from: env.secureStore),
                          checkpoint.isNew else { return }
                    pendingCheckpoint = checkpoint
                    showRestoreCheckpoint = true
                }
                .usTwoOnChange(of: draft.pin) { _, _ in scheduleCheckpointPersistence() }
                .usTwoOnChange(of: draft.photos.map(\.id)) { _, _ in scheduleCheckpointPersistence() }
                .usTwoOnChange(of: draft.selectedMediaIds) { _, _ in scheduleCheckpointPersistence() }
                .alert("Có bản nháp địa điểm", isPresented: $showRestoreCheckpoint) {
                    Button("Khôi phục bản nháp") { restoreCheckpoint() }
                    Button("Bỏ bản nháp", role: .destructive) { clearCheckpoint(); pendingCheckpoint = nil }
                } message: {
                    Text("Bản nháp lưu trên thiết bị này. Ảnh iPhone chưa tải lên cần được chọn lại; ảnh đã tải lên vẫn được giữ.")
                }
                .interactiveDismissDisabled(hasChanges)
        }
        .preferredColorScheme(.light)
    }

    private var addPinScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                addPinPhotoSection
                addPinFormSection
                locationFields
            }
            .padding(16)
            .padding(.bottom, 10)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private var addPinPhotoSection: some View {
        if let cover = draft.photos.first {
            Button { route = .viewer(cover.id) } label: {
                ZStack(alignment: .bottomLeading) {
                    GeometryReader { geometry in
                        PinPhotoThumbnail(
                            photo: cover,
                            size: 142,
                            width: geometry.size.width,
                            height: geometry.size.height
                        )
                    }
                    .frame(height: 188)
                    Text("Ảnh bìa").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(9)
                        .background(.black.opacity(0.5), in: Capsule()).padding(10)
                }.clipShape(RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain)
        } else {
            Button { route = .add } label: {
                VStack(spacing: 7) { Image(systemName: "photo.badge.plus").font(.title2); Text("Thêm ảnh · Có thể thêm sau") }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine)
                    .frame(maxWidth: .infinity, minHeight: 126).background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        if !draft.photos.isEmpty {
            HStack {
                Text("\(draft.photos.count)/10 ảnh").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Quản lý ảnh") { route = .manage }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Array(draft.photos.enumerated()), id: \.element.id) { index, photo in
                        Button { route = .viewer(photo.id) } label: {
                            PinPhotoThumbnail(photo: photo, size: 62)
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(index == 0 ? UsTwoPaperPalette.wine : .clear, lineWidth: 2))
                        }.buttonStyle(.plain)
                    }
                    Button { route = .add } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(width: 62, height: 62)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UsTwoPaperPalette.divider, style: StrokeStyle(lineWidth: 1, dash: [4])))
                    }
                    .disabled(draft.photos.count >= 10)
                }
            }
        }
    }

    @ViewBuilder
    private var addPinFormSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Tên địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
            TextField("Ví dụ: Hồ Tây", text: $draft.pin.title)
                .font(.body)
                .textInputAutocapitalization(.words)
                .usTwoInputField()
            Text("\(draft.pin.title.trimmingCharacters(in: .whitespacesAndNewlines).count)/100")
                .font(.caption2).foregroundStyle(UsTwoPaperPalette.secondary).frame(maxWidth: .infinity, alignment: .trailing)
        }
        UsTwoSegmentedControl(
            selection: $draft.pin.status,
            options: [
                UsTwoSegmentedOption("visited", title: "Đã đến"),
                UsTwoSegmentedOption("planned", title: "Muốn đi")
            ]
        )
        .usTwoOnChange(of: draft.pin.status) { old, status in
            if status == "planned" {
                savedVisitDate = draft.pin.visitedDate ?? savedVisitDate
                draft.pin.visitedDate = nil
            } else if old == "planned" && draft.pin.visitedDate == nil {
                draft.pin.visitedDate = savedVisitDate ?? env.clock.now
            }
        }
        if draft.pin.status == "visited" {
            DatePicker(
                "Ngày đến",
                selection: Binding(get: { draft.pin.visitedDate ?? env.clock.now }, set: { draft.pin.visitedDate = $0 }),
                in: ...env.clock.now,
                displayedComponents: .date
            )
            .font(.body)
            .tint(UsTwoPaperPalette.wine)
            .usTwoInputField()
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Ghi chú").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
            TextField(
                "Một kỷ niệm nhỏ…",
                text: Binding(get: { draft.pin.note ?? "" }, set: { draft.pin.note = $0.isEmpty ? nil : String($0.prefix(500)) }),
                axis: .vertical
            )
            .font(.body)
            .lineLimit(3...5)
            .usTwoInputField(minHeight: 88)
        }
    }

    @ToolbarContentBuilder
    private var addPinToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Hủy") {
                if hasChanges { discardConfirmation = true } else { clearCheckpoint(); dismiss() }
            }
            .foregroundStyle(UsTwoPaperPalette.wine)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Lưu") { route = .progress }
                .fontWeight(.semibold)
                .foregroundStyle(UsTwoPaperPalette.wine)
                .disabled(!canSave)
        }
    }

    @ViewBuilder
    private func addPinSheetContent(_ active: PinGalleryRoute) -> some View {
        switch active {
        case .manage:
            MemoryPinManagePhotosSheet(draft: $draft, onAdd: { returnAfterAdd = .manage; route = .add }, onView: { route = .viewer($0) }, onSave: { route = .progress })
        case .add:
            MemoryPinSelectPhotosSheet(
                draft: $draft,
                availableMoments: availableMoments,
                onDone: { route = returnAfterAdd; returnAfterAdd = nil },
                onCancel: { route = returnAfterAdd; returnAfterAdd = nil }
            )
        case .progress:
            MemoryPinSaveProgressSheet(
                draft: $draft,
                onSaved: { saved in
                    hasJustCommitted = true
                    clearCheckpoint()
                    onSaved(saved, draft.photos.first?.previewData)
                    dismiss()
                },
                onCancel: { route = nil },
                onAccessLost: { dismiss() }
            )
        case .viewer:
            EmptyView()
        }
    }

    private var locationFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Vị trí").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
            HStack {
                TextField("Tìm quán, đường, khu vực…", text: $searchQuery)
                    .font(.body)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .usTwoOnChange(of: searchQuery) { _, value in
                        if !value.isEmpty && value != draft.pin.addressText { locationChangedWithoutSelection = true }
                        if value.isEmpty { locationChangedWithoutSelection = false }
                    }
                if isSearching { ProgressView().controlSize(.small) }
                else if !searchQuery.isEmpty { Button { searchQuery = ""; searchResults = [] } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(UsTwoPaperPalette.secondary) } }
            }
            .usTwoInputField()
            if let searchError { Text(searchError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger) }
            ForEach(searchResults, id: \.self) { item in
                Button {
                    let c = item.placemark.coordinate
                    guard c.latitude.isFinite, c.longitude.isFinite else { return }
                    selectedCoordinate = c; draft.locationWasSelected = true; draft.pin.latitude = c.latitude; draft.pin.longitude = c.longitude
                    draft.pin.addressText = item.name ?? item.placemark.title
                    locationChangedWithoutSelection = false
                    if draft.pin.title.isEmpty { draft.pin.title = item.name ?? "" }
                    searchResults = []; searchQuery = draft.pin.addressText ?? ""
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name ?? "Địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoPaperPalette.ink)
                        if let address = item.placemark.title { Text(address).font(.caption).foregroundStyle(UsTwoPaperPalette.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                }.buttonStyle(.plain)
            }
            if let coordinate = selectedCoordinate {
                Text(draft.pin.addressText ?? "Đã chọn tọa độ").font(.subheadline.weight(.medium))
                Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)).font(.caption2.monospacedDigit()).foregroundStyle(UsTwoPaperPalette.secondary)
                if #available(iOS 17.0, *) {
                    Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)))) {
                        Marker(draft.pin.title.isEmpty ? "Địa điểm đã chọn" : draft.pin.title, coordinate: coordinate).tint(UsTwoPaperPalette.wine)
                    }.frame(height: 132).clipShape(RoundedRectangle(cornerRadius: 12)).allowsHitTesting(false)
                } else {
                    Map(
                        coordinateRegion: .constant(MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))),
                        interactionModes: [],
                        annotationItems: [MemoryPinPreviewMarker(coordinate: coordinate)]
                    ) { marker in
                        MapMarker(coordinate: marker.coordinate, tint: UsTwoPaperPalette.wine)
                    }
                    .frame(height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)
                }
            } else {
                Text("Chọn một kết quả tìm kiếm hoặc dùng tọa độ hiện tại.").font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
            }
            let ownFix = env.locationService.lastOwnFix
            if let coordinate = ownFix?.coordinate,
               LocationPrivacyService.isOwnFixFresh(ownFix, now: env.clock.now) {
                Button("Dùng vị trí hiện tại") {
                    selectedCoordinate = coordinate; draft.locationWasSelected = true; draft.pin.latitude = coordinate.latitude; draft.pin.longitude = coordinate.longitude
                    draft.pin.addressText = "Vị trí hiện tại của bạn"; searchQuery = ""; searchResults = []; locationChangedWithoutSelection = false
                }.font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine).frame(minHeight: 44)
            } else if env.locationService.authorizationStatus == .denied || env.locationService.authorizationStatus == .restricted {
                Text("Vị trí hiện tại bị tắt. Hãy chọn một kết quả tìm kiếm trên bản đồ.")
                    .font(.caption).foregroundStyle(UsTwoPaperPalette.secondary)
            } else {
                Button(env.locationService.authorizationStatus == .notDetermined ? "Bật vị trí để chọn nhanh" : "Cập nhật vị trí hiện tại") {
                    if env.locationService.authorizationStatus == .notDetermined {
                        env.locationService.requestWhenInUsePermission()
                    } else {
                        env.locationService.requestLocationRefresh()
                    }
                }
                    .font(.caption.weight(.semibold)).foregroundStyle(UsTwoPaperPalette.wine).frame(minHeight: 44)
            }
        }
    }

    @MainActor private func searchPlaces(_ query: String) async {
        let requestId = UUID()
        locationSearchGeneration = requestId
        searchResults = []; searchError = nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { isSearching = false; return }
        isSearching = true
        defer { isSearching = false }
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        guard locationSearchGeneration == requestId, query == searchQuery else { return }
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = trimmed
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard locationSearchGeneration == requestId, query == searchQuery else { return }
            searchResults = Array(response.mapItems.prefix(6))
            if searchResults.isEmpty { searchError = "Không tìm thấy địa điểm phù hợp." }
        } catch {
            guard locationSearchGeneration == requestId, query == searchQuery else { return }
            searchError = "Không tìm được lúc này. Bạn vẫn có thể chọn vị trí hiện tại."
        }
    }

    @State private var locationSearchGeneration = UUID()

    private func scheduleCheckpointPersistence() {
        checkpointWriteTask?.cancel()
        checkpointWriteTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !hasJustCommitted,
                  let userId = env.activeUserId, let coupleId = env.couple?.id, let checkpointKey else { return }
            PinDraftCheckpointStore.save(draft, locationWasSelected: selectedCoordinate != nil,
                                         userId: userId, coupleId: coupleId, key: checkpointKey, to: env.secureStore)
        }
    }

    private func restoreCheckpoint() {
        guard let pendingCheckpoint else { return }
        draft = pendingCheckpoint.makeDraft()
        if draft.locationWasSelected {
            selectedCoordinate = CLLocationCoordinate2D(latitude: draft.pin.latitude, longitude: draft.pin.longitude)
        } else {
            selectedCoordinate = nil
        }
        savedVisitDate = draft.pin.visitedDate
        searchQuery = draft.pin.addressText ?? ""
        locationChangedWithoutSelection = false
    }

    private func clearCheckpoint() {
        checkpointWriteTask?.cancel()
        if let checkpointKey { PinDraftCheckpointStore.delete(key: checkpointKey, from: env.secureStore) }
    }
}

private struct MemoryPinPreviewMarker: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
}
