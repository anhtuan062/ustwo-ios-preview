import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

public enum MainTab: Int, Hashable, CaseIterable {
    case home = 0
    case map = 1
    case capture = 2
    case chat = 3
    case us = 4
}

/// Complete typed route registry for all 18 destinations (R01–R18) + deep-linked details (U05 / B06).
public enum UsRoute: Hashable {
    case albumAndMemoryMap       // R01
    case journal                 // R02
    case letters                 // R03
    case letterDetail(UUID)      // R03 deep link target
    case milestones              // R04
    case quickInteractions       // R05
    case sharedDrawing           // R06
    case duoPhoto                // R07
    case savedPlaces             // R08
    case dateAndSleep            // R09
    case calendarAndLists        // R10
    case sharedRoom              // R11
    case virtualPet              // R12
    case loveTree                // R13
    case dailyQuestion           // R14
    case miniGames               // R15
    case profileHub              // R16
    case widgetAndNotify         // R17
    case privacySettings         // R18
    case settingsHub             // Gear from Hai đứa (contains R08, R16, R17, R18)
    case funHub                  // Góc vui (contains R05, R06, R11, R12, R13, R14, R15)
}

public enum AppAuthRoute: Equatable {
    case unconfigured
    case login
    case deviceReplacement(existingDeviceName: String, lastSeenAt: Date?)
    case pairConfirmation
    case disconnected
    case ready
}

/// Central application container & state store (single source of truth per entity, MainActor-safe).
@MainActor
@Observable
public final class AppEnvironment {
    public let config: AppConfig
    public let clock: ClockProtocol
    public let secureStore: SecureStoreProtocol
    public let mediaStore: ProtectedMediaStore
    public let widgetStore: WidgetSnapshotStore
    public let gateway: BackendGatewayProtocol
    public let appLock: AppLockManager
    public let syncEngine: SyncEngine
    public let realtime: RealtimeCoordinator
    public let locationService: LocationPrivacyService
    public let notificationService: NotificationService
    public let voiceHaptic: VoiceAndHapticService

    // Navigation & Auth State (per-tab path persistence, B06 / U05)
    public var authRoute: AppAuthRoute = .login
    public var selectedTab: MainTab = .home
    public var usPath: [UsRoute] = []
    public var activeUserId: UUID?
    public var couple: CoupleSummary?
    public var globalBannerMessage: String?

    // Canonical P0 Data
    public var sharingSettings: SharingSettingsDTO = .privacyDefault
    public var viewerOverrides: ViewerOverrideItem = .default
    public var ownStatus: PartnerStatusDTO?
    public var partnerStatus: PartnerStatusDTO?
    public var moments: [MomentItem] = []
    public var messages: [ChatMessageItem] = []
    public var replyingToMessage: ChatMessageItem?
    public var focusedMomentId: UUID?
    public var focusedLetterId: UUID?
    public var lastSeq: Int64 = 0
    public var todayMissCount: Int = 0
    public var mutualMissBanner: String?
    public var savedMomentIds: Set<UUID> = []
    public var unreadLettersCount: Int = 0

    // Authorized in-memory media thumbnail cache (wiped on lock/logout/role switch; never holds one-time items!)
    public var mediaCache: [UUID: Data] = [:]

    // Preview clean-screenshot mode & Dark Mode QA override
    public var hidePreviewChromeForCapture: Bool = false
    public var forceDarkMode: Bool = false

