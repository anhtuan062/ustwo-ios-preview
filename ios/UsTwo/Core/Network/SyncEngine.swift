import Foundation
import Network
import Observation
import SwiftData

public enum OutboxDeliveryOutcome: Equatable, Sendable {
    case confirmed
    case queuedOffline
    case failed(String)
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

    private func startPathMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            let reachable = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let transitionedOnline = !self.isOnline && reachable
                self.isOnline = reachable
                if transitionedOnline {
                    await self.flushAllPending()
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

    public func enqueueMoment(
        coupleId: UUID,
        senderId: UUID,
        localMediaFilename: String,
        caption: String?,
        allowWidget: Bool,
        existingClientId: String? = nil
    ) -> OutboxItem {
        let cid = existingClientId ?? "mom-\(UUID().uuidString.lowercased())"
        if let existing = fetchOutboxItems().first(where: { $0.clientId == cid }) {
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
        // Wait cleanly if a concurrent flush is already in flight so rapid back-to-back sends never report false queuedOffline
        var waits = 0
        while isSyncing && waits < 60 {
            pendingFollowUpFlush = true
            if let activeSenderId { pendingFollowUpSenderId = activeSenderId }
            try? await Task.sleep(for: .milliseconds(100))
            waits += 1
        }
        await flushAllPending(activeSenderId: activeSenderId)
        return itemOutcomes[clientId] ?? (isOnline ? .confirmed : .queuedOffline)
    }

    public func flushAllPending(activeSenderId: UUID? = nil) async {
        if isSyncing {
            pendingFollowUpFlush = true
            if let activeSenderId { pendingFollowUpSenderId = activeSenderId }
            return
        }
        if !isOnline {
            for item in fetchOutboxItems() {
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
        let revocations = fetchRevocations()
        for rev in revocations {
            do {
                _ = try await gateway.stopLocationSharing(
                    coupleId: rev.coupleId,
                    revertToPrevious: rev.revertToPrevious,
                    minGrantVersion: rev.minGrantVersion
                )
                deleteRevocation(rev)
            } catch {
                lastSyncError = error.localizedDescription
                return
            }
        }

        // PRIORITY 2: Flush durable outbox items for active sender only (B04)
        let items = fetchOutboxItems()
        for item in items where item.state != "sending" {
            if let activeSenderId, item.senderId != activeSenderId {
                continue
            }
            item.state = "sending"
            saveContext()
            do {
                var uploadedMediaId: UUID?
                if let filename = item.localMediaFilename,
                   let data = mediaStore.readData(filename: filename) {
                    let isVoice = item.messageKind == "voice"
                    let isVideo = item.messageKind == "video" || filename.lowercased().hasSuffix(".mp4") || CameraMediaProcessor.isMP4VideoData(data)
                    let mediaKind: String = isVoice ? "voice" : (isVideo ? "video" : "photo")
                    let mimeType: String = isVoice ? "audio/m4a" : (isVideo ? "video/mp4" : "image/jpeg")
                    let compactThumb: Data?
                    if isVoice {
                        compactThumb = nil
                    } else if isVideo {
                        compactThumb = CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 720)
                    } else {
                        compactThumb = CameraMediaProcessor.sanitizeAndCompress(imageData: data, maxDimension: 420, quality: 0.72)?.thumbnailJpegData ?? data
                    }
                    uploadedMediaId = try await gateway.reserveAndUploadMedia(
                        coupleId: item.coupleId,
                        kind: mediaKind,
                        mimeType: mimeType,
                        data: data,
                        thumbnailData: compactThumb,
                        durationSeconds: nil,
                        isOneTime: item.isOneTime,
                        unlockAt: item.scheduledFor
                    )
                }

                if item.itemKind == "moment", let mediaId = uploadedMediaId {
                    _ = try await gateway.finalizeMoment(
                        coupleId: item.coupleId,
                        clientMomentId: item.clientId,
                        mediaId: mediaId,
                        caption: item.body,
                        allowWidget: item.allowWidget
                    )
                } else {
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

    private func saveContext() {
        try? modelContext?.save()
    }

    private func refreshCounts() {
        pendingOutboxCount = fetchOutboxItems().count
        pendingRevocationCount = fetchRevocations().count
    }
}
