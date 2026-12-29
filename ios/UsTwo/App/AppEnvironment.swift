import CoreLocation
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

/// Typed route registry for the available destinations + deep-linked details (U05 / B06).
public enum UsRoute: Hashable {
    case albumAndMemoryMap       // R01
    case journal                 // R02
    case letters                 // R03
    case letterDetail(UUID)      // R03 deep link target
    case milestones              // R04
    case sharedDrawing           // R06
    case duoPhoto                // R07
    case savedPlaces             // R08
    case dateAndSleep            // R09
    case calendarAndLists        // K01–K11
    case dailyQuestion           // F02–F03
    case miniGames               // G01–G14
    case profileHub              // S02–S05
    case widgetAndNotify         // N01–N07
    case privacySettings         // S10
    case settingsHub             // S01 Gear from Hai đứa
    case funHub                  // F01 Góc vui (4 features: DailyQuestion, MiniGames, SharedDrawing, DuoPhoto)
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
    private struct MediaCacheScope: Equatable {
        let viewerId: UUID?
        let coupleId: UUID
        let pairVersion: Int
    }

    private struct InFlightMediaRequest {
        let token: UUID
        let epoch: UUID
        let task: Task<Data?, Never>
    }

    public private(set) var config: AppConfig
    private let baseConfig: AppConfig
    public let clock: ClockProtocol
    public let secureStore: SecureStoreProtocol
    public let mediaStore: ProtectedMediaStore
    public let widgetStore: WidgetSnapshotStore
    public let gateway: BackendGatewayProtocol
    public let appLock: AppLockManager
    public let syncEngine: SyncEngine
    public let realtime: RealtimeCoordinator
    public let locationService: LocationPrivacyService
    /// Shared cached weather snapshots for Home and Map, so changing tabs does not create duplicate fetchers.
    public let weatherService: HomeWeatherService
    public let notificationService: NotificationService
    public let voiceHaptic: VoiceAndHapticService
    public let autoStatus: AutoStatusService
    public let seenStore: MomentSeenStore

    // Navigation & Auth State (per-tab path persistence, B06 / U05 / V6)
    public var authRoute: AppAuthRoute = .login
    public var selectedTab: MainTab = .home
#if USTWO_PREVIEW
    /// Selects a T07/T08 composer scene in Preview Mode without changing production routing.
    public var previewChatComposerState: String?
#endif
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
    /// Last successful shared activity snapshots, retained when an offline refresh fails.
    public var calendarEventsSnapshot: [CalendarEventItem]?
    public var sharedListsSnapshot: [SharedListItem]?
    private var activitySnapshotCoupleId: UUID?
    private var sharedListsSnapshotGeneration: UInt64 = 0
    private var savedPlacesSnapshotCoupleId: UUID?
    private var savedPlacesSnapshotOwnerId: UUID?

    // V6 Home Partner-Only Paginated Stream & Viewer-Private Seen State (Section 4.2 & 4.3)
    public var partnerMoments: [MomentItem] = []
    public var hasMoreOwnMoments: Bool = true
    public var isLoadingOwnMomentsPage: Bool = false
    public var ownMomentHistoryLoadError: String?
    public var hasMorePartnerMoments: Bool = false
    public var isLoadingPartnerMomentsPage: Bool = false
    public var partnerMomentHistoryLoadError: String?
    public var seenMomentIds: Set<UUID> = []
    public var unseenPartnerMomentCount: Int = 0
    public var selectedHomeMomentId: UUID?
    public var draftRepliesByMomentId: [UUID: String] = [:]
    public var pendingOpenCameraSheet: Bool = false
    public var pendingIncomingPartnerCountBanner: Int = 0

    public var messages: [ChatMessageItem] = []
    public var replyingToMessage: ChatMessageItem?
    public var focusedMomentId: UUID?
    public var focusedMessageId: UUID?
    public var focusedLetterId: UUID?
    public var lastSeq: Int64 = 0
    public var recentTouches: [TouchEventItem] = []
    /// Owner-only saved places used by the map and its editor; never used to label the partner.
    public var savedPlaces: [SavedPlaceItem] = []
    public var savedMomentIds: Set<UUID> = []
    public var momentReactions: [UUID: [UUID: String]] = [:]
    private var momentReactionRequestTokens: [UUID: UUID] = [:]
    public var unreadLettersCount: Int = 0
    /// Distinguishes fully downloaded moment media from thumbnails cached with list pages.
    private var fullResolutionMediaIds: Set<UUID> = []
    @ObservationIgnored private var mediaCacheScope: MediaCacheScope?
    @ObservationIgnored private var mediaRequestEpoch = UUID()
    @ObservationIgnored private var fullMediaRequests: [UUID: InFlightMediaRequest] = [:]
    @ObservationIgnored private var thumbnailRequests: [UUID: InFlightMediaRequest] = [:]