    public init(
        config: AppConfig = .fromBundle(),
        clock: ClockProtocol = SystemClock(),
        secureStore: SecureStoreProtocol = KeychainStore(),
        gateway: BackendGatewayProtocol? = nil,
        modelContext: ModelContext? = nil
    ) {
        self.config = config
        self.clock = clock
        self.secureStore = secureStore
        self.mediaStore = ProtectedMediaStore(userNamespace: secureStore.getString(forKey: KeychainStore.Key.userId) ?? "guest")
        self.widgetStore = WidgetSnapshotStore(appGroupIdentifier: config.appGroupIdentifier)
        let resolvedGateway = gateway ?? SupabaseBackendGateway(config: config, secureStore: secureStore)
        self.gateway = resolvedGateway
        self.appLock = AppLockManager(store: secureStore)
        self.syncEngine = SyncEngine(gateway: resolvedGateway, mediaStore: self.mediaStore, clock: clock, modelContext: modelContext)
        self.realtime = RealtimeCoordinator()
        self.locationService = LocationPrivacyService(gateway: resolvedGateway, syncEngine: self.syncEngine, clock: clock)
        self.notificationService = NotificationService(config: config, gateway: resolvedGateway, secureStore: secureStore)
        self.voiceHaptic = VoiceAndHapticService()

        #if USTWO_PREVIEW
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--clean-screenshots") {
            self.hidePreviewChromeForCapture = true
        }
        if args.contains("--dark-mode") {
            self.forceDarkMode = true
        }
        #endif

        if !config.isConfigured && gateway == nil {
            self.authRoute = .unconfigured
        }

