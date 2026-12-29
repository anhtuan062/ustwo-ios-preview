import Foundation
import Supabase

// MARK: - Domain Transfer Objects (One canonical source of truth per entity)

public struct AuthSessionInfo: Equatable, Sendable {
    public let userId: UUID
    public let email: String
    public let accessToken: String
    public let refreshToken: String
}

public enum DeviceRegistrationResult: Equatable, Sendable {
    case active(sessionId: UUID)
    case replacementRequired(existingDeviceName: String, lastSeenAt: Date?)
}

public struct CoupleSummary: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var status: String // pending | active | disconnected
    public var pairVersion: Int
    public var relationshipName: String
    public var startDate: Date?
    public var dayCounterLabel: String
    public var timezone: String
    public var selfConfirmed: Bool
    public var partnerConfirmed: Bool
    public var partnerId: UUID
    public var partnerDisplayName: String
    public var selfDisplayName: String
    public var selfAvatarMediaId: UUID?
    public var partnerAvatarMediaId: UUID?
    public var coverMediaId: UUID?
    public var selfBirthday: Date?
    public var partnerBirthday: Date?

    public init(
        id: UUID,
        status: String,
        pairVersion: Int,
        relationshipName: String,
        startDate: Date?,
        dayCounterLabel: String = CoupleCalendarMath.defaultCounterLabel,
        timezone: String,
        selfConfirmed: Bool,
        partnerConfirmed: Bool,
        partnerId: UUID,
        partnerDisplayName: String,
        selfDisplayName: String,
        selfAvatarMediaId: UUID? = nil,
        partnerAvatarMediaId: UUID? = nil,
        coverMediaId: UUID? = nil,
        selfBirthday: Date? = nil,
        partnerBirthday: Date? = nil
    ) {
        self.id = id
        self.status = status
        self.pairVersion = pairVersion
        self.relationshipName = relationshipName
        self.startDate = startDate
        self.dayCounterLabel = CoupleCalendarMath.normalizedCounterLabel(dayCounterLabel)
        self.timezone = timezone
        self.selfConfirmed = selfConfirmed
        self.partnerConfirmed = partnerConfirmed
        self.partnerId = partnerId
        self.partnerDisplayName = partnerDisplayName
        self.selfDisplayName = selfDisplayName
        self.selfAvatarMediaId = selfAvatarMediaId
        self.partnerAvatarMediaId = partnerAvatarMediaId
        self.coverMediaId = coverMediaId
        self.selfBirthday = selfBirthday
        self.partnerBirthday = partnerBirthday
    }
}

public struct ProfileFieldItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let fieldKey: String
    public var fieldLabel: String
    public var fieldValue: String
    public var isShared: Bool
}

public struct PrivateNoteItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let ownerId: UUID
    public var title: String
    public var body: String
    public var updatedAt: Date
}

public struct ViewerOverrideItem: Codable, Equatable, Sendable {
    public var partnerNickname: String?
    public var selfPronoun: String?
    public var partnerPronoun: String?
    public var partnerAccentHex: String?
    public var homeCardOrder: [String]
    public var hiddenHomeCards: [String]
    public var hideV2World: Bool
    public var customPartnerAvatarMediaId: UUID?

    public init(
        partnerNickname: String?,
        selfPronoun: String?,
        partnerPronoun: String?,
        partnerAccentHex: String?,
        homeCardOrder: [String],
        hiddenHomeCards: [String],
        hideV2World: Bool,
        customPartnerAvatarMediaId: UUID? = nil
    ) {
        self.partnerNickname = partnerNickname
        self.selfPronoun = selfPronoun
        self.partnerPronoun = partnerPronoun
        self.partnerAccentHex = partnerAccentHex
        self.homeCardOrder = homeCardOrder
        self.hiddenHomeCards = hiddenHomeCards
        self.hideV2World = hideV2World
        self.customPartnerAvatarMediaId = customPartnerAvatarMediaId
    }

    public static let `default` = ViewerOverrideItem(
        partnerNickname: nil,
        selfPronoun: nil,
        partnerPronoun: nil,
        partnerAccentHex: nil,
        homeCardOrder: ["moment", "mini_map", "memory", "room"],
        hiddenHomeCards: [],
        hideV2World: false,
        customPartnerAvatarMediaId: nil
    )
}

