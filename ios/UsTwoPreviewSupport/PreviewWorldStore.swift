#if USTWO_PREVIEW
import Foundation
import UIKit

public enum PreviewRole: String, CaseIterable, Sendable {
    case an
    case binh

    public var displayName: String { self == .an ? "An" : "Bình" }
    public var fullLabel: String { self == .an ? "An (A)" : "Bình (B)" }
    public var userId: UUID {
        self == .an
            ? UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
            : UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    }
    public var partner: PreviewRole { self == .an ? .binh : .an }
}

public enum PreviewScenario: String, CaseIterable, Identifiable, Sendable {
    case paired = "Đã ghép đầy đủ (chuẩn V6)"
    case longHistory125 = "Lịch sử dài (125+ ảnh đối phương)"
    case momentsPartnerOnly = "Khoảnh khắc: Chỉ người kia"
    case momentsMineOnly = "Khoảnh khắc: Chỉ của bạn"
    case momentsLongCaption = "Khoảnh khắc: Chú thích dài"
    case moments45Unseen = "Khoảnh khắc: 45 chưa xem"
    case moments125Unseen = "Khoảnh khắc: 125 chưa xem"
    case c21VideoPlaying = "C21: Video đang phát"
    case c21VideoSilent = "C21: Video không có âm thanh"
    case c21VideoLoading = "C21: Video tải chậm"
    case c21VideoLoadFailure = "C21: Lỗi tải video"
    case c21VideoOffline = "C21: Video ngoại tuyến"
    case c21VideoLongCaption = "C21: Video chú thích dài"
    case c21VideoRecalled = "C21: Video đã thu hồi"
    case t07StickerPicker = "T07: Chọn nhãn dán"
    case t08Recording = "T08: Đang ghi âm"
    case t08Playback = "T08: Nghe lại tại giây 5"
    case t09MediaPicker = "T09: Chọn ảnh & video"
    case t10PhotoComposer = "T10A: Soạn ảnh một lần"
    case t10VideoComposer = "T10B: Soạn video 12 giây"
    case firstTime = "Lần đầu đăng nhập"
    case pendingConfirm = "Chờ xác nhận ghép đôi"
    case emptyPhotos = "Chưa có ảnh"
    case manyMessages = "Nhiều tin nhắn (40+)"
    case offlineSelf = "Mất mạng vai hiện tại"
    case slowNetwork = "Mạng chậm (1.2s)"
    case failOnce = "Gửi lỗi một lần rồi thành công"
    case deniedPermissions = "Bị từ chối quyền GPS/Cam"
    case staleGPS = "GPS cũ (>1 giờ)"
    case lowBattery = "Pin yếu (9%)"
    case disconnected = "Ngắt ghép đôi"

    public var id: String { rawValue }
}

/// Loads real bundled Hanoi lifestyle preview photos from PreviewAssets.xcassets (ONLY compiled into UsTwoPreview!).
/// Falls back cleanly to calm warm solid cards if an asset is missing in unit tests.
public enum PreviewAssetFactory {
    public static let timelineAssetNames: [String] = [
        "preview_photo_house",
        "preview_photo_bougainvillea",
        "preview_photo_bicycle",
        "preview_photo_cat_nap",
        "preview_photo_coffee"
    ]

    public static func loadBundledJPEG(named name: String, quality: CGFloat = 0.85) -> Data? {
        guard let image = UIImage(named: name) else { return nil }
        return image.jpegData(compressionQuality: quality)
    }

    public static func makeSamplePhoto(index: Int, title: String, isLandscape: Bool = false) -> Data {
        let name = timelineAssetNames[abs(index) % timelineAssetNames.count]
        if let realData = loadBundledJPEG(named: name) {
            return realData
        }
        // Minimal fallback for headless XCTest without asset bundle
        let size = isLandscape ? CGSize(width: 720, height: 480) : CGSize(width: 600, height: 600)
        let palette: [UIColor] = [
            UIColor(red: 0.89, green: 0.78, blue: 0.56, alpha: 1),
            UIColor(red: 0.85, green: 0.52, blue: 0.62, alpha: 1),
            UIColor(red: 0.79, green: 0.70, blue: 0.55, alpha: 1),
            UIColor(red: 0.78, green: 0.56, blue: 0.40, alpha: 1),
            UIColor(red: 0.69, green: 0.51, blue: 0.39, alpha: 1)
        ]
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            palette[abs(index) % palette.count].setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        return img.jpegData(compressionQuality: 0.82) ?? Data()
    }

    public static func avatarData(for role: PreviewRole) -> Data? {
        loadBundledJPEG(named: role == .an ? "preview_avatar_an" : "preview_avatar_binh", quality: 0.84)
    }

    public static func coupleCoverData() -> Data? {
        loadBundledJPEG(named: "preview_cover_sunset", quality: 0.85)
    }

    public static func cameraViewfinderCatData() -> Data? {
        loadBundledJPEG(named: "preview_camera_cat", quality: 0.86)
    }

