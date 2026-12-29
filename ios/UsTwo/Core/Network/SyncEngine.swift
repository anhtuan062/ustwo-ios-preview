import Foundation
import Network
import Observation
import SwiftData

public enum OutboxDeliveryOutcome: Equatable, Sendable {
    case confirmed
    case queuedOffline
    case failed(String)
}

enum OutboxQueueSelection {
    static func select(_ items: [OutboxItem], clientId: String?) -> [OutboxItem] {
        guard let clientId else { return items }
        return items.filter { $0.clientId == clientId }
    }
}

enum OutboxMessagePayloadPolicy {
    static func isValid(kind: String, hasLocalMedia: Bool, stickerKey: String?, isOneTime: Bool) -> Bool {
        switch kind {
        case "sticker":
            return !hasLocalMedia && !isOneTime && stickerKey.map { ChatStickerCatalog.sticker(forKey: $0) != nil } == true
        case "voice":
            return hasLocalMedia && !isOneTime && stickerKey == nil
        case "photo":
            return hasLocalMedia && stickerKey == nil
        case "video":
            return hasLocalMedia && !isOneTime && stickerKey == nil
        default:
            return false
        }
    }
}

/// Durable offline queue & cursor backfill coordinator (T03 / AC07 / AC10 / B04 / U15).
/// - Supports both SwiftData persistence AND in-memory fallback (for Preview/tests without SwiftData container).
/// - Tracks exact `clientId` outcomes so UI distinguishes confirmed vs queuedOffline vs failed (never false success).
/// - Filters queue strictly by `activeSenderId` so role A's outbox NEVER dispatches under role B's session.
@MainActor
@Observable
public final class SyncEngine {
    public private(set) var isOnline: Bool = true
    public private(set) var isSyncing: Bool = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var pendingOutboxCount: Int = 0
    public private(set) var pendingRevocationCount: Int = 0
    public private(set) var lastSyncError: String?
    public private(set) var itemOutcomes: [String: OutboxDeliveryOutcome] = [:]
    public var onLocationRevocationSynced: ((UUID, Int64) -> Void)?

    private let gateway: BackendGatewayProtocol
    private let mediaStore: ProtectedMediaStore
    private let clock: ClockProtocol
    private let modelContext: ModelContext?
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.ustwo.network.monitor")

    // In-memory fallback queue when modelContext is nil (e.g., Preview or unit test host)
    private var memoryItems: [OutboxItem] = []
    private var memoryRevocations: [PendingLocationRevocation] = []
    private var pendingFollowUpFlush = false
    private var pendingFollowUpSenderId: UUID?
    private var activeSenderIdForReconnect: UUID?
    private var locationRevocationRetryTask: Task<Void, Never>?
    private var locationRevocationRetryDelay: TimeInterval = 5

    public init(
        gateway: BackendGatewayProtocol,
        mediaStore: ProtectedMediaStore,
        clock: ClockProtocol = SystemClock(),
        modelContext: ModelContext? = nil
    ) {
        self.gateway = gateway
        self.mediaStore = mediaStore
        self.clock = clock
        self.modelContext = modelContext
        resetInterruptedSendingItems()
        startPathMonitoring()
    }

    /// Recovers any outbox items left in "sending" state if the app was killed mid-upload.
    private func resetInterruptedSendingItems() {
        let items = fetchOutboxItems()
        var touched = false
        for item in items where item.state == "sending" {
            item.state = "pending"
            touched = true
        }
        if touched { saveContext() }
        refreshCounts()
    }

    public func setSimulatedOnline(_ online: Bool) {
        self.isOnline = online
    }

    public func updateActiveSenderForReconnect(_ senderId: UUID?) {
        activeSenderIdForReconnect = senderId
    }

    public func pendingLocationRevocation(for coupleId: UUID) -> (minGrantVersion: Int64, revertToPrevious: Bool)? {
        guard let revocation = fetchRevocations()
            .filter({ $0.coupleId == coupleId })
            .max(by: { $0.minGrantVersion < $1.minGrantVersion }) else { return nil }
        return (revocation.minGrantVersion, revocation.revertToPrevious)
    }