public struct SharingSettingsDTO: Codable, Equatable, Sendable {
    public var locationMode: LocationSharingMode
    public var locationPrecision: LocationPrecision
    public var shareBattery: Bool
    public var shareCharging: Bool
    public var shareActivity: Bool
    public var shareLastActive: Bool
    public var shareReadReceipts: Bool
    public var allowWidgetPhotos: Bool
    public var notifyPreview: Bool
    public var quietHoursStart: String?
    public var quietHoursEnd: String?
    public var mutedTypes: [String]

    public static let privacyDefault = SharingSettingsDTO(
        locationMode: .smart,
        locationPrecision: .precise,
        shareBattery: false,
        shareCharging: false,
        shareActivity: false,
        shareLastActive: false,
        shareReadReceipts: true,
        allowWidgetPhotos: true,
        notifyPreview: false,
        quietHoursStart: nil,
        quietHoursEnd: nil,
        mutedTypes: []
    )
}

public struct PartnerStatusDTO: Codable, Equatable, Sendable {
    public var preset: StatusPreset
    public var customText: String?
    public var moodEmoji: String?
    public var expiresAt: Date?
    public var batteryLevel: Int?
    public var isCharging: Bool?
    public var batteryMeasuredAt: Date?
    public var activityLabel: String?
    public var lastActiveAt: Date?
    public var updatedAt: Date
}

public struct PartnerLocationDTO: Codable, Equatable, Sendable {
    public let shared: Bool
    public let hasFix: Bool
    public let mode: LocationSharingMode
    public let precisionLevel: LocationPrecision?
    public let latitude: Double?
    public let longitude: Double?
    public let accuracyMeters: Double?
    public let speedMps: Double?
    public let headingDeg: Double?
    public let placeLabel: String?
    /// Owner-defined label for the partner's current place; omitted when sharing or GPS confidence is insufficient.
    public let matchedPlaceName: String?
    public let measuredAt: Date?
    public let receivedAt: Date?
    public let expiresAt: Date?
    public let liveExpiresAt: Date?

    public init(
        shared: Bool,
        hasFix: Bool,
        mode: LocationSharingMode,
        precisionLevel: LocationPrecision?,
        latitude: Double?,
        longitude: Double?,
        accuracyMeters: Double?,
        speedMps: Double?,
        headingDeg: Double?,
        placeLabel: String?,
        measuredAt: Date?,
        receivedAt: Date?,
        expiresAt: Date?,
        liveExpiresAt: Date?,
        matchedPlaceName: String? = nil
    ) {
        self.shared = shared
        self.hasFix = hasFix
        self.mode = mode
        self.precisionLevel = precisionLevel
        self.latitude = latitude
        self.longitude = longitude
        self.accuracyMeters = accuracyMeters
        self.speedMps = speedMps
        self.headingDeg = headingDeg
        self.placeLabel = placeLabel
        self.measuredAt = measuredAt
        self.receivedAt = receivedAt
        self.expiresAt = expiresAt
        self.liveExpiresAt = liveExpiresAt
        self.matchedPlaceName = matchedPlaceName
    }
}

public struct MomentItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let coupleId: UUID
    public let senderId: UUID
    public let mediaId: UUID
    public let mediaKind: String?
    public let mimeType: String?
    public let durationSeconds: Double?
    public let caption: String?
    public let allowWidget: Bool
    public let recalledAt: Date?
    public let createdAt: Date
    public var localThumbnailData: Data?
    public var isSeenByViewer: Bool?

    public init(
        id: UUID,
        coupleId: UUID,
        senderId: UUID,
        mediaId: UUID,
        mediaKind: String? = nil,
        mimeType: String? = nil,
        durationSeconds: Double? = nil,
        caption: String?,
        allowWidget: Bool,
        recalledAt: Date?,
        createdAt: Date,
        localThumbnailData: Data? = nil,
        isSeenByViewer: Bool? = nil
    ) {
        self.id = id
        self.coupleId = coupleId
        self.senderId = senderId
        self.mediaId = mediaId
        self.mediaKind = mediaKind
        self.mimeType = mimeType
        self.durationSeconds = durationSeconds
        self.caption = caption
        self.allowWidget = allowWidget
        self.recalledAt = recalledAt
        self.createdAt = createdAt
        self.localThumbnailData = localThumbnailData
        self.isSeenByViewer = isSeenByViewer
    }

    public var isVideoMedia: Bool {
        if mediaKind?.lowercased() == "video" { return true }
        if mimeType?.lowercased().hasPrefix("video/") == true { return true }
        return false
    }

    /// Returns a copy that preserves non-nil media metadata (`mediaKind`, `mimeType`, `durationSeconds`, `localThumbnailData`)
    /// from an earlier record when a paginated RPC omits those fields.
    public func mergingMediaMetadata(from fallback: MomentItem?) -> MomentItem {
        guard let fallback else { return self }
        return MomentItem(
            id: id,
            coupleId: coupleId,
            senderId: senderId,
            mediaId: mediaId,
            mediaKind: mediaKind ?? fallback.mediaKind,
            mimeType: mimeType ?? fallback.mimeType,
            durationSeconds: durationSeconds ?? fallback.durationSeconds,
            caption: caption,
            allowWidget: allowWidget,
            recalledAt: recalledAt,
            createdAt: createdAt,
            localThumbnailData: localThumbnailData ?? fallback.localThumbnailData,
            isSeenByViewer: isSeenByViewer ?? fallback.isSeenByViewer
        )
    }
}