    public static func c21VideoFixture(hasAudio: Bool) -> Data? {
        let name = hasAudio ? "C21PreviewVideoWithAudio" : "C21PreviewVideoSilent"
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp4") else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }
}

/// Consistent local in-memory actor store for BOTH An (A) and Bình (B) in Preview mode (V6 Section 4 & 7).
/// Enforces per-role privacy, independent couple cover, real avatars, per-viewer seen IDs,
/// real 30s mutual Miss matching, and TTL simultaneous touch presence!
public actor PreviewWorldStore {
    public let coupleId = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
    public let clock: FixedClock

    public var activeRole: PreviewRole = .an
    public var autoReplyEnabled: Bool = false
    public var offlineRoles: Set<PreviewRole> = []
    public var slowNetworkEnabled: Bool = false
    public var failNextSendOnce: Bool = false
    public var simulatedPermissionsDenied: Bool = false
    public var staleLocationMode: Bool = false
    public var lowBatteryMode: Bool = false

    // Shared & per-role state
    public var coupleStatus: String = "active"
    public var pairVersion: Int = 1
    public var relationshipName: String = "An & Bình"
    public var startDate: Date?
    public var dayCounterLabel: String = CoupleCalendarMath.defaultCounterLabel
    public var timezone: String = "Asia/Ho_Chi_Minh"
    public var confirmedRoles: Set<PreviewRole> = [.an, .binh]
    public var avatarMediaByRole: [PreviewRole: UUID] = [:]
    public var coupleCoverMediaId: UUID?

    public var sharingByRole: [PreviewRole: SharingSettingsDTO] = [:]
    public var overridesByRole: [PreviewRole: ViewerOverrideItem] = [:]
    public var fieldsByRole: [PreviewRole: [ProfileFieldItem]] = [:]
    public var privateNotesByRole: [PreviewRole: [PrivateNoteItem]] = [:]
    public var statusByRole: [PreviewRole: PartnerStatusDTO] = [:]
    public var locationByRole: [PreviewRole: (lat: Double, lng: Double, acc: Double, place: String, measuredAt: Date, mode: LocationSharingMode, liveExp: Date?)] = [:]

    public var mediaBlobs: [UUID: Data] = [:]
    public var mediaThumbnailBlobs: [UUID: Data] = [:]
    public var unavailableFullMediaIds: Set<UUID> = []
    public var moments: [MomentItem] = []
    public var seenMomentIdsByRole: [PreviewRole: Set<UUID>] = [:]
    public var messages: [ChatMessageItem] = []
    public var seqCounter: Int64 = 0

    // Real 30s mutual Miss tracking & TTL simultaneous touch presence (Section 7.1)
    public struct PreviewTouchRecord: Sendable {
        public let id: UUID
        public let sender: PreviewRole
        public let clientEventId: String
        public let kind: String
        public let note: String?
        public let createdAt: Date
        public var matched: Bool
    }
    public var touchEvents: [PreviewTouchRecord] = []
    public var touchPresenceExpiryByRole: [PreviewRole: Date] = [:]

    public var strokes: [DrawingStrokeItem] = []
    public var journal: [JournalEntryItem] = []
    public var memoryPins: [MemoryPinItem] = []
    public var letters: [LetterItem] = []
    public var savedPlacesByRole: [PreviewRole: [SavedPlaceItem]] = [:]
    public var savedPlaces: [SavedPlaceItem] = []
    public var calendarEvents: [CalendarEventItem] = []
    public var sharedLists: [SharedListItem] = []
    public var fundEntries: [SharedFundEntryItem] = []

    public var coinBalance: Int = 160
    public var coinLedgerKeys: Set<String> = []
    public var coinLedgerEntries: [CoinLedgerEntryItem] = []
    public var roomPlacements: [RoomPlacementItem] = []
    public var roomFramedMomentId: UUID?
    public var roomOwned: Set<String> = ["bed_linen", "sofa_cream", "table_oak", "frame_wall"]
    public var pet = VirtualPetState(species: "cat", name: "Mơ", stage: 2, xp: 145, happiness: 88, fullness: 82, cleanliness: 90, isSleeping: true, equippedOutfit: "outfit_scarf")
    public var loveTree = LoveTreeState(level: 3, growthPoints: 240, isBlooming: true, attachedMomentIds: [])
    public var dailyAnswers: [PreviewRole: String] = [:]
    public var secretGameChoices: [String: [PreviewRole: String]] = [:]
    public var gamePayloadsByRound: [String: [PreviewRole: [String: String]]] = [:]
    public var gameSessionsByType: [String: GameSessionDTO] = [:]
    public var gameMovesBySession: [UUID: [GameMoveRecord]] = [:]
    public var activeDuoSession: DuoSessionItem?
    public var consumedOneTimeMessageIds: Set<UUID> = []
    public var companionGrantsByRole: [PreviewRole: [CompanionGrantDTO]] = [:]

    private var autoReplyTask: Task<Void, Never>?

    public init(baseDate: Date? = nil) {
        let resolvedBase = baseDate ?? Self.defaultV6SeedDate()
        self.clock = FixedClock(resolvedBase)
        Task { await self.resetToSeed() }
    }

    /// Deterministic V6 morning time (08:22 Asia/Ho_Chi_Minh) so 08:05 / 08:08 / 08:12 / 08:16 / 08:20 render identically to mockup 01-Trang-chu.png!
    public static func defaultV6SeedDate() -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let today = cal.dateComponents([.year, .month, .day], from: Date())
        var comps = DateComponents()
        comps.year = today.year
        comps.month = today.month
        comps.day = today.day
        comps.hour = 8
        comps.minute = 22
        comps.second = 0
        return cal.date(from: comps) ?? Date()
    }

    public func setActiveRole(_ role: PreviewRole) {
        activeRole = role
        savedPlaces = savedPlacesByRole[role] ?? []
    }

    public func cancelPendingTasks() {
        autoReplyTask?.cancel()
        autoReplyTask = nil
    }