    private func startPathMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            let reachable = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let transitionedOnline = !self.isOnline && reachable
                self.isOnline = reachable
                if transitionedOnline, let senderId = self.activeSenderIdForReconnect {
                    await self.flushAllPending(activeSenderId: senderId)
                }
            }
        }
        monitor.start(queue: monitorQueue)
    }

    public func enqueueMessage(
        coupleId: UUID,
        senderId: UUID,
        kind: String,
        body: String?,
        localMediaFilename: String? = nil,
        replyTo: UUID? = nil,
        stickerKey: String? = nil,
        isOneTime: Bool = false,
        disappearSeconds: Int? = nil,
        scheduledFor: Date? = nil,
        existingClientId: String? = nil
    ) -> OutboxItem {
        let cid = existingClientId ?? "msg-\(UUID().uuidString.lowercased())"
        if let existing = fetchOutboxItems().first(where: { $0.clientId == cid }) {
            return existing
        }
        let item = OutboxItem(
            clientId: cid,
            coupleId: coupleId,
            senderId: senderId,
            itemKind: "message",
            messageKind: kind,
            body: body,
            localMediaFilename: localMediaFilename,
            replyToMessageId: replyTo,
            stickerKey: stickerKey,
            isOneTime: isOneTime,
            disappearAfterSeconds: disappearSeconds,
            scheduledFor: scheduledFor,
            state: "pending",
            createdAt: clock.now
        )
        insertOutbox(item)
        itemOutcomes[cid] = .queuedOffline
        return item
    }

    /// Chat sticker, voice and picked-media sends use this checked path so UI state is not cleared until SwiftData has saved.
    @discardableResult
    public func enqueueMessageDurably(
        coupleId: UUID,
        senderId: UUID,
        kind: String,
        body: String?,
        localMediaFilename: String? = nil,
        replyTo: UUID? = nil,
        stickerKey: String? = nil,
        isOneTime: Bool = false,
        existingClientId: String? = nil
    ) throws -> OutboxItem {
        guard OutboxMessagePayloadPolicy.isValid(
            kind: kind,
            hasLocalMedia: localMediaFilename != nil,
            stickerKey: stickerKey,
            isOneTime: isOneTime
        ) else {
            throw BackendError.serverError("Nội dung media hoặc chế độ riêng tư không hợp lệ.")
        }
        let clientId = existingClientId ?? "msg-\(UUID().uuidString.lowercased())"
        if let existing = fetchOutboxItems().first(where: { $0.clientId == clientId }) {
            guard existing.itemKind == "message",
                  existing.messageKind == kind,
                  existing.coupleId == coupleId,
                  existing.senderId == senderId,
                  existing.replyToMessageId == replyTo,
                  existing.stickerKey == stickerKey,
                  existing.isOneTime == isOneTime,
                  existing.body == body,
                  existing.localMediaFilename == localMediaFilename else {
                throw BackendError.serverError("Mã tin nhắn đã thuộc một nội dung khác.")
            }
            return existing
        }

        let item = OutboxItem(
            clientId: clientId,
            coupleId: coupleId,
            senderId: senderId,
            itemKind: "message",
            messageKind: kind,
            body: body,
            localMediaFilename: localMediaFilename,
            replyToMessageId: replyTo,
            stickerKey: stickerKey,
            isOneTime: isOneTime,
            state: "pending",
            createdAt: clock.now
        )
        try insertOutboxDurably(item)
        itemOutcomes[clientId] = .queuedOffline
        return item
    }

    public func enqueueMoment(
        coupleId: UUID,
        senderId: UUID,
        localMediaFilename: String,
        caption: String?,
        allowWidget: Bool,
        existingClientId: String? = nil
    ) -> OutboxItem {
        var cid = existingClientId ?? "mom-\(UUID().uuidString.lowercased())"
        if let existing = fetchOutboxItems().first(where: { $0.clientId == cid }) {
            guard existing.itemKind == "moment",
                  existing.coupleId == coupleId,
                  existing.senderId == senderId else {
                cid = "mom-\(UUID().uuidString.lowercased())"
                return enqueueMoment(
                    coupleId: coupleId,
                    senderId: senderId,
                    localMediaFilename: localMediaFilename,
                    caption: caption,
                    allowWidget: allowWidget,
                    existingClientId: cid
                )
            }

            existing.body = caption
            existing.allowWidget = allowWidget
            if existing.uploadedMediaId == nil {
                if let previousFilename = existing.localMediaFilename, previousFilename != localMediaFilename {
                    mediaStore.remove(filename: previousFilename)
                }
                existing.localMediaFilename = localMediaFilename
            } else {
                mediaStore.remove(filename: localMediaFilename)
            }
            existing.state = "pending"
            existing.lastError = nil
            saveContext()
            itemOutcomes[cid] = .queuedOffline
            refreshCounts()
            return existing
        }
        let item = OutboxItem(
            clientId: cid,
            coupleId: coupleId,
            senderId: senderId,
            itemKind: "moment",
            messageKind: "moment",
            body: caption,
            localMediaFilename: localMediaFilename,
            allowWidget: allowWidget,
            state: "pending",
            createdAt: clock.now
        )
        insertOutbox(item)
        itemOutcomes[cid] = .queuedOffline
        return item
    }

    public func enqueueLocationRevocation(coupleId: UUID, minGrantVersion: Int64, revertToPrevious: Bool = false) {
        let rev = PendingLocationRevocation(
            coupleId: coupleId,
            minGrantVersion: minGrantVersion,
            revertToPrevious: revertToPrevious,
            createdAt: clock.now
        )
        if let ctx = modelContext {
            ctx.insert(rev)
            try? ctx.save()
        } else {
            memoryRevocations.append(rev)
        }
        refreshCounts()
    }

    public func outcome(for clientId: String) -> OutboxDeliveryOutcome? {
        itemOutcomes[clientId]
    }

    public func flushItem(clientId: String, activeSenderId: UUID? = nil) async -> OutboxDeliveryOutcome {
        // A retry is scoped to its client ID. It waits for the current pass, then sends only that item.
        var waits = 0
        while isSyncing && waits < 60 {
            try? await Task.sleep(for: .milliseconds(100))
            waits += 1
        }
        guard !isSyncing else { return itemOutcomes[clientId] ?? .queuedOffline }
        await flushPendingItems(activeSenderId: activeSenderId, onlyClientId: clientId)
        // A missing outcome is never proof of server confirmation. The queue can still
        // be waiting behind another flush or a persistence failure.
        return itemOutcomes[clientId] ?? .queuedOffline
    }

    public func flushAllPending(activeSenderId: UUID? = nil) async {
        let senderId = activeSenderId ?? activeSenderIdForReconnect
        await flushPendingItems(activeSenderId: senderId, onlyClientId: nil)
    }

    private func flushPendingItems(activeSenderId: UUID?, onlyClientId: String?) async {
        if let activeSenderId { activeSenderIdForReconnect = activeSenderId }
        if isSyncing {
            pendingFollowUpFlush = true
            if let activeSenderId { pendingFollowUpSenderId = activeSenderId }
            return
        }
        if !isOnline {
            for item in OutboxQueueSelection.select(fetchOutboxItems(), clientId: onlyClientId) {
                itemOutcomes[item.clientId] = .queuedOffline
            }
            refreshCounts()
            return
        }

        isSyncing = true
        lastSyncError = nil
        defer {
            isSyncing = false
            refreshCounts()
            if pendingRevocationCount == 0 {
                locationRevocationRetryTask?.cancel()
                locationRevocationRetryTask = nil
                locationRevocationRetryDelay = 5
            }
            if pendingFollowUpFlush {
                let nextSender = pendingFollowUpSenderId ?? activeSenderId
                pendingFollowUpFlush = false
                pendingFollowUpSenderId = nil
                Task { @MainActor [weak self] in
                    await self?.flushAllPending(activeSenderId: nextSender)
                }
            }
        }

        // PRIORITY 1: Flush offline location revocations BEFORE any message/moment send (AC10 / B03)
        if onlyClientId == nil {
            let revocations = fetchRevocations()
            for rev in revocations {
                do {
                    _ = try await gateway.stopLocationSharing(
                        coupleId: rev.coupleId,
                        revertToPrevious: rev.revertToPrevious,
                        minGrantVersion: rev.minGrantVersion
                    )
                    deleteRevocation(rev)
                    onLocationRevocationSynced?(rev.coupleId, rev.minGrantVersion)
                } catch {
                    lastSyncError = error.localizedDescription
                    scheduleLocationRevocationRetry(activeSenderId: activeSenderId)
                    return
                }
            }
        }

        // PRIORITY 2: Flush durable outbox items for active sender only (B04)
        let items = OutboxQueueSelection.select(fetchOutboxItems(), clientId: onlyClientId)
        for item in items where item.state != "sending" {
            if let activeSenderId, item.senderId != activeSenderId {
                continue
            }
            item.state = "sending"
            saveContext()
            do {
                guard item.itemKind == "moment" || item.itemKind == "message" else {
                    throw BackendError.serverError("Loại mục trong hàng đợi không được hỗ trợ: \(item.itemKind).")
                }
                var uploadedMediaId = item.uploadedMediaId
                if uploadedMediaId == nil, let filename = item.localMediaFilename {
                    let data: Data
                    do {
                        data = try mediaStore.readProtectedData(filename: filename)
                    } catch {
                        throw BackendError.serverError("Không đọc được tệp đính kèm trong hàng đợi: \(error.localizedDescription)")
                    }
                    guard !data.isEmpty else {
                        throw BackendError.serverError("Tệp đính kèm trong hàng đợi đang rỗng. Hãy chọn lại nội dung.")
                    }
                    let isVoice = item.messageKind == "voice"
                    let isVideo = item.messageKind == "video" || filename.lowercased().hasSuffix(".mp4") || CameraMediaProcessor.isMP4VideoData(data)
                    let mediaKind: String = isVoice ? "voice" : (isVideo ? "video" : "photo")
                    let mimeType: String = isVoice ? "audio/m4a" : (isVideo ? "video/mp4" : "image/jpeg")
                    let compactThumb: Data?
                    if isVoice || item.isOneTime {
                        compactThumb = nil
                    } else if isVideo {
                        guard CameraMediaProcessor.isMP4VideoData(data) else {
                            throw BackendError.serverError("Tệp video trong hàng đợi bị lỗi. Hãy chọn lại video.")
                        }
                        compactThumb = CameraMediaProcessor.extractVideoThumbnailData(
                            fromMP4Data: data,
                            maxDimension: item.itemKind == "moment" ? 1080 : 1440,
                            preserveAspectRatio: item.itemKind != "moment"
                        )
                    } else if item.itemKind == "moment" {
                        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: data, maxDimension: 720, quality: 0.86) else {
                            throw BackendError.serverError("Tệp ảnh trong hàng đợi bị lỗi. Hãy chọn lại ảnh.")
                        }
                        compactThumb = processed.thumbnailJpegData
                    } else {
                        compactThumb = CameraMediaProcessor.sanitizeAndCompress(imageData: data, maxDimension: 720, quality: 0.86)?.thumbnailJpegData ?? data
                    }
                    let durationSeconds: Double?
                    if isVoice {
                        guard let filename = item.localMediaFilename,
                              let sourceURL = mediaStore.fileURL(filename: filename),
                              let measured = await VoiceAndHapticService.audioDuration(for: sourceURL),
                              VoiceRecordingPolicy.isValidDuration(measured) else {
                            throw BackendError.serverError("Tệp ghi âm không hợp lệ hoặc vượt quá 3 phút.")
                        }
                        _ = try await Task.detached(priority: .utility) {
                            try VoiceWaveformAnalyzer.envelope(url: sourceURL, barCount: 8)
                        }.value
                        durationSeconds = measured
                    } else if isVideo, let filename = item.localMediaFilename,
                       let sourceURL = mediaStore.fileURL(filename: filename) {
                        durationSeconds = await CameraMediaProcessor.videoDurationSeconds(inputURL: sourceURL)
                    } else {
                        durationSeconds = nil
                    }
                    uploadedMediaId = try await gateway.reserveAndUploadMedia(
                        coupleId: item.coupleId,
                        kind: mediaKind,
                        mimeType: mimeType,
                        data: data,
                        thumbnailData: compactThumb,
                        durationSeconds: durationSeconds,
                        isOneTime: item.isOneTime,
                        unlockAt: item.scheduledFor
                    )
                    item.uploadedMediaId = uploadedMediaId
                    try saveContextOrThrow()
                }

                if item.localMediaFilename != nil, uploadedMediaId == nil {
                    throw BackendError.serverError("Không tìm thấy tệp đính kèm trong hàng đợi trên thiết bị.")
                }

                switch item.itemKind {
                case "moment":
                    guard let mediaId = uploadedMediaId else {
                        throw BackendError.serverError("Khoảnh khắc đang chờ thiếu tệp video hoặc ảnh gốc trên thiết bị.")
                    }
                    _ = try await gateway.finalizeMoment(
                        coupleId: item.coupleId,
                        clientMomentId: item.clientId,
                        mediaId: mediaId,
                        caption: item.body,
                        allowWidget: item.allowWidget
                    )
                case "message":
                    _ = try await gateway.sendMessage(
                        coupleId: item.coupleId,
                        clientMessageId: item.clientId,
                        kind: item.messageKind,
                        body: item.body,
                        mediaId: uploadedMediaId,
                        replyTo: item.replyToMessageId,
                        stickerKey: item.stickerKey,
                        isOneTime: item.isOneTime,
                        disappearSeconds: item.disappearAfterSeconds,
                        scheduledFor: item.scheduledFor
                    )
                default:
                    throw BackendError.serverError("Loại mục trong hàng đợi không được hỗ trợ: \(item.itemKind).")
                }

                if let filename = item.localMediaFilename {
                    mediaStore.remove(filename: filename)
                }
                let cid = item.clientId
                deleteOutbox(item)
                itemOutcomes[cid] = .confirmed
                lastSyncedAt = clock.now
            } catch BackendError.networkUnavailable {
                item.state = "pending"
                item.lastError = BackendError.networkUnavailable.localizedDescription
                saveContext()
                itemOutcomes[item.clientId] = .queuedOffline
                lastSyncError = BackendError.networkUnavailable.localizedDescription
            } catch {
                item.state = "failed"
                item.retryCount += 1
                item.lastError = error.localizedDescription
                saveContext()
                itemOutcomes[item.clientId] = .failed(error.localizedDescription)
                lastSyncError = error.localizedDescription
            }
        }
    }

    public func purgeAllPendingForUserSwitchOrRevoke() {
        locationRevocationRetryTask?.cancel()
        locationRevocationRetryTask = nil
        locationRevocationRetryDelay = 5
        activeSenderIdForReconnect = nil
        if let ctx = modelContext {
            if let items = try? ctx.fetch(FetchDescriptor<OutboxItem>()) {
                items.forEach { ctx.delete($0) }
            }
            if let revs = try? ctx.fetch(FetchDescriptor<PendingLocationRevocation>()) {
                revs.forEach { ctx.delete($0) }
            }
            try? ctx.save()
        }
        memoryItems.removeAll()
        memoryRevocations.removeAll()
        itemOutcomes.removeAll()
        refreshCounts()
    }

    // MARK: - Storage Abstraction (SwiftData or Memory Fallback)

    private func insertOutbox(_ item: OutboxItem) {
        if let ctx = modelContext {
            ctx.insert(item)
            try? ctx.save()
        } else {
            memoryItems.append(item)
        }
        refreshCounts()
    }

    private func insertOutboxDurably(_ item: OutboxItem) throws {
        if let ctx = modelContext {
            ctx.insert(item)
            do {
                try ctx.save()
            } catch {
                ctx.delete(item)
                try? ctx.save()
                throw error
            }
        } else {
            memoryItems.append(item)
        }
        refreshCounts()
    }

    private func deleteOutbox(_ item: OutboxItem) {
        if let ctx = modelContext {
            ctx.delete(item)
            try? ctx.save()
        } else {
            memoryItems.removeAll { $0.clientId == item.clientId }
        }
    }

    private func fetchOutboxItems() -> [OutboxItem] {
        if let ctx = modelContext {
            return (try? ctx.fetch(FetchDescriptor<OutboxItem>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        }
        return memoryItems.sorted { $0.createdAt < $1.createdAt }
    }

    private func fetchRevocations() -> [PendingLocationRevocation] {
        if let ctx = modelContext {
            return (try? ctx.fetch(FetchDescriptor<PendingLocationRevocation>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        }
        return memoryRevocations.sorted { $0.createdAt < $1.createdAt }
    }

    private func deleteRevocation(_ rev: PendingLocationRevocation) {
        if let ctx = modelContext {
            ctx.delete(rev)
            try? ctx.save()
        } else {
            memoryRevocations.removeAll { $0.id == rev.id }
        }
    }

    private func scheduleLocationRevocationRetry(activeSenderId: UUID?) {
        guard locationRevocationRetryTask == nil else { return }
        let delay = locationRevocationRetryDelay
        locationRevocationRetryDelay = min(locationRevocationRetryDelay * 2, 300)
        locationRevocationRetryTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.locationRevocationRetryTask = nil
            guard self.isOnline else { return }
            await self.flushAllPending(activeSenderId: activeSenderId)
        }
    }

    private func saveContext() {
        try? modelContext?.save()
    }

    private func saveContextOrThrow() throws {
        try modelContext?.save()
    }

    private func refreshCounts() {
        pendingOutboxCount = fetchOutboxItems().count
        pendingRevocationCount = fetchRevocations().count
    }
}