public struct MomentPageResult: Equatable, Sendable {
    public let items: [MomentItem]
    public let hasMore: Bool
    public let unseenTotalCount: Int

    public init(items: [MomentItem], hasMore: Bool, unseenTotalCount: Int) {
        self.items = items
        self.hasMore = hasMore
        self.unseenTotalCount = unseenTotalCount
    }
}

public struct PartnerMomentSummary: Equatable, Sendable {
    public let totalCount: Int
    public let photoCount: Int
    public let videoCount: Int

    public init(totalCount: Int, photoCount: Int, videoCount: Int) {
        self.totalCount = totalCount
        self.photoCount = photoCount
        self.videoCount = videoCount
    }
}

public enum MessageDeliveryState: String, Codable, Sendable {
    case pending
    case sending
    case sent
    case delivered
    case read
    case failed
}

public struct ChatMessageItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let seq: Int64
    public let clientMessageId: String
    public let coupleId: UUID
    public let senderId: UUID
    public let kind: String
    public var body: String?
    public let mediaId: UUID?
    public let momentId: UUID?
    public let replyToMessageId: UUID?
    public let stickerKey: String?
    public var isPinned: Bool
    public var isFavorite: Bool
    public let isOneTime: Bool
    public let disappearAfterSeconds: Int?
    public let expiresAt: Date?
    public let scheduledFor: Date?
    public var editedAt: Date?
    public var recalledAt: Date?
    public var reactions: [UUID: String]
    public var deliveryState: MessageDeliveryState
    public let createdAt: Date
}

public struct DrawingStrokeItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let seq: Int64
    public let clientStrokeId: String
    public let authorId: UUID
    public let colorHex: String
    public let lineWidth: Double
    public let points: [NormalizedPoint]
    public var undoneAt: Date?
}

public struct NormalizedPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
}

public struct JournalEntryItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let authorId: UUID
    public var title: String
    public var entryDate: Date
    public var body: String
    public var mediaId: UUID?
    public var placeName: String?
    public var isReference: Bool
}

public struct MemoryPinItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var note: String?
    public var status: String // "visited" | "planned"
    public var latitude: Double
    public var longitude: Double
    public var visitedDate: Date?
    public var mediaId: UUID?
    /// Nullable until the ordered gallery relation has been loaded. `mediaId` remains
    /// the compatibility cover for clients that only understand a single photo.
    public var photoMediaIds: [UUID]?
    /// Kind metadata for the ordered gallery. Missing values remain photos for old rows.
    public var mediaKindsById: [String: String]?
    public var addressText: String?
    public var revision: Int?

    public init(
        id: UUID,
        title: String,
        note: String?,
        status: String,
        latitude: Double,
        longitude: Double,
        visitedDate: Date?,
        mediaId: UUID? = nil,
        photoMediaIds: [UUID]? = nil,
        mediaKindsById: [String: String]? = nil,
        addressText: String? = nil,
        revision: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.status = status
        self.latitude = latitude
        self.longitude = longitude
        self.visitedDate = visitedDate
        self.mediaId = mediaId
        self.photoMediaIds = photoMediaIds
        self.mediaKindsById = mediaKindsById
        self.addressText = addressText
        self.revision = revision
    }

    public var orderedPhotoMediaIds: [UUID] {
        let ids = photoMediaIds ?? mediaId.map { [$0] } ?? []
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public func mediaKind(for mediaId: UUID) -> String {
        mediaKindsById?[mediaId.uuidString] ?? "photo"
    }
}

public struct AnniversaryMediaAttachmentItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let mediaId: UUID
    public let mediaKind: String
    public let position: Int
    public let addedBy: UUID

    public init(id: UUID, mediaId: UUID, mediaKind: String, position: Int, addedBy: UUID) {
        self.id = id
        self.mediaId = mediaId
        self.mediaKind = mediaKind
        self.position = position
        self.addedBy = addedBy
    }
}

public struct LetterItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let senderId: UUID
    public let recipientId: UUID
    public let letterType: String
    public var status: String
    public var title: String
    public var openWhenPrompt: String?
    public var body: String
    public let unlockAt: Date?
    public let displayTimezone: String
    public let requireBiometric: Bool
    public let isOneTime: Bool
    public var openedAt: Date?
    public var voucherRedeemedAt: Date?
    public let createdAt: Date
}

public struct DuoSessionItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let initiatorId: UUID
    public var promptText: String?
    public var status: String // invited | waiting_partner | completed | cancelled | expired
    public var seat1AuthorId: UUID?
    public var seat1MediaId: UUID?
    public var seat2AuthorId: UUID?
    public var seat2MediaId: UUID?
    public let expiresAt: Date

    public init(
        id: UUID,
        initiatorId: UUID,
        promptText: String?,
        status: String,
        seat1AuthorId: UUID? = nil,
        seat1MediaId: UUID?,
        seat2AuthorId: UUID? = nil,
        seat2MediaId: UUID?,
        expiresAt: Date
    ) {
        self.id = id
        self.initiatorId = initiatorId
        self.promptText = promptText
        self.status = status
        self.seat1AuthorId = seat1AuthorId
        self.seat1MediaId = seat1MediaId
        self.seat2AuthorId = seat2AuthorId
        self.seat2MediaId = seat2MediaId
        self.expiresAt = expiresAt
    }

    public var isReadyToCompose: Bool {
        guard let a1 = seat1AuthorId, let a2 = seat2AuthorId, a1 != a2,
              seat1MediaId != nil, seat2MediaId != nil else { return false }
        return status == "completed"
    }
}

public struct TouchPresenceDTO: Codable, Equatable, Sendable {
    public let partnerHolding: Bool
    public let matched: Bool
    public let updatedAt: Date?
}

public struct GameRoundRevealDTO: Codable, Equatable, Sendable {
    public let revealed: Bool
    public let selfPayload: [String: String]?
    public let partnerPayload: [String: String]?
}

public struct SavedPlaceItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusMeters: Double
    public var notifyOnArrive: Bool
    public var notifyOnDepart: Bool
    public var arriveNote: String?
    public var departNote: String?
}

public struct CalendarEventItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var notes: String?
    public var placeName: String?
    public var startsAt: Date
    public var endsAt: Date
    public var eventKind: String
    public var rsvpStatus: String
    public var timeZoneIdentifier: String? = nil
}

public struct SharedListItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var category: String // eat | play | movie | gift | bucket
    public var title: String
    public var note: String?
    public var isCompleted: Bool
}

public struct SharedFundEntryItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let recordedBy: UUID
    public let entryType: String // deposit | expense
    public let amountVnd: Int64
    public let category: String
    public let note: String?
    public let entryDate: Date
}

public struct DailyQuestionReveal: Codable, Equatable, Sendable {
    public let questionId: Int
    public let promptVi: String
    public let revealed: Bool
    public let selfAnswer: String?
    public let partnerAnswer: String?
}

public struct GameMoveRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let playerId: UUID
    public let roundNumber: Int
    public let moveIndex: Int
    public let payload: [String: String]
    public let createdAt: Date
}

public struct GameSessionDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let gameType: String
    public var status: String
    public var currentTurnUserId: UUID?
    public var roundNumber: Int
    public var publicState: [String: String]
    public var winnerUserId: UUID?
    public var createdBy: UUID?

    public init(
        id: UUID,
        gameType: String,
        status: String,
        currentTurnUserId: UUID?,
        roundNumber: Int,
        publicState: [String: String] = [:],
        winnerUserId: UUID? = nil,
        createdBy: UUID? = nil
    ) {
        self.id = id
        self.gameType = gameType
        self.status = status
        self.currentTurnUserId = currentTurnUserId
        self.roundNumber = roundNumber
        self.publicState = publicState
        self.winnerUserId = winnerUserId
        self.createdBy = createdBy
    }
}

