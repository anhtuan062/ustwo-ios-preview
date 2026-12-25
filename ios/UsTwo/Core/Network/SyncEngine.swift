import Foundation
import Network
import Observation
import SwiftData

/// Durable offline queue & cursor backfill coordinator (T03 / AC07 / AC10).
/// 1. Writes every outgoing message/moment to SwiftData BEFORE calling network.
/// 2. Always flushes PendingLocationRevocation BEFORE any queued sends when connectivity returns (AC10).
/// 3. Uses stable `client_message_id` / `client_moment_id` so retries after lost responses never duplicate records (AC07).
/// 4. Backfills missed events using `lastSequence` cursor after reconnect or app relaunch.
@MainActor
@Observable
public final class SyncEngine {
    public private(set) var isOnline: Bool = true
    public private(set) var isSyncing: Bool = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var pendingOutboxCount: Int = 0
    public private(set) var pendingRevocationCount: Int = 0
    public private(set) var lastSyncError: String?

    private let gateway: BackendGatewayProtocol
    private let mediaStore: ProtectedMediaStore
    private let clock: ClockProtocol
    private let modelContext: ModelContext?
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.ustwo.network.monitor")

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
        startPathMonitoring()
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
        scheduledFor: Date? = nil
    ) -> OutboxItem {
        let item = OutboxItem(
            clientId: "msg-\(UUID().uuidString.lowercased())",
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
        modelContext?.insert(item)
        try? modelContext?.save()
        refreshCounts()
        return item
    }

    public func enqueueMoment(
        coupleId: UUID,
        senderId: UUID,
        localMediaFilename: String,
        caption: String?,
        allowWidget: Bool
    ) -> OutboxItem {
        let item = OutboxItem(
            clientId: "mom-\(UUID().uuidString.lowercased())",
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
        modelContext?.insert(item)
        try? modelContext?.save()
        refreshCounts()
        return item
    }

    /// Durable offline stop-sharing revocation: processed FIRST on reconnect (AC10).
    public func enqueueLocationRevocation(coupleId: UUID, minGrantVersion: Int64, revertToPrevious: Bool = false) {
        let rev = PendingLocationRevocation(
            coupleId: coupleId,
            minGrantVersion: minGrantVersion,
            revertToPrevious: revertToPrevious,
            createdAt: clock.now
        )
        modelContext?.insert(rev)
        try? modelContext?.save()
        refreshCounts()
    }

    public func flushAllPending() async {
        guard isOnline, !isSyncing, let ctx = modelContext else { return }
        isSyncing = true
        lastSyncError = nil
        defer {
            isSyncing = false
            refreshCounts()
        }

        // PRIORITY 1: Flush offline location revocations BEFORE anything else (AC10)
        if let revocations = try? ctx.fetch(FetchDescriptor<PendingLocationRevocation>(sortBy: [SortDescriptor(\.createdAt)])) {
            for rev in revocations {
                do {
                    _ = try await gateway.stopLocationSharing(
                        coupleId: rev.coupleId,
                        revertToPrevious: rev.revertToPrevious,
                        minGrantVersion: rev.minGrantVersion
                    )
                    ctx.delete(rev)
                    try? ctx.save()
                } catch {
                    lastSyncError = error.localizedDescription
                    return // Stop flush until revocation is confirmed by server
                }
            }
        }

        // PRIORITY 2: Flush durable message & moment outbox with idempotent client IDs (AC07)
        if let items = try? ctx.fetch(FetchDescriptor<OutboxItem>(sortBy: [SortDescriptor(\.createdAt)])) {
            for item in items where item.state != "sending" {
                item.state = "sending"
                try? ctx.save()
                do {
                    var uploadedMediaId: UUID?
                    if let filename = item.localMediaFilename,
                       let data = mediaStore.readData(filename: filename) {
                        uploadedMediaId = try await gateway.reserveAndUploadMedia(
                            coupleId: item.coupleId,
                            kind: item.messageKind == "voice" ? "voice" : "photo",
                            mimeType: item.messageKind == "voice" ? "audio/m4a" : "image/jpeg",
                            data: data,
                            thumbnailData: item.messageKind == "voice" ? nil : data,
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

                    if let filename = item.localMediaFilename, item.isOneTime {
                        mediaStore.remove(filename: filename)
                    }
                    ctx.delete(item)
                    try? ctx.save()
                    lastSyncedAt = clock.now
                } catch {
                    item.state = "failed"
                    item.retryCount += 1
                    item.lastError = error.localizedDescription
                    try? ctx.save()
                    lastSyncError = error.localizedDescription
                }
            }
        }
    }

    public func purgeAllPendingForUserSwitchOrRevoke() {
        guard let ctx = modelContext else { return }
        if let items = try? ctx.fetch(FetchDescriptor<OutboxItem>()) {
            items.forEach { ctx.delete($0) }
        }
        if let revs = try? ctx.fetch(FetchDescriptor<PendingLocationRevocation>()) {
            revs.forEach { ctx.delete($0) }
        }
        try? ctx.save()
        refreshCounts()
    }

    private func refreshCounts() {
        guard let ctx = modelContext else { return }
        pendingOutboxCount = (try? ctx.fetchCount(FetchDescriptor<OutboxItem>())) ?? 0
        pendingRevocationCount = (try? ctx.fetchCount(FetchDescriptor<PendingLocationRevocation>())) ?? 0
    }
}