    public func resetToSeed(scenario: PreviewScenario = .paired) {
        cancelPendingTasks()
        let base = Self.defaultV6SeedDate()
        clock.set(base)
        offlineRoles = []
        slowNetworkEnabled = false
        mediaThumbnailBlobs = [:]
        unavailableFullMediaIds = []
        failNextSendOnce = false
        simulatedPermissionsDenied = false
        staleLocationMode = false
        lowBatteryMode = false
        autoReplyEnabled = false
        touchEvents = []
        touchPresenceExpiryByRole = [:]

        coupleStatus = "active"
        pairVersion = 1
        relationshipName = "An & Bình"
        // 313 days together (Day 1 = startDate -> -312 days)
        startDate = Calendar.current.date(byAdding: .day, value: -312, to: base)
        dayCounterLabel = CoupleCalendarMath.defaultCounterLabel
        timezone = "Asia/Ho_Chi_Minh"
        confirmedRoles = [.an, .binh]

        sharingByRole = [
            .an: SharingSettingsDTO(locationMode: .live, locationPrecision: .precise, shareBattery: true, shareCharging: false, shareActivity: true, shareLastActive: true, shareReadReceipts: true, allowWidgetPhotos: true, notifyPreview: false, quietHoursStart: "23:00", quietHoursEnd: "07:00", mutedTypes: []),
            .binh: SharingSettingsDTO(locationMode: .smart, locationPrecision: .precise, shareBattery: true, shareCharging: true, shareActivity: false, shareLastActive: true, shareReadReceipts: true, allowWidgetPhotos: true, notifyPreview: false, quietHoursStart: nil, quietHoursEnd: nil, mutedTypes: [])
        ]

        // Natural names matching V6 mockups ("Bình" and "An") — user can still customize nicknames in Profile!
        overridesByRole = [
            .an: ViewerOverrideItem(partnerNickname: nil, selfPronoun: "Anh", partnerPronoun: "Em", partnerAccentHex: "#8B1125", homeCardOrder: ["moment", "mini_map", "memory", "room"], hiddenHomeCards: [], hideV2World: false, customPartnerAvatarMediaId: nil),
            .binh: ViewerOverrideItem(partnerNickname: nil, selfPronoun: "Em", partnerPronoun: "Anh", partnerAccentHex: "#8B1125", homeCardOrder: ["moment", "mini_map", "memory", "room"], hiddenHomeCards: [], hideV2World: false, customPartnerAvatarMediaId: nil)
        ]

        fieldsByRole = [
            .an: [
                ProfileFieldItem(id: UUID(), fieldKey: "food", fieldLabel: "Món yêu thích", fieldValue: "Phở tái nạm ít hành", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "size", fieldLabel: "Size áo", fieldValue: "L (form rộng)", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "secret_budget", fieldLabel: "Ngân sách quà sinh nhật", fieldValue: "2.500.000đ (riêng tư)", isShared: false)
            ],
            .binh: [
                ProfileFieldItem(id: UUID(), fieldKey: "drink", fieldLabel: "Đồ uống hay gọi", fieldValue: "Cà phê sữa đá ít sữa", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "hobby", fieldLabel: "Sở thích", fieldValue: "Chụp ảnh phim, vẽ màu nước", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "private_wish", fieldLabel: "Ghi chú riêng của Bình", fieldValue: "Bí mật không chia sẻ", isShared: false)
            ]
        ]

        privateNotesByRole = [
            .an: [PrivateNoteItem(id: UUID(), ownerId: PreviewRole.an.userId, title: "Ý tưởng quà kỷ niệm 1 năm", body: "Đặt bánh kem vị dâu + in album ảnh Hồ Tây (chỉ An thấy).", updatedAt: base.addingTimeInterval(-7200))],
            .binh: [PrivateNoteItem(id: UUID(), ownerId: PreviewRole.binh.userId, title: "Món muốn nấu bất ngờ cho An", body: "Tập nấu bún thang cuối tuần tới (chỉ Bình thấy).", updatedAt: base.addingTimeInterval(-3600))]
        ]

        statusByRole = [
            .an: PartnerStatusDTO(preset: .headingHome, customText: "Đang trên đường qua quán", moodEmoji: nil, expiresAt: base.addingTimeInterval(7200), batteryLevel: 76, isCharging: false, batteryMeasuredAt: base.addingTimeInterval(-180), activityLabel: "Đi bộ", lastActiveAt: base, updatedAt: base),
            .binh: PartnerStatusDTO(preset: .free, customText: "Đang ở quán cà phê", moodEmoji: nil, expiresAt: base.addingTimeInterval(7200), batteryLevel: 64, isCharging: true, batteryMeasuredAt: base.addingTimeInterval(-120), activityLabel: "Ngồi yên", lastActiveAt: base.addingTimeInterval(-120), updatedAt: base.addingTimeInterval(-120))
        ]

        // Hanoi West Lake / Trúc Bạch preview coordinates matching mockup 02-Ban-do.png (~1.2 km apart, 12 mins left live!)
        locationByRole = [
            .an: (21.0384, 105.8336, 12.0, "Ba Đình", base.addingTimeInterval(-60), .live, base.addingTimeInterval(12 * 60)),
            .binh: (21.0458, 105.8422, 18.0, "Gần Trúc Bạch", base.addingTimeInterval(-120), .smart, nil)
        ]

        // Seed real avatars & independent sunset couple cover
        mediaBlobs = [:]
        avatarMediaByRole = [:]
        if let anData = PreviewAssetFactory.avatarData(for: .an) {
            let id = UUID(uuidString: "a0000001-0000-0000-0000-000000000001")!
            mediaBlobs[id] = anData
            avatarMediaByRole[.an] = id
        }
        if let binhData = PreviewAssetFactory.avatarData(for: .binh) {
            let id = UUID(uuidString: "a0000002-0000-0000-0000-000000000002")!
            mediaBlobs[id] = binhData
            avatarMediaByRole[.binh] = id
        }
        if let coverData = PreviewAssetFactory.coupleCoverData() {
            let id = UUID(uuidString: "c0000001-0000-0000-0000-000000000001")!
            mediaBlobs[id] = coverData
            coupleCoverMediaId = id
        }

        // Exact V6-02 Seed:
        // 5 incoming partner (Bình -> An) moments at 08:05, 08:08, 08:12, 08:16, 08:20
        // - 08:05 house (seen)
        // - 08:08 bougainvillea (seen)
        // - 08:12 bicycle (UNSEEN)
        // - 08:16 cat_nap (UNSEEN)
        // - 08:20 coffee ("Cà phê sáng nè") -> starts selected, becomes seen after 1s -> leaving exact "2 ảnh chưa xem ›"!
        moments = []
        messages = []
        seqCounter = 0
        seenMomentIdsByRole = [.an: [], .binh: []]

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timezone) ?? .current
        let dayComps = cal.dateComponents([.year, .month, .day], from: base)
        func todayAt(_ h: Int, _ m: Int) -> Date {
            var c = dayComps
            c.hour = h
            c.minute = m
            c.second = 0
            return cal.date(from: c) ?? base
        }