public enum BackendError: Error, LocalizedError, Equatable {
    case notConfigured
    case unauthenticated
    case deviceRevoked
    case forbidden(String)
    case networkUnavailable
    case rateLimited
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "Chưa cấu hình kết nối máy chủ UsTwo."
        case .unauthenticated: return "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại."
        case .deviceRevoked: return "Thiết bị này đã bị thu hồi vì tài khoản được đăng nhập trên iPhone khác."
        case .forbidden(let msg): return "Không có quyền truy cập: \(msg)"
        case .networkUnavailable: return "Không có kết nối mạng. Dữ liệu sẽ tự đồng bộ khi có mạng."
        case .rateLimited: return "Bạn đang thao tác quá nhanh, vui lòng chờ một chút."
        case .serverError(let msg): return "Lỗi máy chủ: \(msg)"
        }
    }
}

public enum SharedListItemUpdateError: Error, Equatable, Sendable {
    case itemNotFound
    case conflict(SharedListItem)
}

// MARK: - Gateway Protocol

public struct TouchEventItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let senderId: UUID
    public let kind: String
    public let note: String?
    public let matchedWithId: UUID?
    public let createdAt: Date

    public init(
        id: UUID,
        senderId: UUID,
        kind: String,
        note: String? = nil,
        matchedWithId: UUID? = nil,
        createdAt: Date
    ) {
        self.id = id
        self.senderId = senderId
        self.kind = kind
        self.note = note
        self.matchedWithId = matchedWithId
        self.createdAt = createdAt
    }
}

public struct CompanionGrantDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let companionType: String // widgetkit | scriptable | notify
    public let deviceLabel: String
    public let isActive: Bool
    public let lastUsedAt: Date?
    public let expiresAt: Date
}

enum WidgetPairingError: String, LocalizedError {
    case invalidCode = "PAIRING_CODE_NOT_FOUND"
    case expired = "PAIRING_CODE_EXPIRED"
    case wrongPurpose = "PAIRING_PURPOSE_MISMATCH"
    case used = "PAIRING_CODE_ALREADY_USED"
    case locked = "PAIRING_CODE_LOCKED"
    case cancelled = "PAIRING_CODE_CANCELLED"
    case notPaired = "ACTIVE_COUPLE_REQUIRED"

    var errorDescription: String? {
        switch self {
        case .invalidCode: return "Mã ghép chưa đúng. Kiểm tra lại mã trên Widget."
        case .expired: return "Mã đã hết hạn. Hãy tạo mã mới trên Widget."
        case .wrongPurpose: return "Mã thuộc loại kết nối khác. Hãy chọn đúng Widget iPhone hoặc Scriptable."
        case .used: return "Mã đã được duyệt hoặc đã dùng. Hãy làm mới Widget."
        case .locked: return "Mã đã bị khóa. Hãy tạo mã mới trên Widget."
        case .cancelled: return "Mã ghép đã bị hủy."
        case .notPaired: return "Hãy hoàn tất ghép đôi trong UsTwo trước khi duyệt Widget."
        }
    }
}

public protocol BackendGatewayProtocol: Sendable {
    func approveCompanionPairing(shortCode: String, expectedPurpose: String) async throws
    func approveWidgetPairing(shortCode: String, expectedPurpose: String, allowExtras: Bool) async throws
    func widgetVisibility(coupleId: UUID, update: WidgetVisibility?) async throws -> WidgetVisibility
    func canOpenWidgetMoment(coupleId: UUID, momentId: UUID) async throws -> Bool
    func listCompanionGrants() async throws -> [CompanionGrantDTO]
    func revokeCompanionGrant(grantId: UUID) async throws
    func restoreAuthSession() async -> AuthSessionInfo?
    func signIn(email: String, password: String) async throws -> AuthSessionInfo
    func sendPasswordReset(email: String) async throws
    func signOut() async
    func registerOrVerifyDevice(identifier: String, deviceName: String) async throws -> DeviceRegistrationResult
    func replaceDevice(identifier: String, deviceName: String) async throws -> UUID
    func revokeDevice(sessionId: UUID) async throws
    func fetchCoupleSummary() async throws -> CoupleSummary
    func confirmPair(coupleId: UUID, displayName: String, accept: Bool) async throws -> CoupleSummary
    func disconnectPair(coupleId: UUID) async throws
    func updateCoupleInfo(coupleId: UUID, name: String, startDate: Date?, timezone: String, dayCounterLabel: String?) async throws

