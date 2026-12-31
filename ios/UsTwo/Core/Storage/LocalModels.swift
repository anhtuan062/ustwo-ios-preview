import Foundation

/// Durable local outbox item written BEFORE network call so retries reuse the same client_message_id (AC07).
public final class OutboxItem: Codable {
    public var clientId: String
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
public final class PendingLocationRevocation: Codable {
    public var id: UUID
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
public final class SyncCursorState: Codable {
    public var scopeKey: String
    public var lastSequence: Int64
    public var lastSyncedAt: Date

    public init(scopeKey: String, lastSequence: Int64, lastSyncedAt: Date) {
        self.scopeKey = scopeKey
        self.lastSequence = lastSequence
        self.lastSyncedAt = lastSyncedAt
    }
}

/// Atomic file-backed persistence for SyncEngine compatible with iOS 16.4+ (replaces iOS 17-only SwiftData).
public final class LocalSyncStore {
    private struct Snapshot: Codable {
        var outboxItems: [OutboxItem]
        var revocations: [PendingLocationRevocation]
    }

    private let fileURL: URL?
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    public init(inMemoryOnly: Bool = false) {
        if inMemoryOnly {
            self.fileURL = nil
            return
        }
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("UsTwoSyncStore", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableDir = dir
        try? mutableDir.setResourceValues(resourceValues)
        self.fileURL = dir.appendingPathComponent("sync-state-v1.json")
    }

    func load() -> (outbox: [OutboxItem], revocations: [PendingLocationRevocation]) {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let snap = try? decoder.decode(Snapshot.self, from: data) else {
            return ([], [])
        }
        return (snap.outboxItems, snap.revocations)
    }

    func save(outbox: [OutboxItem], revocations: [PendingLocationRevocation]) throws {
        guard let fileURL else { return }
        let snap = Snapshot(outboxItems: outbox, revocations: revocations)
        let data = try encoder.encode(snap)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