        let v6PartnerSeed: [(id: String, h: Int, m: Int, assetIdx: Int, caption: String, seenByAn: Bool)] = [
            ("10000000-0000-0000-0000-000000000805", 8, 5, 0, "Nắng sớm qua ô cửa xanh", true),
            ("10000000-0000-0000-0000-000000000808", 8, 8, 1, "Hoa giấy nở rực góc phố", true),
            ("10000000-0000-0000-0000-000000000812", 8, 12, 2, "Chiếc xe đạp trước ngõ quen", false),
            ("10000000-0000-0000-0000-000000000816", 8, 16, 3, "Mèo cam ngủ say nắng sáng", false),
            ("10000000-0000-0000-0000-000000000820", 8, 20, 4, "Cà phê sáng nè", false)
        ]

        var coffeeMomentId = UUID()
        var coffeeMessageId = UUID()
        var coffeeMediaId = UUID()

        for item in v6PartnerSeed {
            let momId = UUID(uuidString: item.id)!
            let mid = UUID()
            let data = PreviewAssetFactory.makeSamplePhoto(index: item.assetIdx, title: item.caption, isLandscape: false)
            mediaBlobs[mid] = data
            let ts = todayAt(item.h, item.m)
            let mom = MomentItem(
                id: momId, coupleId: coupleId, senderId: PreviewRole.binh.userId, mediaId: mid,
                caption: item.caption, allowWidget: true, recalledAt: nil, createdAt: ts,
                localThumbnailData: data, isSeenByViewer: item.seenByAn
            )
            moments.append(mom)
            if item.seenByAn {
                seenMomentIdsByRole[.an, default: []].insert(momId)
            }
            if item.m == 20 {
                coffeeMomentId = momId
                coffeeMediaId = mid
            } else {
                // Linked chat message for earlier moments (outside bottom of chat viewport, resolvable by moment_id!)
                seqCounter += 1
                messages.append(ChatMessageItem(
                    id: UUID(), seq: seqCounter, clientMessageId: "seed-mom-\(item.h)\(item.m)",
                    coupleId: coupleId, senderId: PreviewRole.binh.userId, kind: "moment",
                    body: item.caption, mediaId: mid, momentId: momId, replyToMessageId: nil,
                    stickerKey: nil, isPinned: false, isFavorite: false, isOneTime: false,
                    disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil, editedAt: nil,
                    recalledAt: nil, reactions: [:], deliveryState: .read, createdAt: ts
                ))
            }
        }

        // Add 2 own (An -> Bình) photos from yesterday so Album has both roles AND Home strictly filters partner-only!
        let yesterday = base.addingTimeInterval(-86400)
        for (i, cap) in [(0, "Chiều qua đi ngang Hồ Tây"), (2, "Góc phố quen sau giờ làm")] {
            let mid = UUID()
            let data = PreviewAssetFactory.makeSamplePhoto(index: i, title: cap, isLandscape: false)
            mediaBlobs[mid] = data
            let momId = UUID()
            moments.append(MomentItem(
                id: momId, coupleId: coupleId, senderId: PreviewRole.an.userId, mediaId: mid,
                caption: cap, allowWidget: true, recalledAt: nil,
                createdAt: yesterday.addingTimeInterval(Double(i * 1800)),
                localThumbnailData: data
            ))
        }
        moments.sort { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }

        // Seed natural V6 conversation matching mockup 04-Chat.png at bottom of chat!
        let coffeeTs = todayAt(8, 20)
        seqCounter += 1
        coffeeMessageId = UUID(uuidString: "20000000-0000-0000-0000-000000000820")!
        messages.append(ChatMessageItem(
            id: coffeeMessageId, seq: seqCounter, clientMessageId: "seed-mom-0820",
            coupleId: coupleId, senderId: PreviewRole.binh.userId, kind: "moment",
            body: "Cà phê sáng nè", mediaId: coffeeMediaId, momentId: coffeeMomentId,
            replyToMessageId: nil, stickerKey: nil, isPinned: true, isFavorite: true, isOneTime: false,
            disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil, editedAt: nil,
            recalledAt: nil, reactions: [:], deliveryState: .read, createdAt: coffeeTs
        ))