    // Profiles & Privacy
    func fetchSharingSettings(coupleId: UUID) async throws -> SharingSettingsDTO
    func updateSharingSettings(coupleId: UUID, settings: SharingSettingsDTO) async throws -> Int64
    func fetchOwnProfileFields() async throws -> [ProfileFieldItem]
    func upsertProfileField(coupleId: UUID, field: ProfileFieldItem) async throws
    func fetchPartnerSharedFields(coupleId: UUID) async throws -> [ProfileFieldItem]
    func fetchPrivateNotes() async throws -> [PrivateNoteItem]
    func savePrivateNote(_ note: PrivateNoteItem) async throws
    func deletePrivateNote(id: UUID) async throws
    func fetchViewerOverrides() async throws -> ViewerOverrideItem
    func saveViewerOverrides(coupleId: UUID, overrides: ViewerOverrideItem) async throws

    // Presence & Location
    func updateOwnStatus(coupleId: UUID, status: PartnerStatusDTO) async throws
    func clearOwnStatus(coupleId: UUID) async throws
    func fetchOwnStatus(coupleId: UUID) async throws -> PartnerStatusDTO?
    func fetchPartnerStatus(coupleId: UUID) async throws -> PartnerStatusDTO?
    func updateProfileBirthday(_ birthday: Date?) async throws
    func startLiveLocation(coupleId: UUID, durationMinutes: Int, precision: LocationPrecision) async throws -> (grantVersion: Int64, expiresAt: Date)
    func stopLocationSharing(coupleId: UUID, revertToPrevious: Bool, minGrantVersion: Int64?) async throws -> Int64
    func publishLocation(coupleId: UUID, grantVersion: Int64, lat: Double, lng: Double, accuracy: Double, measuredAt: Date, speed: Double?, heading: Double?, placeLabel: String?) async throws -> Bool
    func readPartnerLocation(coupleId: UUID) async throws -> PartnerLocationDTO

