import Foundation
import SwiftData

/// Durable local outbox item written BEFORE network call so retries reuse the same client_message_id (AC07).
@Model
public final class OutboxItem {
    @Attribute(.unique) public var clientId: String
    public var coupleId: UUID
    public var senderId: UUID
    public var itemKind: String // "message" | "moment" | "touch" | "stroke"
    public var messageKind: String
    public var body: String?
    public var localMediaFilename: String?
    /// Reused across retries so an uploaded asset is not reserved again when finalization fails.
    public var uploadedMediaId: UUID?
    public var allowWidget: Bool
    public var replyToMessageId: UUID?
    public var stickerKey: String?
    public var isOneTime: Bool
    public var disappearAfterSeconds: Int?
    public var scheduledFor: Date?
    public var state: String // "pending" | "sending" | "failed"
    public var retryCount: Int
    public var lastError: String?
    public var createdAt: Date

    public init(
        clientId: String,
        coupleId: UUID,
        senderId: UUID,
        itemKind: String,
        messageKind: String,
        body: String? = nil,
        localMediaFilename: String? = nil,
        uploadedMediaId: UUID? = nil,
        allowWidget: Bool = false,
        replyToMessageId: UUID? = nil,
        stickerKey: String? = nil,
        isOneTime: Bool = false,
        disappearAfterSeconds: Int? = nil,
        scheduledFor: Date? = nil,
        state: String = "pending",
        retryCount: Int = 0,
        lastError: String? = nil,
        createdAt: Date = Date()
    ) {
        self.clientId = clientId
        self.coupleId = coupleId
        self.senderId = senderId
        self.itemKind = itemKind
        self.messageKind = messageKind
        self.body = body
        self.localMediaFilename = localMediaFilename
        self.uploadedMediaId = uploadedMediaId
        self.allowWidget = allowWidget
        self.replyToMessageId = replyToMessageId
        self.stickerKey = stickerKey
        self.isOneTime = isOneTime
        self.disappearAfterSeconds = disappearAfterSeconds
        self.scheduledFor = scheduledFor
        self.state = state
        self.retryCount = retryCount
        self.lastError = lastError
        self.createdAt = createdAt
    }
}

/// Durable offline location revocation command processed BEFORE any queued uploads on reconnect (AC10).
@Model
public final class PendingLocationRevocation {
    @Attribute(.unique) public var id: UUID
    public var coupleId: UUID
    public var minGrantVersion: Int64
    public var revertToPrevious: Bool
    public var createdAt: Date

    public init(id: UUID = UUID(), coupleId: UUID, minGrantVersion: Int64, revertToPrevious: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.coupleId = coupleId
        self.minGrantVersion = minGrantVersion
        self.revertToPrevious = revertToPrevious
        self.createdAt = createdAt
    }
}

/// Persisted cursor state for reliable backfill after reconnect / app relaunch (AC07).
@Model
public final class SyncCursorState {
    @Attribute(.unique) public var scopeKey: String
    public var lastSequence: Int64
    public var lastSyncedAt: Date

    public init(scopeKey: String, lastSequence: Int64, lastSyncedAt: Date) {
        self.scopeKey = scopeKey
        self.lastSequence = lastSequence
        self.lastSyncedAt = lastSyncedAt
    }
}