        seqCounter += 1
        messages.append(ChatMessageItem(
            id: UUID(), seq: seqCounter, clientMessageId: "seed-v6-reply-1",
            coupleId: coupleId, senderId: PreviewRole.an.userId, kind: "text",
            body: "Quán hôm trước hả em?", mediaId: nil, momentId: nil,
            replyToMessageId: coffeeMessageId, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
            editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .read,
            createdAt: coffeeTs.addingTimeInterval(45)
        ))

        seqCounter += 1
        messages.append(ChatMessageItem(
            id: UUID(), seq: seqCounter, clientMessageId: "seed-v6-binh-1",
            coupleId: coupleId, senderId: PreviewRole.binh.userId, kind: "text",
            body: "Dạ, vẫn bàn cạnh cửa sổ", mediaId: nil, momentId: nil,
            replyToMessageId: nil, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
            editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .read,
            createdAt: coffeeTs.addingTimeInterval(90)
        ))

        seqCounter += 1
        messages.append(ChatMessageItem(
            id: UUID(), seq: seqCounter, clientMessageId: "seed-v6-voice-1",
            coupleId: coupleId, senderId: PreviewRole.binh.userId, kind: "voice",
            body: "0:08", mediaId: nil, momentId: nil,
            replyToMessageId: nil, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
            editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .read,
            createdAt: coffeeTs.addingTimeInterval(105)
        ))

        seqCounter += 1
        messages.append(ChatMessageItem(
            id: UUID(), seq: seqCounter, clientMessageId: "seed-v6-an-final",
            coupleId: coupleId, senderId: PreviewRole.an.userId, kind: "text",
            body: "Đợi anh 10 phút nha", mediaId: nil, momentId: nil,
            replyToMessageId: nil, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
            editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .read,
            createdAt: coffeeTs.addingTimeInterval(130)
        ))

        // Seed saved places & memory pins around West Lake / Hanoi
        savedPlacesByRole = [
            .an: [
                SavedPlaceItem(id: UUID(uuidString: "a1000001-0000-0000-0000-000000000001")!, name: "Nhà", latitude: 21.0384, longitude: 105.8336, radiusMeters: 150, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
                SavedPlaceItem(id: UUID(uuidString: "a1000001-0000-0000-0000-000000000002")!, name: "Trường học", latitude: 21.0250, longitude: 105.8400, radiusMeters: 200, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
                SavedPlaceItem(id: UUID(uuidString: "a1000001-0000-0000-0000-000000000003")!, name: "Quán cà phê", latitude: 21.0458, longitude: 105.8422, radiusMeters: 100, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil)
            ],
            .binh: [
                SavedPlaceItem(id: UUID(uuidString: "b1000001-0000-0000-0000-000000000001")!, name: "Nhà", latitude: 21.0520, longitude: 105.8300, radiusMeters: 150, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
                SavedPlaceItem(id: UUID(uuidString: "b1000001-0000-0000-0000-000000000002")!, name: "Công ty", latitude: 21.0458, longitude: 105.8422, radiusMeters: 200, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
                SavedPlaceItem(id: UUID(uuidString: "b1000001-0000-0000-0000-000000000003")!, name: "Thư viện", latitude: 21.0310, longitude: 105.8520, radiusMeters: 100, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil)
            ]
        ]
        activeRole = .an
        savedPlaces = savedPlacesByRole[.an] ?? []

        memoryPins = [
            MemoryPinItem(id: UUID(), title: "Quán cà phê góc phố cổ", note: "Buổi sáng hoa giấy nở rực", status: "visited", latitude: 21.0458, longitude: 105.8422, visitedDate: startDate),
            MemoryPinItem(id: UUID(), title: "Hoàng hôn Hồ Tây", note: "Chiều ngồi cạnh nhau nhìn mặt trời lặn", status: "visited", latitude: 21.0520, longitude: 105.8260, visitedDate: base.addingTimeInterval(-86400 * 14)),
            MemoryPinItem(id: UUID(), title: "Đà Lạt kỷ niệm 1 năm", note: "Dự định tháng sau đi cùng nhau", status: "planned", latitude: 11.9404, longitude: 108.4583, visitedDate: nil)
        ]

        // Seed 5 journal memories
        var seededJournal: [JournalEntryItem] = []
        let journalTitles = [
            "Quán cũ, bàn cạnh cửa sổ",
            "Chiều hoàng hôn bên Hồ Tây",
            "Góc phố vàng và giàn hoa giấy",
            "Buổi sáng cuối tuần không vội",
            "Lần đầu gặp con mèo cam ở ngõ nhỏ"
        ]
        for i in 0..<journalTitles.count {
            let author: PreviewRole = (i % 2 == 0) ? .binh : .an
            let entryDate = base.addingTimeInterval(Double(-(i + 1)) * 86400.0 * 9.0)
            let mediaId: UUID? = moments.indices.contains(i) ? moments[i].mediaId : nil
            let place: String? = savedPlaces.isEmpty ? nil : savedPlaces[i % savedPlaces.count].name
            seededJournal.append(JournalEntryItem(
                id: UUID(), authorId: author.userId, title: journalTitles[i],
                entryDate: entryDate,
                body: "Hai đứa cùng đi dạo, uống cà phê sữa đá và chụp lại vài khung hình thật bình yên để cất vào UsTwo.",
                mediaId: mediaId, placeName: place, isReference: true
            ))
        }
        journal = seededJournal

        // Seed 4 letters (2 unread incoming for An -> badge "2" on Tab 5 Hai đứa!)
        letters = [
            LetterItem(id: UUID(), senderId: PreviewRole.binh.userId, recipientId: PreviewRole.an.userId, letterType: "love_letter", status: "delivered", title: "Cảm ơn anh vì những buổi chiều thật yên", openWhenPrompt: nil, body: "Anh An ơi,\n\nCó những ngày bận rộn đến quên cả giờ ăn, nhưng chỉ cần thấy một tấm ảnh nhỏ anh gửi hay dòng tin nhắn hỏi han ngắn gọn là lòng em lại dịu xuống ngay.\n\nCảm ơn anh vì luôn kiên nhẫn và luôn chờ em ở bàn quen cạnh cửa sổ. Mình cứ đi thật chậm và thật bền bên nhau như thế này nhé.", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-14400)),
            LetterItem(id: UUID(), senderId: PreviewRole.an.userId, recipientId: PreviewRole.binh.userId, letterType: "love_letter", status: "draft", title: "Nháp thư kỷ niệm 1 năm (chỉ An thấy)", openWhenPrompt: nil, body: "Bản nháp riêng của An, Bình không bao giờ thấy trước khi gửi.", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-3600)),
            LetterItem(id: UUID(), senderId: PreviewRole.an.userId, recipientId: PreviewRole.binh.userId, letterType: "time_capsule", status: "scheduled", title: "Hộp thời gian mở sau 2 giờ nữa", openWhenPrompt: nil, body: "Chúc mừng em đã vượt qua tuần thi thật xuất sắc! Tua thời gian +2 giờ trong Bảng điều khiển để mở thử.", unlockAt: base.addingTimeInterval(7200), displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-1800)),
            LetterItem(id: UUID(), senderId: PreviewRole.binh.userId, recipientId: PreviewRole.an.userId, letterType: "voucher", status: "delivered", title: "Phiếu mời 1 chầu cà phê sữa đá & bánh ngọt", openWhenPrompt: nil, body: "Đổi 1 lần duy nhất bất cứ khi nào anh thấy mệt!", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-86400))
        ]