    // Media, Moments & Chat
    func reserveAndUploadMedia(coupleId: UUID, kind: String, mimeType: String, data: Data, thumbnailData: Data?, durationSeconds: Double?, isOneTime: Bool, unlockAt: Date?) async throws -> UUID
    func reserveMemoryPinPhoto(coupleId: UUID, byteCount: Int64) async throws -> UUID
    func uploadMemoryPinPhoto(coupleId: UUID, mediaId: UUID, data: Data, thumbnailData: Data) async throws
    func reserveMemoryPinMedia(coupleId: UUID, mediaKind: String, mimeType: String, byteCount: Int64, durationSeconds: Double?) async throws -> UUID
    func uploadMemoryPinMedia(coupleId: UUID, mediaId: UUID, mediaKind: String, mimeType: String, data: Data, thumbnailData: Data) async throws
    func fetchMediaData(mediaId: UUID) async throws -> Data
    func fetchMediaThumbnailData(mediaId: UUID) async throws -> Data
    func openOneTimeMedia(messageId: UUID) async throws -> Data
    func finalizeMoment(coupleId: UUID, clientMomentId: String, mediaId: UUID, caption: String?, allowWidget: Bool) async throws -> (momentId: UUID, messageId: UUID?)
    func fetchMoments(coupleId: UUID, limit: Int) async throws -> [MomentItem]
    func fetchPartnerMomentsPage(coupleId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult
    func fetchOwnMomentsPage(coupleId: UUID, senderId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult
    func fetchPartnerMomentSummary(coupleId: UUID) async throws -> PartnerMomentSummary
    func fetchMomentById(coupleId: UUID, momentId: UUID) async throws -> MomentItem?
    func markMomentSeen(coupleId: UUID, momentId: UUID) async throws
    func fetchUnseenPartnerMomentsCount(coupleId: UUID) async throws -> Int
    func deleteMoment(momentId: UUID) async throws
    func reactToMoment(coupleId: UUID, momentId: UUID, emoji: String) async throws
    func fetchMomentReactions(coupleId: UUID) async throws -> [UUID: [UUID: String]]
    func findMessageId(forMomentId momentId: UUID, coupleId: UUID) async throws -> UUID?
    func updateProfileAvatar(mediaId: UUID?) async throws
    func updateCoupleCover(coupleId: UUID, mediaId: UUID?) async throws
    func fetchMessages(coupleId: UUID, afterSeq: Int64, limit: Int) async throws -> [ChatMessageItem]
    func fetchLinkedMessage(coupleId: UUID, id: UUID) async throws -> ChatMessageItem?
    func sendMessage(coupleId: UUID, clientMessageId: String, kind: String, body: String?, mediaId: UUID?, replyTo: UUID?, stickerKey: String?, isOneTime: Bool, disappearSeconds: Int?, scheduledFor: Date?) async throws -> ChatMessageItem
    func markMessageReceived(messageId: UUID) async throws
    func markMessageRead(messageId: UUID) async throws
    func togglePinMessage(messageId: UUID, isPinned: Bool) async throws
    func recallMessage(messageId: UUID) async throws
    func reactToMessage(coupleId: UUID, messageId: UUID, emoji: String) async throws
    func registerPushToken(deviceSessionId: UUID, environment: String, token: String) async throws

    // V1.1 Interactions & Drawing
    func sendTouch(coupleId: UUID, clientEventId: String, kind: String, note: String?) async throws -> (matched: Bool, todayMissCount: Int)
    func fetchRecentTouches(coupleId: UUID, limit: Int) async throws -> [TouchEventItem]
    func syncSimultaneousTouch(coupleId: UUID, holding: Bool) async throws -> TouchPresenceDTO
    func submitDrawingStroke(sessionId: UUID, stroke: DrawingStrokeItem) async throws -> Int64
    func undoDrawingStroke(strokeId: UUID) async throws
    func fetchDrawingStrokes(sessionId: UUID) async throws -> [DrawingStrokeItem]

    // V1.2 Journal, Memory Map & Letters
    func fetchJournal(coupleId: UUID) async throws -> [JournalEntryItem]
    func saveJournalEntry(coupleId: UUID, entry: JournalEntryItem) async throws
    func deleteJournalEntry(id: UUID) async throws
    func fetchMemoryPins(coupleId: UUID) async throws -> [MemoryPinItem]
    func addMemoryPin(coupleId: UUID, pin: MemoryPinItem) async throws
    func updateMemoryPin(coupleId: UUID, pin: MemoryPinItem) async throws
    func saveMemoryPinGallery(coupleId: UUID, pin: MemoryPinItem, expectedRevision: Int?, operationId: UUID) async throws -> MemoryPinItem
    func updateMemoryPinMedia(pinId: UUID, mediaId: UUID?) async throws
    func deleteMemoryPin(id: UUID) async throws
    func deleteMemoryPin(id: UUID, expectedRevision: Int) async throws
    func fetchLetters(coupleId: UUID) async throws -> [LetterItem]
    func scheduleLetter(coupleId: UUID, letter: LetterItem, saveAsDraft: Bool) async throws -> UUID
    func cancelLetter(letterId: UUID) async throws
    func readLetter(letterId: UUID) async throws -> LetterItem
    func redeemVoucher(letterId: UUID) async throws

    // V1.3 Activities
    func fetchActiveDuoSession(coupleId: UUID) async throws -> DuoSessionItem?
    func createDuoSession(coupleId: UUID, prompt: String?) async throws -> DuoSessionItem
    func submitDuoPhoto(sessionId: UUID, mediaId: UUID) async throws -> DuoSessionItem
    func cancelDuoSession(sessionId: UUID) async throws
    func fetchSavedPlaces() async throws -> [SavedPlaceItem]
    func savePlace(coupleId: UUID, place: SavedPlaceItem) async throws
    func deleteSavedPlace(id: UUID) async throws
    func fetchSavedPlaces(coupleId: UUID) async throws -> [SavedPlaceItem]
    func createSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws
    func updateSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws
    func deleteSavedPlace(coupleId: UUID, id: UUID) async throws
    func fetchCalendarEvents(coupleId: UUID) async throws -> [CalendarEventItem]
    func fetchAnniversaryMediaAttachments(coupleId: UUID, eventId: UUID?, counterDay: Int?) async throws -> [AnniversaryMediaAttachmentItem]
    func addAnniversaryMediaAttachment(coupleId: UUID, eventId: UUID?, counterDay: Int?, mediaId: UUID) async throws
    func removeAnniversaryMediaAttachment(coupleId: UUID, eventId: UUID?, counterDay: Int?, mediaId: UUID) async throws
    func addCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws
    func updateCalendarEvent(coupleId: UUID, event: CalendarEventItem) async throws
    func deleteCalendarEvent(id: UUID) async throws
    func updateCalendarRSVP(eventId: UUID, status: String) async throws
    func fetchSharedLists(coupleId: UUID) async throws -> [SharedListItem]
    func upsertSharedListItem(coupleId: UUID, item: SharedListItem) async throws
    func updateSharedListItem(
        coupleId: UUID,
        itemId: UUID,
        expected: SharedListItem,
        title: String,
        category: String,
        note: String?
    ) async throws -> SharedListItem
    func deleteSharedListItem(coupleId: UUID, id: UUID) async throws
    func fetchSharedFund(coupleId: UUID) async throws -> [SharedFundEntryItem]
    func addFundEntry(coupleId: UUID, entry: SharedFundEntryItem) async throws

    // Fun Hub & Mini-Games
    func fetchDailyQuestion(coupleId: UUID, date: Date) async throws -> DailyQuestionReveal
    func submitDailyAnswer(coupleId: UUID, questionId: Int, date: Date, answer: String) async throws -> DailyQuestionReveal
    func getOrCreateGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO
    func resetGameSession(coupleId: UUID, gameType: String) async throws -> GameSessionDTO
    func updateGameState(sessionId: UUID, publicState: [String: String]?, nextTurnUserId: UUID?, roundNumber: Int?, winnerUserId: UUID?, status: String?) async throws -> GameSessionDTO
    func fetchGameMoves(sessionId: UUID, round: Int?) async throws -> [GameMoveRecord]
    func submitGameMove(sessionId: UUID, round: Int, moveIndex: Int, payload: [String: String]) async throws -> Bool
    func fetchGameRoundReveal(sessionId: UUID, round: Int) async throws -> GameRoundRevealDTO
}

public extension BackendGatewayProtocol {
    func fetchLinkedMessage(coupleId: UUID, id: UUID) async throws -> ChatMessageItem? {
        try await fetchMessages(coupleId: coupleId, afterSeq: 0, limit: 150).first { $0.id == id }
    }
    func restoreAuthSession() async -> AuthSessionInfo? { nil }
    func fetchAlbumMomentsPage(coupleId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult {
        let items = try await fetchMoments(coupleId: coupleId, limit: limit)
        let filtered: [MomentItem]
        if let beforeCreatedAt {
            filtered = items.filter {
                if $0.createdAt != beforeCreatedAt { return $0.createdAt < beforeCreatedAt }
                if let beforeId { return $0.id.uuidString < beforeId.uuidString }
                return false
            }
        } else {
            filtered = items
        }
        return MomentPageResult(items: Array(filtered.prefix(limit)), hasMore: filtered.count > limit, unseenTotalCount: 0)
    }
    func fetchPartnerMomentSummary(coupleId: UUID) async throws -> PartnerMomentSummary {
        PartnerMomentSummary(totalCount: 0, photoCount: 0, videoCount: 0)
    }
    func fetchMediaThumbnailData(mediaId: UUID) async throws -> Data {
        try await fetchMediaData(mediaId: mediaId)
    }
    func fetchOwnMomentsPage(coupleId: UUID, senderId: UUID, beforeCreatedAt: Date?, beforeId: UUID?, limit: Int) async throws -> MomentPageResult {
        MomentPageResult(items: [], hasMore: false, unseenTotalCount: 0)
    }
    func fetchRecentTouches(coupleId: UUID, limit: Int) async throws -> [TouchEventItem] { [] }
    func fetchSavedPlaces(coupleId: UUID) async throws -> [SavedPlaceItem] { try await fetchSavedPlaces() }
    func createSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws { try await savePlace(coupleId: coupleId, place: place) }
    func updateSavedPlace(coupleId: UUID, place: SavedPlaceItem) async throws { try await savePlace(coupleId: coupleId, place: place) }
    func deleteSavedPlace(coupleId: UUID, id: UUID) async throws { try await deleteSavedPlace(id: id) }
}