        self.realtime.onRefreshSignal = { [weak self] in
            await self?.refreshDelta()
        }
    }

    // MARK: - B01 Honest Partner Status (never fake online dot!)

    /// Returns partner's self-shared status ONLY when unexpired (B01 / U01 / U16).
    public var activePartnerStatus: PartnerStatusDTO? {
        guard let st = partnerStatus else { return nil }
        if let exp = st.expiresAt, clock.now >= exp { return nil }
        return st
    }

    /// True ONLY when partner explicitly shared lastActiveAt and it is fresh (<5 min) — never inferred from GPS/chat/battery (B01).
    public var hasTrustedPartnerOnlinePresence: Bool {
        guard let st = activePartnerStatus, let activeAt = st.lastActiveAt else { return false }
        let age = clock.now.timeIntervalSince(activeAt)
        return age >= -30 && age <= 300
    }

    /// Deterministic shared drawing session ID per couple so both phones join the exact same board (B07 / U39).
    public var sharedDrawingSessionId: UUID {
        couple?.id ?? UUID(uuidString: "dddddddd-dddd-dddd-dddd-dddddddddddd")!
    }

    public var partnerDisplayLabel: String {
        viewerOverrides.partnerNickname?.isEmpty == false
            ? viewerOverrides.partnerNickname!
            : (couple?.partnerDisplayName ?? "Người ấy")
    }

    public var selfDisplayLabel: String {
        couple?.selfDisplayName ?? "Bạn"
    }

    // MARK: - Authorized Media Loader (B05)

    public func loadMediaData(mediaId: UUID) async -> Data? {
        if let cached = mediaCache[mediaId] { return cached }
        if let mom = moments.first(where: { $0.mediaId == mediaId }), let data = mom.localThumbnailData {
            mediaCache[mediaId] = data
            return data
        }
        if let data = try? await gateway.fetchMediaData(mediaId: mediaId) {
            mediaCache[mediaId] = data
            return data
        }
        return nil
    }

    // MARK: - Auth & Device Lifecycle

    public func restoreSessionIfAvailable() async {
        guard authRoute != .unconfigured else { return }
        guard let uidStr = secureStore.getString(forKey: KeychainStore.Key.userId),
              let uid = UUID(uuidString: uidStr),
              secureStore.getString(forKey: KeychainStore.Key.accessToken) != nil else {
            authRoute = .login
            return
        }
        activeUserId = uid
        await verifyDeviceAndLoadCouple()
    }

    public func signIn(email: String, password: String) async throws {
        let session = try await gateway.signIn(email: email, password: password)
        activeUserId = session.userId
        await verifyDeviceAndLoadCouple()
    }

    public func verifyDeviceAndLoadCouple() async {
        let deviceId = (secureStore as? KeychainStore)?.stableDeviceIdentifier()
            ?? secureStore.getString(forKey: KeychainStore.Key.deviceIdentifier)
            ?? "ios-device-\(UUID().uuidString.prefix(8))"
        let deviceName = UIDevice.current.name

        do {
            let result = try await gateway.registerOrVerifyDevice(identifier: deviceId, deviceName: deviceName)
            switch result {
            case .active:
                try await loadCoupleAndBootstrap()
            case .replacementRequired(let existingName, let lastSeen):
                authRoute = .deviceReplacement(existingDeviceName: existingName, lastSeenAt: lastSeen)
            }
        } catch BackendError.deviceRevoked {
            await handleSessionRevoked()
        } catch {
            globalBannerMessage = error.localizedDescription
            authRoute = .login
        }
    }

    public func confirmDeviceReplacement() async throws {
        let deviceId = (secureStore as? KeychainStore)?.stableDeviceIdentifier() ?? "ios-replaced-\(UUID().uuidString.prefix(8))"
        _ = try await gateway.replaceDevice(identifier: deviceId, deviceName: UIDevice.current.name)
        try await loadCoupleAndBootstrap()
    }

    public func confirmPair(displayName: String, accept: Bool) async throws {
        guard let coupleId = couple?.id else { return }
        let updated = try await gateway.confirmPair(coupleId: coupleId, displayName: displayName, accept: accept)
        self.couple = updated
        if updated.status == "active" {
            authRoute = .ready
            await bootstrapActiveCouple(updated)
        } else {
            authRoute = .pairConfirmation
        }
    }

    public func disconnectPair() async throws {
        guard let coupleId = couple?.id else { return }
        try await gateway.disconnectPair(coupleId: coupleId)
        voiceHaptic.stopAllPlayback()
        await locationService.stopSharingImmediately(revertToPrevious: false)
        locationService.clearPartnerState()
        realtime.detach()
        mediaCache.removeAll()
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
        couple?.status = "disconnected"
        authRoute = .disconnected
    }

    public func signOut() async {
        if let sidStr = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId),
           let sid = UUID(uuidString: sidStr) {
            try? await gateway.revokeDevice(sessionId: sid)
        }
        await gateway.signOut()
        await cleanupSensitiveLocalState()
        authRoute = .login
    }

    public func handleSessionRevoked() async {
        globalBannerMessage = BackendError.deviceRevoked.localizedDescription
        await cleanupSensitiveLocalState()
        authRoute = .login
    }

    public func cleanupSensitiveLocalState() async {
        voiceHaptic.stopAllPlayback()
        voiceHaptic.cancelRecording()
        realtime.detach()
        await locationService.stopSharingImmediately(revertToPrevious: false)
        locationService.clearPartnerState()
        syncEngine.purgeAllPendingForUserSwitchOrRevoke()
        mediaStore.purgeAll()
        mediaCache.removeAll()
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
        moments = []
        messages = []
        usPath = []
        couple = nil
        activeUserId = nil
        replyingToMessage = nil
        focusedMomentId = nil
        focusedLetterId = nil
        lastSeq = 0
    }

    private func loadCoupleAndBootstrap() async throws {
        let summary = try await gateway.fetchCoupleSummary()
        self.couple = summary
        switch summary.status {
        case "active":
            authRoute = .ready
            await bootstrapActiveCouple(summary)
        case "disconnected":
            authRoute = .disconnected
        default:
            authRoute = .pairConfirmation
        }
    }

    private func bootstrapActiveCouple(_ summary: CoupleSummary) async {
        realtime.attach(coupleId: summary.id)
        if let settings = try? await gateway.fetchSharingSettings(coupleId: summary.id) {
            self.sharingSettings = settings
            locationService.configure(coupleId: summary.id, settings: settings)
        }
        if let ov = try? await gateway.fetchViewerOverrides() {
            self.viewerOverrides = ov
        }
        await refreshDelta()
        await syncEngine.flushAllPending(activeSenderId: activeUserId)
    }

    // MARK: - Delta Sync & Widget Snapshot

    public func refreshDelta() async {
        guard authRoute == .ready, let couple else { return }
        do {
            async let newMoments = gateway.fetchMoments(coupleId: couple.id, limit: 60)
            async let newMessages = gateway.fetchMessages(coupleId: couple.id, afterSeq: lastSeq, limit: 120)
            async let pStatus = gateway.fetchPartnerStatus(coupleId: couple.id)
            async let lettersList = gateway.fetchLetters(coupleId: couple.id)

            let fetchedMoments = try await newMoments
            let fetchedMessages = try await newMessages
            let fetchedStatus = try await pStatus
            let fetchedLetters = (try? await lettersList) ?? []

            self.moments = fetchedMoments.filter { $0.recalledAt == nil }
            for m in self.moments {
                if let d = m.localThumbnailData { mediaCache[m.mediaId] = d }
            }
            mergeMessages(fetchedMessages)
            self.partnerStatus = fetchedStatus
            self.unreadLettersCount = fetchedLetters.filter { $0.recipientId == activeUserId && $0.openedAt == nil && $0.status != "draft" && $0.status != "cancelled" }.count
            await locationService.refreshPartnerLocation()
            updateWidgetSnapshot()
        } catch BackendError.deviceRevoked {
            await handleSessionRevoked()
        } catch {
            // Preserve cached state when offline; OfflineStatusBanner reflects status
        }
    }

    public func mergeMessages(_ incoming: [ChatMessageItem]) {
        guard !incoming.isEmpty else { return }
        var map = Dictionary(uniqueKeysWithValues: messages.map { ($0.clientMessageId, $0) })
        for msg in incoming {
            map[msg.clientMessageId] = msg
            if msg.seq > lastSeq {
                lastSeq = msg.seq
            }
        }
        messages = map.values.sorted { ($0.createdAt, $0.seq) < ($1.createdAt, $1.seq) }
    }

    /// Rebuilds minimal WidgetSnapshot honoring the strict two-gate privacy rule (AC05/AC06/AC08/B05).
    public func updateWidgetSnapshot() {
        guard let couple, couple.status == "active" else {
            widgetStore.wipeAll()
            reloadWidgetsIfEnabled()
            return
        }

        let eligibleMoment = moments.first { moment in
            WidgetSnapshot.canDisplayMomentOnWidget(
                isMomentNotChatOnly: true,
                senderAllowedWidget: moment.allowWidget,
                receiverEnabledWidget: sharingSettings.allowWidgetPhotos,
                isRecalled: moment.recalledAt != nil,
                isOneTime: false
            )
        }

        let daysCount = couple.startDate.flatMap {
            CoupleCalendarMath.loveDayCount(startDate: $0, now: clock.now, timeZoneIdentifier: couple.timezone)
        }
        let milestone = daysCount.flatMap { CoupleCalendarMath.nextMilestone(currentDays: $0) }
        let distMeters = LocationPrivacyService.safeDistanceMeters(
            ownLocation: locationService.lastOwnFix,
            partner: locationService.partnerLocation,
            now: clock.now
        )
        let distText = distMeters.map { m in
            m < 1000 ? "~\(Int(m)) m" : String(format: "~%.1f km", m / 1000.0)
        }
        let activeSt = activePartnerStatus

        let thumbName = eligibleMoment.map { "moment_\($0.id.uuidString.lowercased()).jpg" }
        let snapshot = WidgetSnapshot(
            pairVersion: couple.pairVersion,
            updatedAt: clock.now,
            expiresAt: clock.now.addingTimeInterval(60 * 60 * 12),
            momentId: eligibleMoment?.id,
            momentCaption: eligibleMoment?.caption,
            momentSenderName: eligibleMoment?.senderId == activeUserId ? couple.selfDisplayName : partnerDisplayLabel,
            momentCreatedAt: eligibleMoment?.createdAt,
            thumbnailFilename: thumbName,
            isDiscreetMode: eligibleMoment == nil || !sharingSettings.allowWidgetPhotos,
            coupleName: couple.relationshipName,
            loveDaysCount: daysCount,
            nextMilestoneTitle: milestone.map { "Mốc \($0.targetDays) ngày" },
            nextMilestoneDays: milestone?.daysRemaining,
            partnerNickname: partnerDisplayLabel,
            partnerStatusText: activeSt?.customText ?? activeSt?.preset.labelVi,
            partnerMoodEmoji: activeSt?.moodEmoji,
            partnerBatteryPercent: activeSt?.batteryLevel,
            approximateDistanceText: distText
        )

        try? widgetStore.save(snapshot: snapshot, thumbnailData: eligibleMoment?.localThumbnailData)
        reloadWidgetsIfEnabled()
    }

    public func reloadWidgetsIfEnabled() {
        if config.widgetsEnabled {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - Safe Deep Link & Typed Route Navigation (B06 / U05)

    public func navigateToUs(_ route: UsRoute) {
        selectedTab = .us
        if usPath.last != route {
            usPath.append(route)
        }
    }

    public func handleIncomingURL(_ url: URL) {
        guard let link = UsTwoDeepLink.parse(url) else {
            selectedTab = .home
            return
        }
        if !appLock.isUnlocked {
            voiceHaptic.stopAllPlayback()
            appLock.enqueueDeepLink(link)
            return
        }
        routeDeepLink(link)
    }

    public func flushPendingDeepLinkAfterUnlock() {
        if let link = appLock.consumePendingDeepLinkIfUnlocked() {
            routeDeepLink(link)
        }
    }

    private func routeDeepLink(_ link: UsTwoDeepLink) {
        guard authRoute == .ready else { return }
        switch link {
        case .home:
            selectedTab = .home
        case .moment(let id):
            if let moment = moments.first(where: { $0.id == id && $0.recalledAt == nil }) {
                focusedMomentId = moment.id
                selectedTab = .home
            } else {
                focusedMomentId = nil
                selectedTab = .home
                globalBannerMessage = "Ảnh này không còn khả dụng hoặc đã được thu hồi."
            }
        case .chat:
            selectedTab = .chat
        case .map:
            selectedTab = .map
        case .capture:
            selectedTab = .capture
        case .touch:
            selectedTab = .home
        case .letter(let id):
            focusedLetterId = id
            selectedTab = .us
            usPath = [.letters, .letterDetail(id)]
        case .dailyQuestion:
            selectedTab = .us
            usPath = [.funHub, .dailyQuestion]
        case .pet:
            selectedTab = .us
            usPath = [.funHub, .sharedRoom, .virtualPet]
        }
    }

    // MARK: - Quick Actions

    public func sendQuickTouch(kind: String, note: String? = nil) async {
        guard let couple else { return }
        do {
            let res = try await gateway.sendTouch(
                coupleId: couple.id,
                clientEventId: "touch-\(UUID().uuidString.lowercased())",
                kind: kind,
                note: note
            )
            voiceHaptic.triggerSoftHaptic()
            if kind == "miss" {
                todayMissCount = max(todayMissCount + 1, res.todayMissCount)
                if res.matched {
                    mutualMissBanner = "Hai bạn vừa cùng nhớ nhau!"
                }
            }
        } catch {
            globalBannerMessage = error.localizedDescription
        }
    }

    public func replyToMoment(_ moment: MomentItem) {
        if let linkedMsg = messages.first(where: { $0.momentId == moment.id }) {
            replyingToMessage = linkedMsg
        } else {
            replyingToMessage = ChatMessageItem(
                id: moment.id, seq: 0, clientMessageId: "ref-\(moment.id.uuidString)",
                coupleId: moment.coupleId, senderId: moment.senderId, kind: "moment",
                body: moment.caption ?? "Khoảnh khắc", mediaId: moment.mediaId, momentId: moment.id,
                replyToMessageId: nil, stickerKey: nil, isPinned: false, isFavorite: false,
                isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
                editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .sent, createdAt: moment.createdAt
            )
        }
        selectedTab = .chat
    }

    public func toggleSaveMoment(_ moment: MomentItem) {
        if savedMomentIds.contains(moment.id) {
            savedMomentIds.remove(moment.id)
        } else {
            savedMomentIds.insert(moment.id)
        }
    }
}
