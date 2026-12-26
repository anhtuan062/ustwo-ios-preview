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
    case paired = "Đã ghép đầy đủ"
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

/// Pure on-device generator for 10 rich editorial illustrated sample photos (sunset, dawn, sea, night bokeh, hills)
/// — zero external downloads, zero clipped raw text, designed to shine inside the Polaroid Hero Card.
public enum PreviewAssetFactory {
    public static func makeSamplePhoto(index: Int, title: String, isLandscape: Bool = false) -> Data {
        let size = isLandscape ? CGSize(width: 720, height: 480) : CGSize(width: 600, height: 760)
        let themes: [(top: UIColor, mid: UIColor, bottom: UIColor, sun: UIColor, hill1: UIColor, hill2: UIColor)] = [
            // 0: Warm Morning Latte Sunset
            (UIColor(red: 0.96, green: 0.78, blue: 0.72, alpha: 1),
             UIColor(red: 0.91, green: 0.62, blue: 0.58, alpha: 1),
             UIColor(red: 0.52, green: 0.31, blue: 0.38, alpha: 1),
             UIColor(red: 1.00, green: 0.92, blue: 0.76, alpha: 1),
             UIColor(red: 0.62, green: 0.36, blue: 0.42, alpha: 0.85),
             UIColor(red: 0.36, green: 0.21, blue: 0.28, alpha: 0.92)),
            // 1: Saigon Twilight River
            (UIColor(red: 0.24, green: 0.34, blue: 0.54, alpha: 1),
             UIColor(red: 0.56, green: 0.46, blue: 0.64, alpha: 1),
             UIColor(red: 0.91, green: 0.67, blue: 0.56, alpha: 1),
             UIColor(red: 1.00, green: 0.86, blue: 0.68, alpha: 1),
             UIColor(red: 0.22, green: 0.26, blue: 0.42, alpha: 0.85),
             UIColor(red: 0.14, green: 0.17, blue: 0.30, alpha: 0.95)),
            // 2: Golden Hour Dalat Pine Hills
            (UIColor(red: 0.95, green: 0.87, blue: 0.69, alpha: 1),
             UIColor(red: 0.88, green: 0.68, blue: 0.48, alpha: 1),
             UIColor(red: 0.44, green: 0.49, blue: 0.38, alpha: 1),
             UIColor(red: 1.00, green: 0.95, blue: 0.82, alpha: 1),
             UIColor(red: 0.38, green: 0.48, blue: 0.36, alpha: 0.85),
             UIColor(red: 0.23, green: 0.32, blue: 0.25, alpha: 0.94)),
            // 3: Coastal Mist & Sea
            (UIColor(red: 0.74, green: 0.87, blue: 0.92, alpha: 1),
             UIColor(red: 0.45, green: 0.69, blue: 0.78, alpha: 1),
             UIColor(red: 0.20, green: 0.40, blue: 0.52, alpha: 1),
             UIColor(red: 0.98, green: 0.97, blue: 0.90, alpha: 1),
             UIColor(red: 0.24, green: 0.47, blue: 0.58, alpha: 0.82),
             UIColor(red: 0.14, green: 0.30, blue: 0.41, alpha: 0.92)),
            // 4: Velvet Rose Evening
            (UIColor(red: 0.31, green: 0.20, blue: 0.38, alpha: 1),
             UIColor(red: 0.66, green: 0.35, blue: 0.50, alpha: 1),
             UIColor(red: 0.90, green: 0.62, blue: 0.58, alpha: 1),
             UIColor(red: 1.00, green: 0.88, blue: 0.80, alpha: 1),
             UIColor(red: 0.35, green: 0.20, blue: 0.34, alpha: 0.88),
             UIColor(red: 0.20, green: 0.12, blue: 0.22, alpha: 0.95))
        ]
        let t = themes[index % themes.count]
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()

            // 1) Multi-stop atmospheric sky gradient
            if let grad = CGGradient(
                colorsSpace: space,
                colors: [t.top.cgColor, t.mid.cgColor, t.bottom.cgColor] as CFArray,
                locations: [0.0, 0.52, 1.0]
            ) {
                cg.drawLinearGradient(
                    grad,
                    start: CGPoint(x: size.width * 0.2, y: 0),
                    end: CGPoint(x: size.width * 0.8, y: size.height),
                    options: []
                )
            }

            // 2) Luminous sun / moon orb with soft concentric halo
            let orbX = size.width * (index % 2 == 0 ? 0.64 : 0.36)
            let orbY = size.height * 0.30
            let orbR = min(size.width, size.height) * 0.16
            t.sun.withAlphaComponent(0.18).setFill()
            cg.fillEllipse(in: CGRect(x: orbX - orbR * 1.9, y: orbY - orbR * 1.9, width: orbR * 3.8, height: orbR * 3.8))
            t.sun.withAlphaComponent(0.32).setFill()
            cg.fillEllipse(in: CGRect(x: orbX - orbR * 1.35, y: orbY - orbR * 1.35, width: orbR * 2.7, height: orbR * 2.7))
            t.sun.withAlphaComponent(0.95).setFill()
            cg.fillEllipse(in: CGRect(x: orbX - orbR, y: orbY - orbR, width: orbR * 2, height: orbR * 2))

            // 3) Soft artistic bokeh orbs
            for b in 0..<6 {
                let bx = size.width * CGFloat(((index * 37 + b * 23) % 86) + 7) / 100.0
                let by = size.height * CGFloat(((index * 19 + b * 29) % 45) + 8) / 100.0
                let br = CGFloat(10 + (b % 3) * 8)
                UIColor.white.withAlphaComponent(0.14).setFill()
                cg.fillEllipse(in: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2))
            }

