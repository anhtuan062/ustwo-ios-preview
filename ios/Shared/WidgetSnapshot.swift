import Foundation

/// Minimal, privacy-safe snapshot written by the app and read locally by UsTwoWidgets.
/// NEVER stores auth tokens, passwords, private notes, chat-only photos, or GPS coordinates (AC05/AC06).
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let pairVersion: Int
    public let updatedAt: Date
    public let expiresAt: Date

    // Moment card (only populated when senderAllowedWidget && receiverEnabledWidget && !isChatOnly && !recalled)
    public let momentId: UUID?
    public let momentCaption: String?
    public let momentSenderName: String?
    public let momentCreatedAt: Date?
    public let thumbnailFilename: String?
    public let isDiscreetMode: Bool

    // V1.3 supplementary widgets (all optional & respectful of privacy)
    public let coupleName: String?
    public let loveDaysCount: Int?
    public let dayCounterLabel: String?
    public let nextMilestoneTitle: String?
    public let nextMilestoneDays: Int?
    public let partnerNickname: String?
    public let partnerStatusText: String?
    public let partnerMoodEmoji: String?
    public let partnerBatteryPercent: Int?
    public let partnerIsCharging: Bool?
    public let partnerLocationLabel: String?
    public let approximateDistanceText: String? // e.g. "~2,4 km" only when both fresh, NEVER coordinates
    public let latestTouchKind: String?
    public let latestTouchNote: String?
    public let latestTouchAt: Date?
    public let petName: String?
    public let petSpecies: String?
    public let petStage: Int?

    public init(
        schemaVersion: Int = 1,
        pairVersion: Int,
        updatedAt: Date,
        expiresAt: Date,
        momentId: UUID? = nil,
        momentCaption: String? = nil,
        momentSenderName: String? = nil,
        momentCreatedAt: Date? = nil,
        thumbnailFilename: String? = nil,
        isDiscreetMode: Bool = false,
        coupleName: String? = nil,
        loveDaysCount: Int? = nil,
        dayCounterLabel: String? = nil,
        nextMilestoneTitle: String? = nil,
        nextMilestoneDays: Int? = nil,
        partnerNickname: String? = nil,
        partnerStatusText: String? = nil,
        partnerMoodEmoji: String? = nil,
        partnerBatteryPercent: Int? = nil,
        partnerIsCharging: Bool? = nil,
        partnerLocationLabel: String? = nil,
        approximateDistanceText: String? = nil,
        latestTouchKind: String? = nil,
        latestTouchNote: String? = nil,
        latestTouchAt: Date? = nil,
        petName: String? = nil,
        petSpecies: String? = nil,
        petStage: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.pairVersion = pairVersion
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.momentId = momentId
        self.momentCaption = momentCaption
        self.momentSenderName = momentSenderName
        self.momentCreatedAt = momentCreatedAt
        self.thumbnailFilename = thumbnailFilename
        self.isDiscreetMode = isDiscreetMode
        self.coupleName = coupleName
        self.loveDaysCount = loveDaysCount
        self.dayCounterLabel = dayCounterLabel
        self.nextMilestoneTitle = nextMilestoneTitle
        self.nextMilestoneDays = nextMilestoneDays
        self.partnerNickname = partnerNickname
        self.partnerStatusText = partnerStatusText
        self.partnerMoodEmoji = partnerMoodEmoji
        self.partnerBatteryPercent = partnerBatteryPercent
        self.partnerIsCharging = partnerIsCharging
        self.partnerLocationLabel = partnerLocationLabel
        self.approximateDistanceText = approximateDistanceText
        self.latestTouchKind = latestTouchKind
        self.latestTouchNote = latestTouchNote
        self.latestTouchAt = latestTouchAt
        self.petName = petName
        self.petSpecies = petSpecies
        self.petStage = petStage
    }

    public func isExpired(at now: Date) -> Bool {
        now >= expiresAt
    }

    /// Two-gate privacy rule (AC05/AC06): BOTH sender permission AND receiver toggle must be true,
    /// and the photo must be a non-recalled Moment (NEVER a chat-only photo!).
    public static func canDisplayMomentOnWidget(
        isMomentNotChatOnly: Bool,
        senderAllowedWidget: Bool,
        receiverEnabledWidget: Bool,
        isRecalled: Bool,
        isOneTime: Bool
    ) -> Bool {
        isMomentNotChatOnly && senderAllowedWidget && receiverEnabledWidget && !isRecalled && !isOneTime
    }
}

public final class WidgetSnapshotStore: @unchecked Sendable {
    private let baseDirectory: URL
    private let fileManager: FileManager
    private let snapshotFilename = "widget_snapshot.json"

    public init(appGroupIdentifier: String? = nil, fallbackDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let groupId = appGroupIdentifier,
           !groupId.isEmpty,
           let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupId) {
            self.baseDirectory = container.appendingPathComponent("UsTwoWidgetCache", isDirectory: true)
        } else if let fallbackDirectory {
            self.baseDirectory = fallbackDirectory
        } else {
            let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first!
            self.baseDirectory = caches.appendingPathComponent("UsTwoWidgetCache", isDirectory: true)
        }
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func save(snapshot: WidgetSnapshot, thumbnailData: Data? = nil) throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        if let thumbName = snapshot.thumbnailFilename, let thumbnailData {
            let thumbURL = baseDirectory.appendingPathComponent(thumbName)
            try thumbnailData.write(to: thumbURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let url = baseDirectory.appendingPathComponent(snapshotFilename)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public func load(now: Date = Date()) -> WidgetSnapshot? {
        let url = baseDirectory.appendingPathComponent(snapshotFilename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data) else { return nil }
        if snapshot.isExpired(at: now) {
            return nil
        }
        return snapshot
    }

    public func thumbnailURL(for snapshot: WidgetSnapshot) -> URL? {
        guard let name = snapshot.thumbnailFilename else { return nil }
        let url = baseDirectory.appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    /// Immediately wipes snapshot and cached thumbnails on logout, device replacement, recall, hide toggle, or disconnect (AC08/AC13).
    public func wipeAll() {
        try? fileManager.removeItem(at: baseDirectory)
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }
}