        // Calendar, Lists & Fund
        calendarEvents = [
            CalendarEventItem(id: UUID(), title: "Cà phê sáng bàn cạnh cửa sổ", notes: "Quán quen gần Trúc Bạch", placeName: "Trúc Bạch", startsAt: base.addingTimeInterval(3600), endsAt: base.addingTimeInterval(7200), eventKind: "date", rsvpStatus: "accepted"),
            CalendarEventItem(id: UUID(), title: "Đạp xe vòng Hồ Tây cuối tuần", notes: "Đi tầm 4h30 chiều đón hoàng hôn", placeName: "Đường Thanh Niên", startsAt: base.addingTimeInterval(86400 * 2), endsAt: base.addingTimeInterval(86400 * 2 + 7200), eventKind: "date", rsvpStatus: "pending"),
            CalendarEventItem(id: UUID(), title: "Kỷ niệm 365 ngày bên nhau", notes: "Chuyến đi Đà Lạt", placeName: "Đà Lạt", startsAt: base.addingTimeInterval(86400 * 53), endsAt: base.addingTimeInterval(86400 * 55), eventKind: "anniversary", rsvpStatus: "accepted"),
            CalendarEventItem(id: UUID(), title: "Khoảng rảnh tối thứ 6", notes: "Cả hai đều rảnh sau 19h", placeName: nil, startsAt: base.addingTimeInterval(86400 * 3), endsAt: base.addingTimeInterval(86400 * 3 + 10800), eventKind: "free_slot", rsvpStatus: "accepted")
        ]

        sharedLists = [
            SharedListItem(id: UUID(), category: "eat", title: "Cà phê ven hồ", note: "Ngắm hoàng hôn, chọn bàn ngoài trời.", isCompleted: false),
            SharedListItem(id: UUID(), category: "play", title: "Đạp xe Hồ Tây", note: "Sáng Chủ nhật.", isCompleted: false),
            SharedListItem(id: UUID(), category: "movie", title: "Xem phim cuối tuần", note: "Chọn suất tối.", isCompleted: false),
            SharedListItem(id: UUID(), category: "gift", title: "Mua hoa", note: "Hoa tulip màu hồng.", isCompleted: true)
        ]