            // 4) Layered organic rolling hills / horizon silhouette
            let hill1 = UIBezierPath()
            hill1.move(to: CGPoint(x: 0, y: size.height * 0.64))
            hill1.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.58),
                controlPoint1: CGPoint(x: size.width * 0.32, y: size.height * 0.48),
                controlPoint2: CGPoint(x: size.width * 0.68, y: size.height * 0.72)
            )
            hill1.addLine(to: CGPoint(x: size.width, y: size.height))
            hill1.addLine(to: CGPoint(x: 0, y: size.height))
            hill1.close()
            t.hill1.setFill()
            hill1.fill()

            let hill2 = UIBezierPath()
            hill2.move(to: CGPoint(x: 0, y: size.height * 0.76))
            hill2.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.72),
                controlPoint1: CGPoint(x: size.width * 0.28, y: size.height * 0.86),
                controlPoint2: CGPoint(x: size.width * 0.66, y: size.height * 0.60)
            )
            hill2.addLine(to: CGPoint(x: size.width, y: size.height))
            hill2.addLine(to: CGPoint(x: 0, y: size.height))
            hill2.close()
            t.hill2.setFill()
            hill2.fill()
        }
        return img.jpegData(compressionQuality: 0.86) ?? Data()
    }
}

/// Consistent local in-memory actor store for BOTH An (A) and Bình (B) in Preview mode (Section 2.4).
/// Enforces per-role privacy (private notes, drafts, blind daily answers, future-locked letters, widget permissions).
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
    public var timezone: String = "Asia/Ho_Chi_Minh"
    public var confirmedRoles: Set<PreviewRole> = [.an, .binh]

    public var sharingByRole: [PreviewRole: SharingSettingsDTO] = [:]
    public var overridesByRole: [PreviewRole: ViewerOverrideItem] = [:]
    public var fieldsByRole: [PreviewRole: [ProfileFieldItem]] = [:]
    public var privateNotesByRole: [PreviewRole: [PrivateNoteItem]] = [:]
    public var statusByRole: [PreviewRole: PartnerStatusDTO] = [:]
    public var locationByRole: [PreviewRole: (lat: Double, lng: Double, acc: Double, place: String, measuredAt: Date, mode: LocationSharingMode, liveExp: Date?)] = [:]

    public var mediaBlobs: [UUID: Data] = [:]
    public var moments: [MomentItem] = []
    public var messages: [ChatMessageItem] = []
    public var seqCounter: Int64 = 0

    public var strokes: [DrawingStrokeItem] = []
    public var journal: [JournalEntryItem] = []
    public var memoryPins: [MemoryPinItem] = []
    public var letters: [LetterItem] = []
    public var savedPlaces: [SavedPlaceItem] = []
    public var calendarEvents: [CalendarEventItem] = []
    public var sharedLists: [SharedListItem] = []
    public var fundEntries: [SharedFundEntryItem] = []

    public var coinBalance: Int = 160
    public var coinLedgerKeys: Set<String> = []
    public var coinLedgerEntries: [CoinLedgerEntryItem] = []
    public var roomPlacements: [RoomPlacementItem] = []
    public var roomOwned: Set<String> = ["bed_linen", "sofa_cream", "table_oak", "frame_wall"]
    public var pet = VirtualPetState(species: "cat", name: "Mơ", stage: 2, xp: 145, happiness: 88, fullness: 82, cleanliness: 90, isSleeping: true, equippedOutfit: "outfit_scarf")
    public var loveTree = LoveTreeState(level: 3, growthPoints: 240, isBlooming: true, attachedMomentIds: [])
    public var dailyAnswers: [PreviewRole: String] = [:]
    public var secretGameChoices: [String: [PreviewRole: String]] = [:]
    public var gamePayloadsByRound: [String: [PreviewRole: [String: String]]] = [:]
    public var activeDuoSession: DuoSessionItem?
    public var touchHoldingRoles: Set<PreviewRole> = []
    public var consumedOneTimeMessageIds: Set<UUID> = []
    public var companionGrantsByRole: [PreviewRole: [CompanionGrantDTO]] = [:]

    private var autoReplyTask: Task<Void, Never>?

    public init(baseDate: Date = Date()) {
        self.clock = FixedClock(baseDate)
        Task { await self.resetToSeed() }
    }

    public func setActiveRole(_ role: PreviewRole) {
        activeRole = role
    }

    public func cancelPendingTasks() {
        autoReplyTask?.cancel()
        autoReplyTask = nil
    }

    public func resetToSeed(scenario: PreviewScenario = .paired) {
        cancelPendingTasks()
        let base = Date()
        clock.set(base)
        offlineRoles = []
        slowNetworkEnabled = false
        failNextSendOnce = false
        simulatedPermissionsDenied = false
        staleLocationMode = false
        lowBatteryMode = false
        autoReplyEnabled = false

        coupleStatus = "active"
        pairVersion = 1
        relationshipName = "An & Bình"
        startDate = Calendar.current.date(byAdding: .day, value: -312, to: base)
        timezone = "Asia/Ho_Chi_Minh"
        confirmedRoles = [.an, .binh]

        sharingByRole = [
            .an: SharingSettingsDTO(locationMode: .smart, locationPrecision: .precise, shareBattery: true, shareCharging: false, shareActivity: true, shareLastActive: true, shareReadReceipts: true, allowWidgetPhotos: true, notifyPreview: false, quietHoursStart: "23:00", quietHoursEnd: "07:00", mutedTypes: []),
            .binh: SharingSettingsDTO(locationMode: .smart, locationPrecision: .approximate, shareBattery: true, shareCharging: true, shareActivity: false, shareLastActive: true, shareReadReceipts: true, allowWidgetPhotos: true, notifyPreview: false, quietHoursStart: nil, quietHoursEnd: nil, mutedTypes: [])
        ]

        overridesByRole = [
            .an: ViewerOverrideItem(partnerNickname: "Bé Bình", selfPronoun: "Anh", partnerPronoun: "Em", partnerAccentHex: "#C97A7E", homeCardOrder: ["moment", "mini_map", "memory", "room"], hiddenHomeCards: [], hideV2World: false),
            .binh: ViewerOverrideItem(partnerNickname: "Anh An", selfPronoun: "Em", partnerPronoun: "Anh", partnerAccentHex: "#D9825B", homeCardOrder: ["moment", "mini_map", "memory", "room"], hiddenHomeCards: [], hideV2World: false)
        ]

        fieldsByRole = [
            .an: [
                ProfileFieldItem(id: UUID(), fieldKey: "food", fieldLabel: "Món yêu thích", fieldValue: "Bún bò Huế ít cay", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "size", fieldLabel: "Size áo", fieldValue: "L (form rộng)", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "secret_budget", fieldLabel: "Ngân sách quà sinh nhật", fieldValue: "2.500.000đ (riêng tư)", isShared: false)
            ],
            .binh: [
                ProfileFieldItem(id: UUID(), fieldKey: "drink", fieldLabel: "Đồ uống hay gọi", fieldValue: "Trà đào cam sả ít đường", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "hobby", fieldLabel: "Sở thích", fieldValue: "Chụp ảnh phim, vẽ màu nước", isShared: true),
                ProfileFieldItem(id: UUID(), fieldKey: "private_wish", fieldLabel: "Ghi chú riêng của Bình", fieldValue: "Bí mật không chia sẻ", isShared: false)
            ]
        ]

        privateNotesByRole = [
            .an: [PrivateNoteItem(id: UUID(), ownerId: PreviewRole.an.userId, title: "Ý tưởng quà kỷ niệm 1 năm", body: "Đặt bánh kem vị dâu + in album ảnh Đà Lạt (chỉ An thấy).", updatedAt: base.addingTimeInterval(-7200))],
            .binh: [PrivateNoteItem(id: UUID(), ownerId: PreviewRole.binh.userId, title: "Món muốn nấu bất ngờ cho An", body: "Tập nấu phở gà cuối tuần tới (chỉ Bình thấy).", updatedAt: base.addingTimeInterval(-3600))]
        ]

        statusByRole = [
            .an: PartnerStatusDTO(preset: .free, customText: "Vừa xong việc, chuẩn bị đi cà phê", moodEmoji: "☕️", expiresAt: base.addingTimeInterval(7200), batteryLevel: 76, isCharging: false, batteryMeasuredAt: base.addingTimeInterval(-180), activityLabel: "Đi bộ", lastActiveAt: base, updatedAt: base),
            .binh: PartnerStatusDTO(preset: .studying, customText: "Đang ôn bài ở thư viện", moodEmoji: "📚", expiresAt: base.addingTimeInterval(7200), batteryLevel: 64, isCharging: true, batteryMeasuredAt: base.addingTimeInterval(-240), activityLabel: "Ngồi yên", lastActiveAt: base.addingTimeInterval(-120), updatedAt: base.addingTimeInterval(-120))
        ]

        locationByRole = [
            .an: (10.7769, 106.7009, 14.0, "Quận 1, TP.HCM", base.addingTimeInterval(-180), .smart, nil),
            .binh: (10.7825, 106.6958, 35.0, "Gần Công viên Tao Đàn", base.addingTimeInterval(-240), .smart, nil)
        ]

        // Seed 10 distinct sample photos & moments
        mediaBlobs = [:]
        moments = []
        let captions = [
            "Ly cà phê sáng nay thơm lắm ☕️",
            "Trời chiều nay nắng nhẹ quá ☀️",
            "Bát bún bò nóng hổi cho bữa trưa 🍜",
            "Góc bàn học gọn gàng hôm nay 📚",
            "Hoàng hôn nhìn từ ban công 🌇",
            "Cây xanh mới ra thêm lá non 🌿",
            "Bánh mì bơ tỏi tự nướng nè 🥖",
            "Mèo hàng xóm lại ghé chơi 🐱",
            "Đường về nhà tối nay ít xe ✨",
            "Đêm mưa nghe nhạc chill 🌧️"
        ]
        for i in 0..<10 {
            let mid = UUID()
            let data = PreviewAssetFactory.makeSamplePhoto(index: i, title: captions[i], isLandscape: i % 3 == 0)
            mediaBlobs[mid] = data
            let sender: PreviewRole = (i % 2 == 0) ? .binh : .an
            let moment = MomentItem(
                id: UUID(), coupleId: coupleId, senderId: sender.userId, mediaId: mid,
                caption: captions[i], allowWidget: true, recalledAt: nil,
                createdAt: base.addingTimeInterval(Double(-(i + 1) * 3600)),
                localThumbnailData: data
            )
            moments.append(moment)
        }

        // Seed 32 natural Vietnamese messages (varied length, replies, stickers, voice, moments)
        messages = []
        seqCounter = 0
        let sampleChats: [(PreviewRole, String, String)] = [
            (.an, "text", "Chào buổi sáng bé Bình, hôm nay ngủ có ngon không?"),
            (.binh, "text", "Ngủ ngon lắm ạ, sáng nay trời mát ghê luôn!"),
            (.an, "text", "Nhớ ăn sáng đầy đủ nha, đừng bỏ bữa đó."),
            (.binh, "text", "Em vừa ăn bánh mì trứng với sữa đậu nành rồi nè."),
            (.an, "sticker", "coffee_date"),
            (.binh, "text", "Chiều nay tầm 5h30 em học xong, mình đi uống trà đào nha?"),
            (.an, "text", "Okie luôn, anh qua đón em trước cổng thư viện nhé."),
            (.binh, "voice", "Tin nhắn thoại mẫu #1 (0:08)"),
            (.an, "text", "Giọng nghe vui quá trời 😄"),
            (.binh, "text", "Hôm qua anh gửi tấm ảnh hoàng hôn đẹp xỉu, em đặt lên widget luôn rồi."),
            (.an, "text", "Thấy đẹp nên chụp liền gửi cho em đó!"),
            (.binh, "text", "Cuối tuần này mình có nên đi thử quán lẩu nấm mới mở bên quận 3 không? Nghe bạn em khen nước dùng thanh ngọt lắm, không bị ngấy."),
            (.an, "text", "Nghe hấp dẫn đó, để anh ghi vào Danh sách Ăn uống chung luôn."),
            (.binh, "text", "Với lại nhớ kiểm tra hộp thời gian nha, em có viết sẵn một lá thư hẹn tháng sau mới mở được đó."),
            (.an, "text", "Uiii tò mò quá, nhưng server khóa trước hạn rồi đâu mở lén được 😂"),
            (.binh, "sticker", "hug_bear"),
            (.an, "voice", "Tin nhắn thoại mẫu #2 (0:12)"),
            (.binh, "text", "À quên, hôm nay câu hỏi trong ngày hay lắm, anh trả lời đi để hai đứa cùng mở."),
            (.an, "text", "Để lát anh vào Hai đứa → Câu hỏi trong ngày viết liền."),
            (.binh, "text", "Mochi (bé mèo trong phòng chung) hình như hơi đói rồi đó anh."),
            (.an, "text", "Anh vừa cho Mochi ăn với tắm sạch rồi, lên giai đoạn 2 luôn!"),
            (.binh, "text", "Trời ơi cưng quá đi 🥰"),
            (.an, "text", "Em đang ở thư viện pin còn bao nhiêu phần trăm?"),
            (.binh, "text", "Còn 64% đang cắm sạc nên yên tâm nha."),
            (.an, "text", "Anh bật chia sẻ Thông minh để tiết kiệm pin, lát chạy qua anh bật Trực tiếp 15 phút cho em dễ nhìn."),
            (.binh, "text", "Dạ, tới gần hẵng bật cho đỡ hao pin."),
            (.an, "voice", "Tin nhắn thoại mẫu #3 (0:06)"),
            (.binh, "text", "Em vừa thêm 2 địa điểm dự định đi Đà Lạt vào Bản đồ kỷ niệm."),
            (.an, "text", "Tháng tới sắp kỷ niệm 1 năm rồi, chuẩn bị đi chơi thôi!"),
            (.binh, "text", "Anh thử chơi ván Cờ caro mới đi, em đi trước nước đầu rồi đó."),
            (.an, "text", "Nhận kèo luôn, lần này anh không nhường đâu nha 😆"),
            (.binh, "text", "Hihi chờ xem ai thắng nè!")
        ]
        for (idx, item) in sampleChats.enumerated() {
            seqCounter += 1
            messages.append(ChatMessageItem(
                id: UUID(), seq: seqCounter, clientMessageId: "seed-msg-\(idx + 1)",
                coupleId: coupleId, senderId: item.0.userId, kind: item.1,
                body: item.1 == "sticker" ? nil : item.2, mediaId: nil, momentId: nil,
                replyToMessageId: nil, stickerKey: item.1 == "sticker" ? item.2 : nil,
                isPinned: idx == 11, isFavorite: idx == 9, isOneTime: false,
                disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
                editedAt: nil, recalledAt: nil, reactions: idx == 21 ? [PreviewRole.an.userId: "❤️"] : [:],
                deliveryState: .read, createdAt: base.addingTimeInterval(Double(-(sampleChats.count - idx) * 240))
            ))
        }

        // Seed 5 mock saved places & memory pins
        savedPlaces = [
            SavedPlaceItem(id: UUID(), name: "Nhà An", latitude: 10.7769, longitude: 106.7009, radiusMeters: 150, notifyOnArrive: true, notifyOnDepart: false, arriveNote: "Anh về tới nhà rồi", departNote: nil),
            SavedPlaceItem(id: UUID(), name: "Thư viện trường", latitude: 10.7825, longitude: 106.6958, radiusMeters: 150, notifyOnArrive: true, notifyOnDepart: true, arriveNote: "Em tới thư viện rồi", departNote: "Em chuẩn bị về"),
            SavedPlaceItem(id: UUID(), name: "Quán cà phê quen", latitude: 10.7791, longitude: 106.6982, radiusMeters: 100, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
            SavedPlaceItem(id: UUID(), name: "Công viên Tao Đàn", latitude: 10.7745, longitude: 106.6924, radiusMeters: 200, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil),
            SavedPlaceItem(id: UUID(), name: "Rạp chiếu phim", latitude: 10.7720, longitude: 106.7040, radiusMeters: 120, notifyOnArrive: false, notifyOnDepart: false, arriveNote: nil, departNote: nil)
        ]

        memoryPins = [
            MemoryPinItem(id: UUID(), title: "Quán cà phê lần đầu gặp", note: "Trời mưa nhỏ nhưng nói chuyện tới tối", status: "visited", latitude: 10.7791, longitude: 106.6982, visitedDate: startDate),
            MemoryPinItem(id: UUID(), title: "Hồ Xuân Hương Đà Lạt", note: "Dự định đi kỷ niệm 1 năm", status: "planned", latitude: 11.9404, longitude: 108.4583, visitedDate: nil),
            MemoryPinItem(id: UUID(), title: "Bãi Sau Vũng Tàu", note: "Chuyến đi biển đầu tiên", status: "visited", latitude: 10.3350, longitude: 107.0920, visitedDate: base.addingTimeInterval(-86400 * 120))
        ]

        // Seed 6 journal memories (explicit loop avoids Swift type-checker timeout)
        var seededJournal: [JournalEntryItem] = []
        for i in 1...6 {
            let author: PreviewRole = (i % 2 == 0) ? .binh : .an
            let entryDate = base.addingTimeInterval(Double(-i) * 86400.0 * 14.0)
            let mediaId: UUID? = moments.indices.contains(i) ? moments[i].mediaId : nil
            let place: String? = savedPlaces.isEmpty ? nil : savedPlaces[i % savedPlaces.count].name
            let item = JournalEntryItem(
                id: UUID(),
                authorId: author.userId,
                title: "Kỷ niệm #\(i): Ngày cuối tuần thật bình yên",
                entryDate: entryDate,
                body: "Hai đứa cùng đi dạo, ăn món yêu thích và chụp rất nhiều ảnh đẹp để lưu vào UsTwo.",
                mediaId: mediaId,
                placeName: place,
                isReference: true
            )
            seededJournal.append(item)
        }
        journal = seededJournal

        // Seed 4 letters covering all states: Draft (An only), Future Locked (An -> Bình, +2h), Unread Love Letter (Bình -> An), Voucher (Bình -> An)
        letters = [
            LetterItem(id: UUID(), senderId: PreviewRole.binh.userId, recipientId: PreviewRole.an.userId, letterType: "love_letter", status: "delivered", title: "Cảm ơn anh vì những buổi chiều thật yên", openWhenPrompt: nil, body: "Anh An ơi,\n\nCó những ngày bận rộn đến quên cả giờ ăn, nhưng chỉ cần thấy một tấm ảnh nhỏ anh gửi hay dòng tin nhắn hỏi han ngắn gọn là lòng em lại dịu xuống ngay.\n\nCảm ơn anh vì luôn kiên nhẫn, luôn nhớ em thích trà đào ít đường và luôn chờ em trước cổng mỗi chiều mưa. Mình cứ đi thật chậm và thật bền bên nhau như thế này nhé.", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-14400)),
            LetterItem(id: UUID(), senderId: PreviewRole.an.userId, recipientId: PreviewRole.binh.userId, letterType: "love_letter", status: "draft", title: "Nháp thư kỷ niệm 1 năm (chỉ An thấy)", openWhenPrompt: nil, body: "Bản nháp riêng của An, Bình không bao giờ thấy trước khi gửi.", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-3600)),
            LetterItem(id: UUID(), senderId: PreviewRole.an.userId, recipientId: PreviewRole.binh.userId, letterType: "time_capsule", status: "scheduled", title: "Hộp thời gian mở sau 2 giờ nữa", openWhenPrompt: nil, body: "Chúc mừng em đã vượt qua tuần thi thật xuất sắc! Tua thời gian +2 giờ trong Bảng điều khiển để mở thử.", unlockAt: base.addingTimeInterval(7200), displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-1800)),
            LetterItem(id: UUID(), senderId: PreviewRole.binh.userId, recipientId: PreviewRole.an.userId, letterType: "voucher", status: "delivered", title: "Phiếu mời 1 chầu trà sữa full topping", openWhenPrompt: nil, body: "Đổi 1 lần duy nhất bất cứ khi nào anh thấy mệt!", unlockAt: nil, displayTimezone: timezone, requireBiometric: false, isOneTime: false, openedAt: nil, voucherRedeemedAt: nil, createdAt: base.addingTimeInterval(-86400))
        ]

        // Seed 4 calendar events, lists & manual fund
        calendarEvents = [
            CalendarEventItem(id: UUID(), title: "Đi uống trà đào chiều nay", notes: "Cổng thư viện", placeName: "Quán cà phê quen", startsAt: base.addingTimeInterval(10800), endsAt: base.addingTimeInterval(16200), eventKind: "date", rsvpStatus: "accepted"),
            CalendarEventItem(id: UUID(), title: "Ăn lẩu nấm cuối tuần", notes: "Đặt bàn trước", placeName: "Quận 3", startsAt: base.addingTimeInterval(86400 * 3), endsAt: base.addingTimeInterval(86400 * 3 + 7200), eventKind: "date", rsvpStatus: "pending"),
            CalendarEventItem(id: UUID(), title: "Kỷ niệm 365 ngày bên nhau", notes: "Chuyến đi Đà Lạt", placeName: "Đà Lạt", startsAt: base.addingTimeInterval(86400 * 53), endsAt: base.addingTimeInterval(86400 * 55), eventKind: "anniversary", rsvpStatus: "accepted"),
            CalendarEventItem(id: UUID(), title: "Khoảng rảnh tối thứ 6", notes: "Cả hai đều rảnh sau 19h", placeName: nil, startsAt: base.addingTimeInterval(86400 * 2), endsAt: base.addingTimeInterval(86400 * 2 + 10800), eventKind: "free_slot", rsvpStatus: "accepted")
        ]

        sharedLists = [
            SharedListItem(id: UUID(), category: "eat", title: "Lẩu nấm thiên nhiên Quận 3", note: "Thử nước lẩu thanh", isCompleted: false),
            SharedListItem(id: UUID(), category: "movie", title: "Xem phim hoạt hình Ghibli", note: "Tối thứ 7", isCompleted: false),
            SharedListItem(id: UUID(), category: "play", title: "Đạp xe quanh hồ sáng sớm", note: nil, isCompleted: true),
            SharedListItem(id: UUID(), category: "gift", title: "Cuộn phim Kodak Gold 200", note: "Cho máy ảnh phim", isCompleted: false)
        ]

        fundEntries = [
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.an.userId, entryType: "deposit", amountVnd: 500_000, category: "Đóng quỹ tháng", note: "An góp quỹ hẹn hò", entryDate: base.addingTimeInterval(-86400 * 5)),
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.binh.userId, entryType: "deposit", amountVnd: 500_000, category: "Đóng quỹ tháng", note: "Bình góp quỹ hẹn hò", entryDate: base.addingTimeInterval(-86400 * 5)),
            SharedFundEntryItem(id: UUID(), recordedBy: PreviewRole.an.userId, entryType: "expense", amountVnd: 185_000, category: "Hẹn hò", note: "Cà phê & bánh ngọt cuối tuần", entryDate: base.addingTimeInterval(-86400 * 2))
        ]

        roomPlacements = [
            RoomPlacementItem(itemCode: "bed_linen", x: 0.22, y: 0.68),
            RoomPlacementItem(itemCode: "sofa_cream", x: 0.56, y: 0.72),
            RoomPlacementItem(itemCode: "table_oak", x: 0.56, y: 0.85),
            RoomPlacementItem(itemCode: "frame_wall", x: 0.50, y: 0.28)
        ]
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
        touchHoldingRoles = []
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
        switch scenario {
        case .paired:
            coupleStatus = "active"
            confirmedRoles = [.an, .binh]
        case .firstTime:
            coupleStatus = "pending"
            confirmedRoles = []
        case .pendingConfirm:
            coupleStatus = "pending"
            confirmedRoles = [.an]
        case .emptyPhotos:
            moments = []
        case .manyMessages:
            for extra in 1...15 {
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