    /// Optional user-provided Google Maps JS API key (stored in Keychain; empty -> free OSM Vietnam map with Hoàng Sa & Trường Sa).
    public var googleMapsApiKey: String {
        get { secureStore.getString(forKey: "ustwo_google_maps_api_key") ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                secureStore.delete(forKey: "ustwo_google_maps_api_key")
            } else {
                try? secureStore.setString(trimmed, forKey: "ustwo_google_maps_api_key")
            }
        }
    }

    // Authorized in-memory media thumbnail cache (wiped on lock/logout/role switch; never holds one-time items!)
    public var mediaCache: [UUID: Data] = [:]
    public var mediaThumbnailCache: [UUID: Data] = [:]

    // Preview clean-screenshot mode & Dark Mode QA override
    public var hidePreviewChromeForCapture: Bool = false
    public var forceDarkMode: Bool = false

    public init(
        config: AppConfig = .fromBundle(),
        clock: ClockProtocol = SystemClock(),
        secureStore: SecureStoreProtocol = KeychainStore(),
        gateway: BackendGatewayProtocol? = nil,
        modelContext: ModelContext? = nil,
        seenStore: MomentSeenStore = MomentSeenStore()
    ) {
        self.baseConfig = config
        let effectiveConfig = (gateway == nil) ? config.applyingRuntimeOverride(from: secureStore) : config
        self.config = effectiveConfig
        self.clock = clock
        self.secureStore = secureStore
        self.seenStore = seenStore
        self.mediaStore = ProtectedMediaStore(userNamespace: secureStore.getString(forKey: KeychainStore.Key.userId) ?? "guest")
        self.widgetStore = WidgetSnapshotStore(appGroupIdentifier: effectiveConfig.appGroupIdentifier)
        let resolvedGateway = gateway ?? SupabaseBackendGateway(config: config, secureStore: secureStore)
        self.gateway = resolvedGateway
        self.appLock = AppLockManager(store: secureStore)
        self.syncEngine = SyncEngine(gateway: resolvedGateway, mediaStore: self.mediaStore, clock: clock, modelContext: modelContext)
        self.realtime = RealtimeCoordinator()
        self.locationService = LocationPrivacyService(gateway: resolvedGateway, syncEngine: self.syncEngine, clock: clock)
        self.weatherService = HomeWeatherService()
        self.notificationService = NotificationService(config: effectiveConfig, gateway: resolvedGateway, secureStore: secureStore)
        self.voiceHaptic = VoiceAndHapticService()
        self.autoStatus = AutoStatusService()

        #if USTWO_PREVIEW
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--clean-screenshots") {
            self.hidePreviewChromeForCapture = true
        }
        if args.contains("--dark-mode") {
            self.forceDarkMode = true
        }
        #endif

        if !effectiveConfig.isConfigured && gateway == nil {
            self.authRoute = .unconfigured
        }

        self.realtime.onRefreshSignal = { [weak self] in
            await self?.refreshDelta()
        }
        self.locationService.onOwnLocationUpdated = { [weak self] loc in
            self?.autoStatus.ingestLocationFix(loc)
        }
        self.autoStatus.onPublishAutoStatus = { [weak self] detected in
            await self?.publishAutoDetectedStatus(detected)
        }
        UsTwoShortcutBridge.shared.onApplyStatus = { [weak self] preset, customText in
            await self?.applyShortcutStatus(preset: preset, customText: customText)
        }
    }

    // MARK: - Runtime Server Connection Management (SideStore / Self-Hosted Supabase)

    public var hasCustomServerOverride: Bool {
        AppConfig.hasRuntimeOverride(in: secureStore)
    }

    /// Saves a validated Supabase Project URL + Publishable/anon key into device-local Keychain.
    /// Allows configuring or switching servers right on iPhone without rebuilding the IPA.
    public func saveRuntimeServerConfig(urlString: String, publishableKey: String) async throws {
        let validated = try AppConfig.validateRuntimeInput(urlString: urlString, publishableKey: publishableKey)
        let previousURL = config.supabaseURL?.absoluteString.lowercased()
        let isSwitchingServer = previousURL != nil && previousURL != validated.url.absoluteString.lowercased()

        if isSwitchingServer && authRoute == .ready {
            await signOut()
        }

        try secureStore.setString(validated.url.absoluteString, forKey: KeychainStore.Key.customSupabaseURL)
        try secureStore.setString(validated.key, forKey: KeychainStore.Key.customSupabasePublishableKey)
        self.config = baseConfig.applyingRuntimeOverride(from: secureStore)
        self.notificationService.updateConfig(self.config)

        if authRoute == .unconfigured {
            authRoute = .login
        }
    }

    /// Removes device-local Keychain server override and falls back to Info.plist build config.
    public func clearRuntimeServerConfig() async {
        if authRoute == .ready {
            await signOut()
        }
        secureStore.delete(forKey: KeychainStore.Key.customSupabaseURL)
        secureStore.delete(forKey: KeychainStore.Key.customSupabasePublishableKey)
        self.config = baseConfig
        self.notificationService.updateConfig(self.config)
        if !self.config.isConfigured {
            authRoute = .unconfigured
        } else {
            authRoute = .login
        }
    }

    /// Lightweight live connectivity check against `<url>/auth/v1/settings` using the publishable key.
    public func testServerConnection(urlString: String, publishableKey: String) async -> (ok: Bool, message: String) {
        let validated: (url: URL, key: String)
        do {
            validated = try AppConfig.validateRuntimeInput(urlString: urlString, publishableKey: publishableKey)
        } catch {
            return (false, error.localizedDescription)
        }

        let settingsURL = validated.url.appendingPathComponent("auth/v1/settings")
        var req = URLRequest(url: settingsURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 8
        req.setValue(validated.key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(validated.key)", forHTTPHeaderField: "Authorization")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                return (false, "Không nhận được phản hồi hợp lệ từ máy chủ.")
            }
            if http.statusCode == 200 {
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let disableSignup = json["disable_signup"] as? Bool,
                   disableSignup == false {
                    return (true, "Kết nối thành công! Lưu ý: hãy tắt 'Allow new users to sign up' trong Supabase Auth để khóa chỉ 2 người dùng.")
                }
                return (true, "Kết nối máy chủ Supabase thành công và đã khóa đăng ký công khai.")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return (false, "Máy chủ từ chối khóa (HTTP \(http.statusCode)). Hãy kiểm tra lại Publishable / anon key.")
            }
            return (false, "Máy chủ trả về mã HTTP \(http.statusCode). Hãy kiểm tra lại Project URL.")
        } catch {
            return (false, "Không thể kết nối tới máy chủ: \(error.localizedDescription)")
        }
    }

    // MARK: - B01 Honest Partner Status (never fake online dot!)

    /// Returns user's own status ONLY when unexpired.
    public var activeOwnStatus: PartnerStatusDTO? {
        guard let st = ownStatus else { return nil }
        if let exp = st.expiresAt, clock.now >= exp { return nil }
        return st
    }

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

    // MARK: - V6 Avatar & Independent Couple Cover Resolution (Section 3.2)

    /// Priority: viewer's custom partner avatar -> partner's real avatar -> nil (initials fallback).
    public var resolvedPartnerAvatarMediaId: UUID? {
        viewerOverrides.customPartnerAvatarMediaId ?? couple?.partnerAvatarMediaId
    }

    public var resolvedPartnerAvatarData: Data? {
        guard let mid = resolvedPartnerAvatarMediaId else { return nil }
        return mediaCache[mid]
    }

    public var resolvedSelfAvatarData: Data? {
        guard let mid = couple?.selfAvatarMediaId else { return nil }
        return mediaCache[mid]
    }

    /// Independent couple cover photo (couples.cover_media_id) — NEVER overwritten automatically by moments.first!
    public var resolvedCoupleCoverData: Data? {
        guard let mid = couple?.coverMediaId else { return nil }
        return mediaCache[mid]
    }

    // MARK: - Authorized Media Loader (B05)

    public func loadMediaData(mediaId: UUID) async -> Data? {
        if let cached = mediaCache[mediaId] { return cached }
        let epoch = mediaRequestEpoch
        if let request = fullMediaRequests[mediaId], request.epoch == epoch {
            let data = await request.task.value
            guard epoch == mediaRequestEpoch,
                  fullMediaRequests[mediaId]?.token == request.token || mediaCache[mediaId] != nil else { return nil }
            if let data {
                mediaCache[mediaId] = data
                fullResolutionMediaIds.insert(mediaId)
            }
            return data
        }
        let token = UUID()
        let gateway = self.gateway
        let task = Task<Data?, Never> { try? await gateway.fetchMediaData(mediaId: mediaId) }
        fullMediaRequests[mediaId] = InFlightMediaRequest(token: token, epoch: epoch, task: task)
        let data = await task.value
        guard epoch == mediaRequestEpoch, fullMediaRequests[mediaId]?.token == token else { return nil }
        if fullMediaRequests[mediaId]?.token == token { fullMediaRequests.removeValue(forKey: mediaId) }
        if let data {
            mediaCache[mediaId] = data
            fullResolutionMediaIds.insert(mediaId)
        }
        return data
    }

    public func loadMediaThumbnailData(mediaId: UUID) async -> Data? {
        if let cached = mediaThumbnailCache[mediaId] { return cached }
        if let moment = moments.first(where: { $0.mediaId == mediaId }), let thumbnail = moment.localThumbnailData {
            mediaThumbnailCache[mediaId] = thumbnail
            return thumbnail
        }
        if let moment = partnerMoments.first(where: { $0.mediaId == mediaId }), let thumbnail = moment.localThumbnailData {
            mediaThumbnailCache[mediaId] = thumbnail
            return thumbnail
        }
        let epoch = mediaRequestEpoch
        if let request = thumbnailRequests[mediaId], request.epoch == epoch {
            let thumbnail = await request.task.value
            guard epoch == mediaRequestEpoch,
                  thumbnailRequests[mediaId]?.token == request.token || mediaThumbnailCache[mediaId] != nil else { return nil }
            if let thumbnail { mediaThumbnailCache[mediaId] = thumbnail }
            return thumbnail
        }
        let token = UUID()
        let gateway = self.gateway
        let task = Task<Data?, Never> { @MainActor in
            guard let data = try? await gateway.fetchMediaThumbnailData(mediaId: mediaId) else { return nil }
            if CameraMediaProcessor.isMP4VideoData(data) {
                return await Task.detached(priority: .utility, operation: {
                    CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 960)
                }).value
            }
            return data
        }
        thumbnailRequests[mediaId] = InFlightMediaRequest(token: token, epoch: epoch, task: task)
        let thumbnail = await task.value
        guard epoch == mediaRequestEpoch, thumbnailRequests[mediaId]?.token == token else { return nil }
        if thumbnailRequests[mediaId]?.token == token { thumbnailRequests.removeValue(forKey: mediaId) }
        if let thumbnail { mediaThumbnailCache[mediaId] = thumbnail }
        return thumbnail
    }

    /// Loads the authorized full asset even when a thumbnail with the same ID is already cached.
    public func loadFullResolutionMomentMediaData(mediaId: UUID) async -> Data? {
        if fullResolutionMediaIds.contains(mediaId), let cached = mediaCache[mediaId] { return cached }
        return await loadMediaData(mediaId: mediaId)
    }

    /// Drops only the scoped media caches for a recalled moment. Avatar, cover and other moment data stay intact.
    public func purgeMomentMediaCache(mediaId: UUID) {
        cancelMediaRequests(mediaId: mediaId)
        mediaCache.removeValue(forKey: mediaId)
        mediaThumbnailCache.removeValue(forKey: mediaId)
        fullResolutionMediaIds.remove(mediaId)
    }

    private func cancelMediaRequests(mediaId: UUID? = nil) {
        if let mediaId {
            fullMediaRequests.removeValue(forKey: mediaId)?.task.cancel()
            thumbnailRequests.removeValue(forKey: mediaId)?.task.cancel()
            return
        }
        mediaRequestEpoch = UUID()
        fullMediaRequests.values.forEach { $0.task.cancel() }
        thumbnailRequests.values.forEach { $0.task.cancel() }
        fullMediaRequests.removeAll()
        thumbnailRequests.removeAll()
    }

    private func setMediaCacheScope(for summary: CoupleSummary) {
        let next = MediaCacheScope(viewerId: activeUserId, coupleId: summary.id, pairVersion: summary.pairVersion)
        guard mediaCacheScope != next else { return }
        cancelMediaRequests()
        mediaCache.removeAll()
        mediaThumbnailCache.removeAll()
        fullResolutionMediaIds.removeAll()
        mediaCacheScope = next
    }

    private func clearMediaCache() {
        cancelMediaRequests()
        mediaCache.removeAll()
        mediaThumbnailCache.removeAll()
        fullResolutionMediaIds.removeAll()
        mediaCacheScope = nil
    }

    // MARK: - Auth & Device Lifecycle

    public func restoreSessionIfAvailable() async {
        guard authRoute != .unconfigured else { return }
        guard let session = await gateway.restoreAuthSession() else {
            activeUserId = nil
            syncEngine.updateActiveSenderForReconnect(nil)
            authRoute = .login
            return
        }
        activeUserId = session.userId
        syncEngine.updateActiveSenderForReconnect(session.userId)
        await verifyDeviceAndLoadCouple()
    }

    public func signIn(email: String, password: String) async throws {
        let session = try await gateway.signIn(email: email, password: password)
        activeUserId = session.userId
        syncEngine.updateActiveSenderForReconnect(session.userId)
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
        } catch BackendError.unauthenticated {
            secureStore.delete(forKey: KeychainStore.Key.accessToken)
            secureStore.delete(forKey: KeychainStore.Key.refreshToken)
            secureStore.delete(forKey: KeychainStore.Key.deviceSessionId)
            activeUserId = nil
            syncEngine.updateActiveSenderForReconnect(nil)
            globalBannerMessage = BackendError.unauthenticated.localizedDescription
            authRoute = .login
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
            flushPendingDeepLinkAfterUnlock()
        } else {
            authRoute = .pairConfirmation
        }
    }

    public func disconnectPair() async throws {
        guard let coupleId = couple?.id else { return }
        try await gateway.disconnectPair(coupleId: coupleId)
        voiceHaptic.stopAllPlayback()
        voiceHaptic.cancelRecording()
        autoStatus.stopMonitoring()
        await locationService.stopSharingImmediately(revertToPrevious: false)
        locationService.clearPartnerState()
        weatherService.reset()
        realtime.detach()
        syncEngine.purgeAllPendingForUserSwitchOrRevoke()
        mediaStore.purgeAll()
        clearMediaCache()
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
        notificationService.cancelAllCalendarReminders()
        moments = []
        partnerMoments = []
        savedMomentIds = []
        seenMomentIds = []
        momentReactions = [:]
        messages = []
        savedPlaces = []
        calendarEventsSnapshot = nil
        sharedListsSnapshot = nil
        activitySnapshotCoupleId = nil
        usPath = []
        replyingToMessage = nil
        focusedMomentId = nil
        focusedMessageId = nil
        focusedLetterId = nil
        appLock.pendingDeepLink = nil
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
        autoStatus.stopMonitoring()
        realtime.detach()
        await locationService.stopSharingImmediately(revertToPrevious: false)
        locationService.clearPartnerState()
        weatherService.reset()
        syncEngine.purgeAllPendingForUserSwitchOrRevoke()
        mediaStore.purgeAll()
        clearMediaCache()
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
        notificationService.cancelAllCalendarReminders()
        moments = []
        partnerMoments = []
        hasMoreOwnMoments = false
        isLoadingOwnMomentsPage = false
        ownMomentHistoryLoadError = nil
        hasMorePartnerMoments = false
        seenMomentIds = []
        savedMomentIds = []
        momentReactions = [:]
        ownStatus = nil
        partnerStatus = nil
        unseenPartnerMomentCount = 0
        selectedHomeMomentId = nil
        draftRepliesByMomentId = [:]
        pendingIncomingPartnerCountBanner = 0
        messages = []
        savedPlaces = []
        calendarEventsSnapshot = nil
        sharedListsSnapshot = nil
        activitySnapshotCoupleId = nil
        usPath = []
        couple = nil
        activeUserId = nil
        syncEngine.updateActiveSenderForReconnect(nil)
        replyingToMessage = nil
        focusedMomentId = nil
        focusedMessageId = nil
        focusedLetterId = nil
        appLock.pendingDeepLink = nil
        lastSeq = 0
    }

    private func loadCoupleAndBootstrap() async throws {
        let summary = try await gateway.fetchCoupleSummary()
        self.couple = summary
        switch summary.status {
        case "active":
            authRoute = .ready
            await bootstrapActiveCouple(summary)
            flushPendingDeepLinkAfterUnlock()
        case "disconnected":
            authRoute = .disconnected
        default:
            authRoute = .pairConfirmation
        }
    }

    private func bootstrapActiveCouple(_ summary: CoupleSummary) async {
        setMediaCacheScope(for: summary)
        realtime.attach(coupleId: summary.id)
        if var settings = try? await gateway.fetchSharingSettings(coupleId: summary.id) {
            settings.locationMode = .smart
            settings.locationPrecision = .precise
            self.sharingSettings = settings
            locationService.configure(coupleId: summary.id, ownerId: activeUserId, settings: settings)
        } else {
            locationService.configure(coupleId: summary.id, ownerId: activeUserId, settings: .privacyDefault)
        }
        #if !USTWO_PREVIEW
        await locationService.ensureDefaultSharingOnMapOpen()
        #endif
        #if USTWO_PREVIEW
        if let gw = gateway as? PreviewBackendGateway {
            let role = await gw.store.activeRole
            if let own = await gw.store.locationByRole[role] {
                let loc = CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: own.lat, longitude: own.lng),
                    altitude: 0,
                    horizontalAccuracy: own.acc,
                    verticalAccuracy: own.acc,
                    timestamp: own.measuredAt
                )
                locationService.seedPreviewOwnFix(
                    location: loc,
                    liveExpiresAt: own.mode == .live ? own.liveExp : nil,
                    lastSuccessfulPublishAt: clock.now.addingTimeInterval(-120)
                )
            }
        }
        #endif
        if let ov = try? await gateway.fetchViewerOverrides() {
            self.viewerOverrides = ov
        }
        // Load durable viewer-private seen & saved sets scoped by (viewerId, coupleId, pairVersion)
        if let uid = activeUserId {
            self.seenMomentIds = seenStore.seenIds(viewerId: uid, coupleId: summary.id, pairVersion: summary.pairVersion)
            self.savedMomentIds = seenStore.savedIds(viewerId: uid, coupleId: summary.id, pairVersion: summary.pairVersion)
        }
        // Reset Home partner stream cleanly for this role/session
        self.partnerMoments = []
        self.selectedHomeMomentId = nil
        self.draftRepliesByMomentId = [:]
        // Preload avatars & couple cover asynchronously without blocking launch
        await preloadIdentityMedia(for: summary)
        #if !USTWO_PREVIEW
        autoStatus.startMonitoring()
        #endif
        await flushPendingShortcutStatusIfAny()
        await refreshDelta()
        await syncEngine.flushAllPending(activeSenderId: activeUserId)
    }

    public func preloadIdentityMedia(for summary: CoupleSummary) async {
        let ids: [UUID] = [
            viewerOverrides.customPartnerAvatarMediaId,
            summary.partnerAvatarMediaId,
            summary.selfAvatarMediaId,
            summary.coverMediaId
        ].compactMap { $0 }
        for mid in Set(ids) {
            _ = await loadMediaData(mediaId: mid)
        }
    }

    // MARK: - Delta Sync, V6 Partner Pagination & Seen Tracking

    public func refreshDelta() async {
        guard authRoute == .ready, let couple else { return }
        let savedPlacesOwnerId = activeUserId
        if savedPlacesSnapshotCoupleId != couple.id || savedPlacesSnapshotOwnerId != savedPlacesOwnerId {
            savedPlaces = []
            savedPlacesSnapshotCoupleId = couple.id
            savedPlacesSnapshotOwnerId = savedPlacesOwnerId
            autoStatus.updateSavedPlaces([])
            locationService.updateOwnSavedPlaces([])
        }
        sharedListsSnapshotGeneration &+= 1
        let sharedListsRequestGeneration = sharedListsSnapshotGeneration
        if activitySnapshotCoupleId != couple.id {
            activitySnapshotCoupleId = couple.id
            calendarEventsSnapshot = nil
            sharedListsSnapshot = nil
        }
        do {
            async let newMoments = gateway.fetchMoments(coupleId: couple.id, limit: 60)
            async let partnerPage = gateway.fetchPartnerMomentsPage(coupleId: couple.id, beforeCreatedAt: nil, beforeId: nil, limit: 30)
            async let newMessages = gateway.fetchMessages(coupleId: couple.id, afterSeq: 0, limit: 150)
            async let oStatus = gateway.fetchOwnStatus(coupleId: couple.id)
            async let pStatus = gateway.fetchPartnerStatus(coupleId: couple.id)
            async let mReactions = gateway.fetchMomentReactions(coupleId: couple.id)
            async let lettersList = gateway.fetchLetters(coupleId: couple.id)
            async let touchesList = gateway.fetchRecentTouches(coupleId: couple.id, limit: 30)
            async let calendarList = gateway.fetchCalendarEvents(coupleId: couple.id)
            async let sharedListsList = gateway.fetchSharedLists(coupleId: couple.id)
            async let savedPlacesList = gateway.fetchSavedPlaces(coupleId: couple.id)

            let fetchedMoments = try await newMoments
            let fetchedPartnerPage = try await partnerPage
            let fetchedMessages = try await newMessages
            let ownStatusResult = try? await oStatus
            let fetchedStatus = try await pStatus
            let fetchedMomentReactions = (try? await mReactions) ?? [:]
            let fetchedLetters = (try? await lettersList) ?? []
            let fetchedTouches = (try? await touchesList) ?? []
            let fetchedCalendarResult = try? await calendarList
            let fetchedSharedLists = try? await sharedListsList
            let fetchedPlaces = try? await savedPlacesList

            self.moments = fetchedMoments.filter { $0.recalledAt == nil }
            hasMoreOwnMoments = true
            ownMomentHistoryLoadError = nil
            for m in self.moments {
                if let d = m.localThumbnailData {
                    mediaThumbnailCache[m.mediaId] = d
                }
            }

            mergePartnerMomentsPage(fetchedPartnerPage, isRefreshHead: true)
            mergeMessages(fetchedMessages)
            // Reflect both set AND cleared own status accurately
            if let ownOpt = ownStatusResult {
                self.ownStatus = ownOpt
                autoStatus.syncCurrentServerStatus(ownOpt)
            }
            self.partnerStatus = fetchedStatus
            if !fetchedMomentReactions.isEmpty || momentReactions.isEmpty {
                self.momentReactions = fetchedMomentReactions
            }
            self.unreadLettersCount = fetchedLetters.filter { $0.recipientId == activeUserId && $0.openedAt == nil && $0.status != "draft" && $0.status != "cancelled" }.count
            processFetchedTouches(fetchedTouches)
            if let fetchedCalendarResult {
                let fetchedCalendar = fetchedCalendarResult.sorted { $0.startsAt < $1.startsAt }
                calendarEventsSnapshot = fetchedCalendar
                autoStatus.updateCalendarEvents(fetchedCalendar)
                await notificationService.syncCalendarEventReminders(fetchedCalendar)
            }
            if let fetchedSharedLists, sharedListsRequestGeneration == sharedListsSnapshotGeneration {
                sharedListsSnapshot = fetchedSharedLists
            }
            if let fetchedPlaces,
               self.couple?.id == couple.id,
               self.activeUserId == savedPlacesOwnerId {
                savedPlaces = fetchedPlaces
                savedPlacesSnapshotCoupleId = couple.id
                self.savedPlacesSnapshotOwnerId = savedPlacesOwnerId
                autoStatus.updateSavedPlaces(fetchedPlaces)
                locationService.updateOwnSavedPlaces(fetchedPlaces, republishIfChanged: true)
            }
            await flushPendingShortcutStatusIfAny()
            await locationService.refreshPartnerLocation()
            let missingIdentityMedia = [
                couple.coverMediaId,
                couple.selfAvatarMediaId,
                resolvedPartnerAvatarMediaId
            ].compactMap { $0 }.contains { mediaCache[$0] == nil }
            if missingIdentityMedia {
                await preloadIdentityMedia(for: couple)
            }
            updateWidgetSnapshot()
        } catch BackendError.deviceRevoked {
            await handleSessionRevoked()
        } catch {
            // Preserve cached state when offline; OfflineStatusBanner reflects status
        }
    }

    /// Applies the current list state and invalidates older in-flight refresh results.
    public func recordSharedListsSnapshot(_ items: [SharedListItem]) {
        sharedListsSnapshotGeneration &+= 1
        sharedListsSnapshot = items
    }

    public func reactToMoment(_ moment: MomentItem, emoji: String) async throws {
        guard let couple, let uid = activeUserId else { return }
        let previous = momentReactions[moment.id]
        let requestToken = UUID()
        momentReactionRequestTokens[moment.id] = requestToken
        var map = momentReactions[moment.id] ?? [:]
        map[uid] = emoji
        momentReactions[moment.id] = map
        do {
            try await gateway.reactToMoment(coupleId: couple.id, momentId: moment.id, emoji: emoji)
            if momentReactionRequestTokens[moment.id] == requestToken {
                momentReactionRequestTokens.removeValue(forKey: moment.id)
            }
        } catch {
            if momentReactionRequestTokens[moment.id] == requestToken {
                momentReactions[moment.id] = previous
                momentReactionRequestTokens.removeValue(forKey: moment.id)
            }
            throw error
        }
    }

    public func deleteMoment(_ moment: MomentItem) async throws {
        guard moment.senderId == activeUserId else {
            throw BackendError.forbidden("Chỉ người đăng mới có thể thu hồi khoảnh khắc này.")
        }
        try await gateway.deleteMoment(momentId: moment.id)
        if let uid = activeUserId, let couple {
            seenStore.setSaved(false, momentId: moment.id, viewerId: uid, coupleId: couple.id, pairVersion: couple.pairVersion)
        }
        moments.removeAll { $0.id == moment.id }
        partnerMoments.removeAll { $0.id == moment.id }
        momentReactions.removeValue(forKey: moment.id)
        savedMomentIds.remove(moment.id)
        seenMomentIds.remove(moment.id)
        draftRepliesByMomentId.removeValue(forKey: moment.id)
        cancelMediaRequests(mediaId: moment.mediaId)
        mediaCache.removeValue(forKey: moment.mediaId)
        mediaThumbnailCache.removeValue(forKey: moment.mediaId)
        fullResolutionMediaIds.remove(moment.mediaId)
        if selectedHomeMomentId == moment.id {
            var candidates: [UUID: MomentItem] = [:]
            for candidate in moments + partnerMoments where candidate.recalledAt == nil {
                candidates[candidate.id] = candidate
            }
            selectedHomeMomentId = candidates.values.sorted {
                ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString)
            }.first?.id
        }
        for idx in messages.indices where messages[idx].momentId == moment.id {
            messages[idx].recalledAt = clock.now
            messages[idx].body = nil
            messages[idx].isPinned = false
        }
        updateWidgetSnapshot()
    }

    /// Batch-persists saved state (B03) as true for every ID in `ids` without toggling already-saved items off.
    public func saveMomentsBatch(_ ids: Set<UUID>) {
        guard !ids.isEmpty, let uid = activeUserId, let couple else { return }
        for momentId in ids {
            savedMomentIds.insert(momentId)
            seenStore.setSaved(true, momentId: momentId, viewerId: uid, coupleId: couple.id, pairVersion: couple.pairVersion)
        }
    }

    public func updateSelfBirthday(_ birthday: Date?) async throws {
        try await gateway.updateProfileBirthday(birthday)
        self.couple?.selfBirthday = birthday
    }

    public func clearOwnStatus() async throws {
        guard let couple else { return }
        self.ownStatus = nil
        try await gateway.clearOwnStatus(coupleId: couple.id)
    }

    public static func formatStatusDisplay(_ status: PartnerStatusDTO?) -> String? {
        guard let status else { return nil }
        let note = status.customText?.trimmingCharacters(in: .whitespacesAndNewlines)
        if status.preset == .custom {
            return (note?.isEmpty == false) ? note : nil
        }
        let base = status.preset.labelVi
        if let note, !note.isEmpty {
            return "\(base) · \(note)"
        }
        return base
    }

    public func publishAutoDetectedStatus(_ detected: AutoDetectedStatus) async {
        guard authRoute == .ready, let coupleId = couple?.id else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBat = UIDevice.current.batteryLevel
        let measuredBattery: Int? = (sharingSettings.shareBattery && rawBat >= 0) ? Int(rawBat * 100) : nil
        let isCharging: Bool? = sharingSettings.shareCharging
            ? (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
            : nil

        let dto = PartnerStatusDTO(
            preset: detected.preset,
            customText: detected.preset == .custom ? detected.customText : nil,
            moodEmoji: nil,
            expiresAt: nil,
            batteryLevel: measuredBattery,
            isCharging: isCharging,
            batteryMeasuredAt: measuredBattery != nil ? clock.now : nil,
            activityLabel: nil,
            lastActiveAt: clock.now,
            updatedAt: clock.now
        )
        do {
            try await gateway.updateOwnStatus(coupleId: coupleId, status: dto)
            self.ownStatus = dto
            autoStatus.syncCurrentServerStatus(dto)
            updateWidgetSnapshot()
        } catch {
            // Transient background error; next evaluation cycle retries automatically
        }
    }

    public func applyShortcutStatus(preset: StatusPreset, customText: String?) async {
        guard authRoute == .ready, let coupleId = couple?.id else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBat = UIDevice.current.batteryLevel
        let measuredBattery: Int? = (sharingSettings.shareBattery && rawBat >= 0) ? Int(rawBat * 100) : nil
        let isCharging: Bool? = sharingSettings.shareCharging
            ? (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
            : nil
        let dto = PartnerStatusDTO(
            preset: preset,
            customText: preset == .custom ? customText : nil,
            moodEmoji: nil,
            expiresAt: nil,
            batteryLevel: measuredBattery,
            isCharging: isCharging,
            batteryMeasuredAt: measuredBattery != nil ? clock.now : nil,
            activityLabel: nil,
            lastActiveAt: clock.now,
            updatedAt: clock.now
        )
        do {
            try await gateway.updateOwnStatus(coupleId: coupleId, status: dto)
            self.ownStatus = dto
            autoStatus.syncCurrentServerStatus(dto)
            autoStatus.recordManualOverride(durationSeconds: 3 * 3600, now: clock.now)
            updateWidgetSnapshot()
        } catch {
            // Retry on next foreground refresh via pending shortcut storage
        }
    }

    private func flushPendingShortcutStatusIfAny() async {
        guard let raw = UserDefaults.standard.dictionary(forKey: "ustwo.pending_shortcut_status") as? [String: String],
              let presetRaw = raw["preset"],
              let preset = StatusPreset(rawValue: presetRaw) else {
            return
        }
        let requestedTs = Double(raw["requestedAt"] ?? "") ?? 0
        UserDefaults.standard.removeObject(forKey: "ustwo.pending_shortcut_status")
        guard clock.now.timeIntervalSince1970 - requestedTs <= 30 * 60 else { return }
        let custom = raw["customText"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        await applyShortcutStatus(preset: preset, customText: (custom?.isEmpty == false) ? custom : nil)
    }

    /// Merges a cursor page of partner moments without discarding older already-loaded pages or jumping scroll!
    public func mergePartnerMomentsPage(_ page: MomentPageResult, isRefreshHead: Bool) {
        guard let couple, let uid = activeUserId else { return }
        let serverSeen = Set(page.items.filter { $0.isSeenByViewer == true }.map(\.id))
        if !serverSeen.isEmpty {
            seenStore.mergeServerSeenIds(serverSeen, viewerId: uid, coupleId: couple.id, pairVersion: couple.pairVersion)
            seenMomentIds.formUnion(serverSeen)
        }

        let previousNewestId = partnerMoments.first?.id
        let momentsMetaById = Dictionary(uniqueKeysWithValues: moments.map { ($0.id, $0) })
        var byId = Dictionary(uniqueKeysWithValues: partnerMoments.map { ($0.id, $0) })
        for item in page.items where item.recalledAt == nil {
            if let d = item.localThumbnailData {
                mediaThumbnailCache[item.mediaId] = d
            }
            let fallback = byId[item.id] ?? momentsMetaById[item.id]
            byId[item.id] = item.mergingMediaMetadata(from: fallback)
        }
        // Remove any recalled moments reported missing only when explicitly recalled
        let merged = byId.values
            .filter { $0.recalledAt == nil && $0.senderId == couple.partnerId }
            .sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id.uuidString > $1.id.uuidString
            }

        self.partnerMoments = merged
        if !isRefreshHead || partnerMoments.count <= 30 {
            self.hasMorePartnerMoments = page.hasMore
        } else if page.hasMore {
            self.hasMorePartnerMoments = true
        }

        // Reconcile any locally-seen moments that server hasn't acknowledged yet (offline-to-online catch-up!)
        let pendingLocalSeenIds = page.items
            .filter { $0.recalledAt == nil && $0.isSeenByViewer != true && seenMomentIds.contains($0.id) }
            .map(\.id)
        if !pendingLocalSeenIds.isEmpty {
            let cid = couple.id
            Task {
                for pendingId in pendingLocalSeenIds {
                    try? await self.gateway.markMomentSeen(coupleId: cid, momentId: pendingId)
                }
            }
        }

        // Compute honest unseen count combining server total & local optimistic marks
        let adjustedServerUnseen = max(0, page.unseenTotalCount - pendingLocalSeenIds.count)
        let localUnseenInLoaded = merged.filter { !seenMomentIds.contains($0.id) }.count
        self.unseenPartnerMomentCount = max(adjustedServerUnseen, localUnseenInLoaded)

        // Preserve user's current selection if valid; never yank them away while reading older photo or typing!
        if let currentId = selectedHomeMomentId,
           merged.contains(where: { $0.id == currentId }) || moments.contains(where: { $0.id == currentId && $0.recalledAt == nil }) {
            if let newest = merged.first, let prev = previousNewestId, newest.id != prev, currentId != newest.id {
                pendingIncomingPartnerCountBanner += 1
            }
        } else {
            selectedHomeMomentId = merged.first?.id
        }
    }

    /// Loads the next page of the current user's own archive without changing the active feed selection.
    @discardableResult
    public func loadMoreOwnMoments(pageSize: Int = 30) async -> Bool {
        guard let couple, let uid = activeUserId,
              hasMoreOwnMoments, !isLoadingOwnMomentsPage else { return false }
        let oldestOwn = moments
            .filter { $0.senderId == uid && $0.recalledAt == nil }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .first
        isLoadingOwnMomentsPage = true
        ownMomentHistoryLoadError = nil
        defer { isLoadingOwnMomentsPage = false }
        do {
            let page = try await gateway.fetchOwnMomentsPage(
                coupleId: couple.id,
                senderId: uid,
                beforeCreatedAt: oldestOwn?.createdAt,
                beforeId: oldestOwn?.id,
                limit: pageSize
            )
            guard self.couple?.id == couple.id, self.activeUserId == uid else { return false }
            var byId = Dictionary(uniqueKeysWithValues: moments.map { ($0.id, $0) })
            for item in page.items where item.recalledAt == nil && item.senderId == uid {
                byId[item.id] = item
            }
            moments = byId.values.sorted {
                ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString)
            }
            hasMoreOwnMoments = page.hasMore
            if page.items.isEmpty && page.hasMore {
                ownMomentHistoryLoadError = "Chưa tải được lịch sử của bạn. Hãy thử lại."
            }
            return !page.items.isEmpty
        } catch {
            ownMomentHistoryLoadError = "Chưa tải được lịch sử của bạn. Kiểm tra kết nối rồi thử lại."
            return false
        }
    }

    /// Loads next older cursor page of partner moments (supports 125+ history cleanly without duplicate or scroll jump).
    @discardableResult
    public func loadMorePartnerMoments(pageSize: Int = 30) async -> Bool {
        guard let couple, hasMorePartnerMoments, !isLoadingPartnerMomentsPage else { return false }
        guard let oldest = partnerMoments.last else {
            partnerMomentHistoryLoadError = "Chưa tải được lịch sử khoảnh khắc. Hãy thử lại."
            return false
        }
        isLoadingPartnerMomentsPage = true
        defer { isLoadingPartnerMomentsPage = false }
        do {
            let page = try await gateway.fetchPartnerMomentsPage(
                coupleId: couple.id,
                beforeCreatedAt: oldest.createdAt,
                beforeId: oldest.id,
                limit: pageSize
            )
            mergePartnerMomentsPage(page, isRefreshHead: false)
            self.hasMorePartnerMoments = page.hasMore
            partnerMomentHistoryLoadError = page.items.isEmpty && page.hasMore
                ? "Chưa tải được lịch sử khoảnh khắc. Hãy thử lại."
                : nil
            return !page.items.isEmpty
        } catch {
            partnerMomentHistoryLoadError = "Chưa tải được lịch sử khoảnh khắc. Kiểm tra kết nối rồi thử lại."
            return false
        }
    }

    /// Marks an authorized partner moment as seen ONLY after real visibility qualification (V6 Section 4.2).
    public func commitMomentSeen(_ momentId: UUID) async {
        guard let couple, let uid = activeUserId else { return }
        guard let target = partnerMoments.first(where: { $0.id == momentId && $0.recalledAt == nil && $0.senderId == couple.partnerId }) else {
            return
        }
        guard !seenMomentIds.contains(target.id) else { return }

        seenMomentIds.insert(target.id)
        seenStore.markSeen(momentId: target.id, viewerId: uid, coupleId: couple.id, pairVersion: couple.pairVersion)
        unseenPartnerMomentCount = max(0, unseenPartnerMomentCount - 1)

        do {
            try await gateway.markMomentSeen(coupleId: couple.id, momentId: target.id)
            guard activeUserId == uid, self.couple?.id == couple.id,
                  self.couple?.pairVersion == couple.pairVersion else { return }
            if let freshCount = try? await gateway.fetchUnseenPartnerMomentsCount(coupleId: couple.id) {
                guard activeUserId == uid, self.couple?.id == couple.id,
                      self.couple?.pairVersion == couple.pairVersion else { return }
                unseenPartnerMomentCount = freshCount
            }
        } catch {
            // Kept durably in local MomentSeenStore; will reconcile idempotently on next sync
        }
    }

    /// Jumps to the oldest unseen partner moment across full history (auto-paginating older pages if needed — V6-03/V6-05).
    public func jumpToOldestUnseenPartnerMoment() async -> UUID? {
        partnerMomentHistoryLoadError = nil
        while hasMorePartnerMoments && partnerMoments.filter({ !seenMomentIds.contains($0.id) }).count < unseenPartnerMomentCount {
            let previousOldestId = partnerMoments.last?.id
            let loaded = await loadMorePartnerMoments(pageSize: 40)
            if !loaded {
                if hasMorePartnerMoments || partnerMomentHistoryLoadError != nil {
                    partnerMomentHistoryLoadError = partnerMomentHistoryLoadError ?? "Chưa tải đủ lịch sử để tìm khoảnh khắc cũ nhất. Hãy thử lại."
                    return nil
                }
                break
            }
            if hasMorePartnerMoments, partnerMoments.last?.id == previousOldestId {
                partnerMomentHistoryLoadError = "Chưa tải thêm được khoảnh khắc cũ hơn. Hãy thử lại."
                return nil
            }
        }
        // Chronological oldest unseen (partnerMoments is newest-first, so .last unseen is oldest!)
        return partnerMoments.reversed().first(where: { $0.recalledAt == nil && !seenMomentIds.contains($0.id) })?.id
    }

    /// Resolves real linked chat message ID for any moment (even outside current Chat page — V6 Section 4.3 / V6-06).
    public func resolveLinkedMessageId(for moment: MomentItem) async -> UUID? {
        if let local = messages.first(where: { $0.momentId == moment.id && $0.recalledAt == nil }) {
            return local.id
        }
        guard let couple else { return nil }
        return try? await gateway.findMessageId(forMomentId: moment.id, coupleId: couple.id)
    }

    /// Updates couple cover photo independently of Home moments & persists across relaunch (V6 Section 3.2 / V6-14).
    public func updateCoupleCoverMedia(imageData: Data) async throws {
        guard let couple else { return }
        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: imageData) else {
            throw BackendError.serverError("Không thể xử lý ảnh bìa.")
        }
        let mediaId = try await gateway.reserveAndUploadMedia(
            coupleId: couple.id, kind: "photo", mimeType: "image/jpeg",
            data: processed.fullJpegData, thumbnailData: processed.thumbnailJpegData,
            durationSeconds: nil, isOneTime: false, unlockAt: nil
        )
        try await gateway.updateCoupleCover(coupleId: couple.id, mediaId: mediaId)
        self.couple?.coverMediaId = mediaId
        self.mediaCache[mediaId] = processed.fullJpegData
        self.mediaThumbnailCache[mediaId] = processed.thumbnailJpegData
        fullResolutionMediaIds.insert(mediaId)
    }

    /// Updates self profile avatar & persists across relaunch.
    public func updateSelfAvatarMedia(imageData: Data) async throws {
        guard let couple else { return }
        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: imageData, maxDimension: 1024, quality: 0.92) else {
            throw BackendError.serverError("Không thể xử lý ảnh đại diện.")
        }
        let mediaId = try await gateway.reserveAndUploadMedia(
            coupleId: couple.id, kind: "photo", mimeType: "image/jpeg",
            data: processed.fullJpegData, thumbnailData: processed.thumbnailJpegData,
            durationSeconds: nil, isOneTime: false, unlockAt: nil
        )
        try await gateway.updateProfileAvatar(mediaId: mediaId)
        self.couple?.selfAvatarMediaId = mediaId
        self.mediaCache[mediaId] = processed.fullJpegData
        self.mediaThumbnailCache[mediaId] = processed.thumbnailJpegData
        fullResolutionMediaIds.insert(mediaId)
    }

    /// Returns a monotonic `(seq, createdAt)` for optimistic outgoing Chat messages so local
    /// clock drift never causes a new message or reply to jump above earlier messages.
    public func nextOptimisticMessagePosition() -> (seq: Int64, createdAt: Date) {
        let highestSeq = max(lastSeq, messages.map(\.seq).max() ?? 0)
        let latestTimestamp = messages.last?.createdAt ?? .distantPast
        let safeCreatedAt = max(clock.now, latestTimestamp.addingTimeInterval(0.001))
        return (seq: highestSeq + 1, createdAt: safeCreatedAt)
    }

    public func mergeMessages(_ incoming: [ChatMessageItem]) {
        guard !incoming.isEmpty else { return }
        var map = Dictionary(uniqueKeysWithValues: messages.map { ($0.clientMessageId, $0) })
        for msg in incoming {
            map[msg.clientMessageId] = msg
            if msg.seq > lastSeq,
               msg.deliveryState == .sent || msg.deliveryState == .delivered || msg.deliveryState == .read {
                lastSeq = msg.seq
            }
        }
        messages = map.values.sorted {
            if $0.seq != $1.seq { return $0.seq < $1.seq }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.clientMessageId < $1.clientMessageId
        }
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
        let recentPartnerTouch = latestRecentPartnerTouch(withinSeconds: 2 * 3600)

        let thumbName = eligibleMoment.map { "moment_\($0.id.uuidString.lowercased()).jpg" }
        let snapshot = WidgetSnapshot(
            pairVersion: couple.pairVersion,
            updatedAt: clock.now,
            expiresAt: clock.now.addingTimeInterval(60 * 60 * 12),
            momentId: eligibleMoment?.id,
            momentCaption: StyledCaption.parse(eligibleMoment?.caption)?.text,
            momentSenderName: eligibleMoment?.senderId == activeUserId ? couple.selfDisplayName : partnerDisplayLabel,
            momentCreatedAt: eligibleMoment?.createdAt,
            thumbnailFilename: thumbName,
            isDiscreetMode: eligibleMoment == nil || !sharingSettings.allowWidgetPhotos,
            coupleName: couple.relationshipName,
            loveDaysCount: daysCount,
            dayCounterLabel: couple.dayCounterLabel,
            nextMilestoneTitle: milestone.map { "Mốc \($0.targetDays) ngày" },
            nextMilestoneDays: milestone?.daysRemaining,
            partnerNickname: partnerDisplayLabel,
            partnerStatusText: AppEnvironment.formatStatusDisplay(activeSt),
            partnerMoodEmoji: activeSt?.moodEmoji,
            partnerBatteryPercent: activeSt?.batteryLevel,
            partnerIsCharging: activeSt?.isCharging,
            partnerLocationLabel: locationService.partnerLocation?.matchedPlaceName ?? locationService.partnerLocation?.placeLabel,
            approximateDistanceText: distText,
            latestTouchKind: recentPartnerTouch?.kind,
            latestTouchNote: recentPartnerTouch?.note,
            latestTouchAt: recentPartnerTouch?.createdAt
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
        guard authRoute == .ready else {
            appLock.enqueueDeepLink(link)
            return
        }
        switch link {
        case .home:
            selectedTab = .home
        case .moment(let id):
            if let moment = partnerMoments.first(where: { $0.id == id && $0.recalledAt == nil })
                ?? moments.first(where: { $0.id == id && $0.recalledAt == nil }) {
                focusedMomentId = moment.id
                selectedHomeMomentId = moment.id
                selectedTab = .capture
            } else if let cid = couple?.id {
                Task {
                    if let fetched = try? await gateway.fetchMomentById(coupleId: cid, momentId: id) {
                        if fetched.senderId == couple?.partnerId && !partnerMoments.contains(where: { $0.id == fetched.id }) {
                            partnerMoments.append(fetched)
                            partnerMoments.sort { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
                        }
                        focusedMomentId = fetched.id
                        selectedHomeMomentId = fetched.id
                        selectedTab = .capture
                    } else {
                        focusedMomentId = nil
                        globalBannerMessage = "Ảnh này không còn khả dụng hoặc đã được thu hồi."
                    }
                }
            } else {
                focusedMomentId = nil
                globalBannerMessage = "Ảnh này không còn khả dụng hoặc đã được thu hồi."
            }
        case .chat(let messageId):
            focusedMessageId = messageId
            selectedTab = .chat
        case .map:
            selectedTab = .map
        case .capture:
            pendingOpenCameraSheet = true
            selectedTab = .capture
        case .touch(kind: _):
            // Older touch notifications can still open the app, but the touch UI has been removed.
            selectedTab = .home
        case .letter(let id):
            focusedLetterId = id
            selectedTab = .us
            usPath = [.letterDetail(id)]
        case .dailyQuestion:
            selectedTab = .us
            usPath = [.funHub, .dailyQuestion]
        case .pet:
            // Legacy ustwo://pet link routes once to Góc vui without triggering any removed R01–R11 requests.
            selectedTab = .us
            usPath = [.funHub]
        case .widgetSettings:
            selectedTab = .us
            usPath = [.settingsHub, .widgetAndNotify]
        case .pair(let purpose, let code):
            selectedTab = .us
            usPath = [.settingsHub, .widgetAndNotify]
            Task { @MainActor in
                do {
                    try await gateway.approveCompanionPairing(shortCode: code, expectedPurpose: purpose)
                    reloadWidgetsIfEnabled()
                    if purpose == "notify" {
                        globalBannerMessage = "Đã kích hoạt UsTwo Notify tự động! Quay lại biểu tượng UsTwo Notify để bấm Bật thông báo."
                    } else {
                        globalBannerMessage = "Đã kích hoạt Widget tự động! Quay ra Màn hình chính xem ngay."
                    }
                    UsTwoHaptics.success()
                } catch {
                    globalBannerMessage = "Chưa kích hoạt tự động được: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Quick Actions & Partner Screen Takeover

    public func latestRecentPartnerTouch(withinSeconds window: TimeInterval = 2 * 3600) -> TouchEventItem? {
        guard let uid = activeUserId else { return nil }
        return recentTouches.first {
            $0.senderId != uid && clock.now.timeIntervalSince($0.createdAt) <= window
        }
    }

    private func processFetchedTouches(_ fetched: [TouchEventItem]) {
        self.recentTouches = fetched
    }

    public func sendQuickTouch(kind: String, note: String? = nil) async {
        _ = await sendQuickTouchAndReport(kind: kind, note: note)
    }

    @discardableResult
    public func sendQuickTouchAndReport(kind: String, note: String? = nil) async -> Bool {
        guard let couple else { return false }
        do {
            _ = try await gateway.sendTouch(
                coupleId: couple.id,
                clientEventId: "touch-\(UUID().uuidString.lowercased())",
                kind: kind,
                note: note
            )
            voiceHaptic.triggerSoftHaptic()
            return true
        } catch {
            globalBannerMessage = error.localizedDescription
            return false
        }
    }

    public func replyToMoment(_ moment: MomentItem) {
        if let linkedMsg = messages.first(where: { $0.momentId == moment.id }) {
            replyingToMessage = linkedMsg
        } else {
            let cleanCaption = StyledCaption.parse(moment.caption)?.text
            replyingToMessage = ChatMessageItem(
                id: moment.id, seq: 0, clientMessageId: "moment-ref:\(moment.id.uuidString)",
                coupleId: moment.coupleId, senderId: moment.senderId, kind: "moment",
                body: cleanCaption?.isEmpty == false ? cleanCaption : "Khoảnh khắc", mediaId: moment.mediaId, momentId: moment.id,
                replyToMessageId: nil, stickerKey: nil, isPinned: false, isFavorite: false,
                isOneTime: false, disappearAfterSeconds: nil, expiresAt: nil, scheduledFor: nil,
                editedAt: nil, recalledAt: nil, reactions: [:], deliveryState: .sent, createdAt: moment.createdAt
            )
        }
        selectedTab = .chat
    }

    public func toggleSaveMoment(_ moment: MomentItem) {
        let nowSaved: Bool
        if savedMomentIds.contains(moment.id) {
            savedMomentIds.remove(moment.id)
            nowSaved = false
        } else {
            savedMomentIds.insert(moment.id)
            nowSaved = true
        }
        if let uid = activeUserId, let couple {
            seenStore.setSaved(nowSaved, momentId: moment.id, viewerId: uid, coupleId: couple.id, pairVersion: couple.pairVersion)
        }
    }
}