        fundEntries = [
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.an.userId, entryType: "deposit", amountVnd: 500_000, category: "Đóng quỹ tháng", note: "An góp quỹ hẹn hò", entryDate: base.addingTimeInterval(-86400 * 5)),
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.binh.userId, entryType: "deposit", amountVnd: 500_000, category: "Đóng quỹ tháng", note: "Bình góp quỹ hẹn hò", entryDate: base.addingTimeInterval(-86400 * 5)),
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.an.userId, entryType: "expense", amountVnd: 145_000, category: "Hẹn hò", note: "Cà phê sáng & bánh croissant", entryDate: base.addingTimeInterval(-86400 * 2))
        ]

        roomPlacements = [
            RoomPlacementItem(itemCode: "bed_linen", x: 0.76, y: 0.68),
            RoomPlacementItem(itemCode: "sofa_cream", x: 0.30, y: 0.68),
            RoomPlacementItem(itemCode: "table_oak", x: 0.54, y: 0.88),
            RoomPlacementItem(itemCode: "frame_wall", x: 0.80, y: 0.30)
        ]
        roomFramedMomentId = moments.first?.id
        coinBalance = 160
        coinLedgerKeys = []
        coinLedgerEntries = [
            CoinLedgerEntryItem(id: UUID(), delta: 100, reason: "Khởi đầu thế giới chung", createdAt: base.addingTimeInterval(-86400 * 3)),
            CoinLedgerEntryItem(id: UUID(), delta: 35, reason: "Hoàn thành câu hỏi ngày", createdAt: base.addingTimeInterval(-86400)),
            CoinLedgerEntryItem(id: UUID(), delta: 25, reason: "Tưới cây tình yêu", createdAt: base.addingTimeInterval(-3600 * 12))
        ]
        dailyAnswers = [:]
        secretGameChoices = [:]
        gamePayloadsByRound = [:]
        activeDuoSession = nil
        consumedOneTimeMessageIds = []
        companionGrantsByRole = [
            .an: [
                CompanionGrantDTO(id: UUID(), companionType: "widgetkit", deviceLabel: "iPhone XS (Mô phỏng)", isActive: true, lastUsedAt: base.addingTimeInterval(-300), expiresAt: base.addingTimeInterval(86400 * 90)),
                CompanionGrantDTO(id: UUID(), companionType: "notify", deviceLabel: "UsTwo Notify PWA (Mô phỏng)", isActive: true, lastUsedAt: base.addingTimeInterval(-120), expiresAt: base.addingTimeInterval(86400 * 90))
            ],
            .binh: [
                CompanionGrantDTO(id: UUID(), companionType: "scriptable", deviceLabel: "Scriptable (Mô phỏng)", isActive: true, lastUsedAt: base.addingTimeInterval(-420), expiresAt: base.addingTimeInterval(86400 * 90))
            ]
        ]

        applyScenario(scenario)
    }

    public func applyScenario(_ scenario: PreviewScenario) {
        if scenario.rawValue.hasPrefix("C21:") {
            offlineRoles.remove(activeRole)
            slowNetworkEnabled = false
        }
        switch scenario {
        case .paired:
            coupleStatus = "active"
            confirmedRoles = [.an, .binh]
        case .longHistory125:
            // V6-05: 125+ incoming partner moments including identical timestamps & an unseen item beyond page 60!
            let anchor = clock.now.addingTimeInterval(-3600)
            for idx in 1...125 {
                let mid = UUID()
                let data = PreviewAssetFactory.makeSamplePhoto(index: idx, title: "Khoảnh khắc #\(idx)")
                mediaBlobs[mid] = data
                // Inject intentional identical timestamps for idx 10 & 11 to test stable (createdAt, id) cursor tie-break
                let offsetMinutes = (idx == 11) ? 10 : idx
                let ts = anchor.addingTimeInterval(Double(-offsetMinutes * 600))
                let momId = UUID()
                let isSeen = (idx != 95 && idx != 2 && idx != 3) // Keep #95 (beyond 60!) unseen!
                moments.append(MomentItem(
                    id: momId, coupleId: coupleId, senderId: PreviewRole.binh.userId, mediaId: mid,
                    caption: "Kỷ niệm phố cổ #\(idx)", allowWidget: true, recalledAt: nil, createdAt: ts,
                    localThumbnailData: data, isSeenByViewer: isSeen
                ))
                if isSeen {
                    seenMomentIdsByRole[.an, default: []].insert(momId)
                }
            }
            moments.sort { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
        case .momentsPartnerOnly:
            moments.removeAll { $0.senderId == activeRole.userId }
        case .momentsMineOnly:
            moments.removeAll { $0.senderId == activeRole.partner.userId }
            seenMomentIdsByRole[activeRole] = []
        case .momentsLongCaption:
            if let index = moments.firstIndex(where: { $0.senderId == activeRole.partner.userId }) {
                let item = moments[index]
                moments[index] = MomentItem(
                    id: item.id, coupleId: item.coupleId, senderId: item.senderId, mediaId: item.mediaId,
                    caption: String(repeating: "Một buổi chiều bình yên bên Hồ Tây, mình muốn lưu lại khoảnh khắc này cùng bạn. ", count: 4),
                    allowWidget: item.allowWidget, recalledAt: item.recalledAt, createdAt: item.createdAt,
                    localThumbnailData: item.localThumbnailData, isSeenByViewer: item.isSeenByViewer
                )
            }
        case .moments45Unseen:
            seedMomentsForUnseenPreview(totalCount: 45, unseenCount: 45)
        case .moments125Unseen:
            seedMomentsForUnseenPreview(totalCount: 125, unseenCount: 125)
        case .c21VideoPlaying:
            seedC21Video(hasAudio: true)
        case .c21VideoSilent:
            seedC21Video(hasAudio: false)
        case .c21VideoLoading:
            seedC21Video(hasAudio: true)
            slowNetworkEnabled = true
        case .c21VideoLoadFailure:
            seedC21Video(hasAudio: true, fullMediaUnavailable: true)
        case .c21VideoOffline:
            seedC21Video(hasAudio: true, fullMediaUnavailable: true)
        case .c21VideoLongCaption:
            seedC21Video(
                hasAudio: true,
                caption: String(repeating: "Bắt được nắng rồi, mình muốn giữ lại buổi chiều yên bình này bên Hồ Tây. ", count: 4)
            )
        case .c21VideoRecalled:
            seedC21Video(hasAudio: true, recalled: true)
        case .t07StickerPicker, .t08Recording, .t08Playback,
             .t09MediaPicker, .t10PhotoComposer, .t10VideoComposer:
            break
        case .firstTime:
            coupleStatus = "pending"
            confirmedRoles = []
        case .pendingConfirm:
            coupleStatus = "pending"
            confirmedRoles = [.an]
        case .emptyPhotos:
            moments = []
        case .manyMessages:
            for extra in 1...25 {
                seqCounter += 1
                messages.append(ChatMessageItem(
                    id: UUID(), seq: seqCounter, clientMessageId: "extra-msg-\(extra)",
                    coupleId: coupleId, senderId: (extra % 2 == 0 ? PreviewRole.an : .binh).userId,
                    kind: "text", body: "Tin nhắn mẫu kiểm thử cuộn dài #\(extra) — tiếng Việt có dấu đầy đủ.",
                    mediaId: nil, momentId: nil, replyToMessageId: nil, stickerKey: nil,
                    isPinned: false, isFavorite: false, isOneTime: false, disappearAfterSeconds: nil,
                    expiresAt: nil, scheduledFor: nil, editedAt: nil, recalledAt: nil, reactions: [:],
                    deliveryState: .read, createdAt: clock.now.addingTimeInterval(Double(extra))
                ))
            }
        case .offlineSelf:
            offlineRoles.insert(activeRole)
        case .slowNetwork:
            slowNetworkEnabled = true
        case .failOnce:
            failNextSendOnce = true
        case .deniedPermissions:
            simulatedPermissionsDenied = true
        case .staleGPS:
            staleLocationMode = true
            let old = clock.now.addingTimeInterval(-4200)
            if var p = locationByRole[activeRole.partner] {
                p.measuredAt = old
                locationByRole[activeRole.partner] = p
            }
        case .lowBattery:
            lowBatteryMode = true
            statusByRole[activeRole.partner]?.batteryLevel = 9
            statusByRole[activeRole.partner]?.isCharging = false
        case .disconnected:
            coupleStatus = "disconnected"
            confirmedRoles = []
        }
    }

    private func seedC21Video(
        hasAudio: Bool,
        fullMediaUnavailable: Bool = false,
        caption: String = "Bắt được nắng rồi",
        recalled: Bool = false
    ) {
        guard let videoData = PreviewAssetFactory.c21VideoFixture(hasAudio: hasAudio) else { return }
        let targetIndex = moments.firstIndex { $0.senderId == activeRole.partner.userId && $0.recalledAt == nil }
        let previous = targetIndex.map { moments[$0] }
        let mediaId = UUID()
        let poster = previous?.localThumbnailData ?? PreviewAssetFactory.cameraViewfinderCatData()
        mediaBlobs[mediaId] = videoData
        if let poster { mediaThumbnailBlobs[mediaId] = poster }
        if fullMediaUnavailable { unavailableFullMediaIds.insert(mediaId) }
        let item = MomentItem(
            id: previous?.id ?? UUID(),
            coupleId: coupleId,
            senderId: activeRole.partner.userId,
            mediaId: mediaId,
            mediaKind: "video",
            durationSeconds: 15,
            caption: caption,
            allowWidget: previous?.allowWidget ?? true,
            recalledAt: recalled ? clock.now : nil,
            createdAt: previous?.createdAt ?? clock.now.addingTimeInterval(-120),
            localThumbnailData: poster,
            isSeenByViewer: previous?.isSeenByViewer
        )
        if let targetIndex {
            moments[targetIndex] = item
        } else {
            moments.insert(item, at: 0)
        }
    }

    private func seedMomentsForUnseenPreview(totalCount: Int, unseenCount: Int) {
        moments.removeAll()
        seenMomentIdsByRole[activeRole] = []
        let partnerId = activeRole.partner.userId
        for index in 0..<totalCount {
            let mediaId = UUID()
            let photo = PreviewAssetFactory.makeSamplePhoto(index: index, title: "Khoảnh khắc #\(index + 1)")
            mediaBlobs[mediaId] = photo
            let isSeen = index >= unseenCount
            let id = UUID()
            moments.append(MomentItem(
                id: id, coupleId: coupleId, senderId: partnerId, mediaId: mediaId,
                caption: "Khoảnh khắc #\(index + 1)", allowWidget: true, recalledAt: nil,
                createdAt: clock.now.addingTimeInterval(Double(-index * 300)),
                localThumbnailData: photo, isSeenByViewer: isSeen
            ))
            if isSeen { seenMomentIdsByRole[activeRole, default: []].insert(id) }
        }
        moments.sort { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    public func scheduleAutoReplyIfEnabled(triggerRole: PreviewRole, replyText: String) {
        guard autoReplyEnabled else { return }
        let responder = triggerRole.partner
        autoReplyTask?.cancel()
        autoReplyTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self.seqCounter += 1
            self.messages.append(ChatMessageItem(
                id: UUID(), seq: self.seqCounter, clientMessageId: "auto-\(UUID().uuidString.prefix(8))",
                coupleId: self.coupleId, senderId: responder.userId, kind: "text",
                body: replyText, mediaId: nil, momentId: nil, replyToMessageId: nil,
                stickerKey: nil, isPinned: false, isFavorite: false, isOneTime: false,
                disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
                editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .delivered,
                createdAt: self.clock.now
            ))
        }
    }
}
#endif
