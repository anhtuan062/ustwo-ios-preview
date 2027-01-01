import Combine
import CoreLocation
import Foundation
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
    case booting
    case unconfigured
    case login
    case authCallback
    case recovery
    case invitationRegistration
    case authRetry
    case notProvisioned
    case invitePartner
    case invitationWaiting
    case pairWaiting
    case pairDeclined
    case coupleConnected
    case coupleSetup
    case reconnectWaiting
    case reconnectDeclined
    case deviceReplacement(existingDeviceName: String, lastSeenAt: Date?)
    case pairConfirmation
    case disconnected
    case ready
}

struct WidgetApprovalRequest: Identifiable, Equatable {
    let id = UUID()
    let purpose: String
    let code: String
    let userId: UUID
    let coupleId: UUID
    let pairVersion: Int
}

/// Central application container & state store (single source of truth per entity, MainActor-safe).
@MainActor
public final class AppEnvironment: ObservableObject {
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

    @Published public private(set) var config: AppConfig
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
    public let splashCache: LaunchSplashCache
    private var childCancellables: Set<AnyCancellable> = []

    // Navigation & Auth State (per-tab path persistence, B06 / U05 / V6)
    @Published public var authRoute: AppAuthRoute = .booting
    @Published public private(set) var hasCompletedInitialBootstrap: Bool = false
    @Published public var selectedTab: MainTab = .home
#if USTWO_PREVIEW
    /// Selects a T07/T08 composer scene in Preview Mode without changing production routing.
    @Published public var previewChatComposerState: String?
#endif
    @Published public var usPath: [UsRoute] = []
    @Published public var activeUserId: UUID?
    @Published public var couple: CoupleSummary?
    @Published public var globalBannerMessage: String?
    @Published var pendingWidgetApproval: WidgetApprovalRequest?
    @Published var onboarding: OnboardingSnapshot?
    @Published var incomingInvitation: IncomingCoupleInvitation?
    @Published var pendingInvitationID: UUID?
    @Published var notifySettingsRequested = false
    @Published var authNotice: String?
    @Published var awaitingUnlockValidation = false
    var authMinimumPasswordLength: Int {
        max(6, Int(Bundle.main.object(forInfoDictionaryKey: "USTWO_AUTH_MIN_PASSWORD_LENGTH") as? String ?? "") ?? 6)
    }
    private var authRevision = UUID()
    private var authOperation = false
    private var onboardingRefresh = false
    private var initializedPair: String?
    private var deepLinkRevision = UUID()
    private var chatReadRevision: UInt64 = 0
    private var lastAutomaticWidgetReload: Date?

    // Canonical P0 Data
    @Published public var sharingSettings: SharingSettingsDTO = .privacyDefault
    @Published public var viewerOverrides: ViewerOverrideItem = .default
    @Published public var ownStatus: PartnerStatusDTO?
    @Published public var partnerStatus: PartnerStatusDTO?
    @Published public var moments: [MomentItem] = []
    /// Last successful shared activity snapshots, retained when an offline refresh fails.
    @Published public var calendarEventsSnapshot: [CalendarEventItem]?
    private var activitySnapshotCoupleId: UUID?
    private var savedPlacesSnapshotCoupleId: UUID?
    private var savedPlacesSnapshotOwnerId: UUID?

    // V6 Home Partner-Only Paginated Stream & Viewer-Private Seen State (Section 4.2 & 4.3)
    @Published public var partnerMoments: [MomentItem] = []
    @Published public var hasMoreOwnMoments: Bool = true
    @Published public var isLoadingOwnMomentsPage: Bool = false
    @Published public var ownMomentHistoryLoadError: String?
    @Published public var hasMorePartnerMoments: Bool = false
    @Published public var isLoadingPartnerMomentsPage: Bool = false
    @Published public var partnerMomentHistoryLoadError: String?
    @Published public var seenMomentIds: Set<UUID> = []
    @Published public var unseenPartnerMomentCount: Int = 0
    @Published public var selectedHomeMomentId: UUID?
    @Published public var draftRepliesByMomentId: [UUID: String] = [:]
    @Published public var pendingOpenCameraSheet: Bool = false
    @Published public var pendingIncomingPartnerCountBanner: Int = 0

    @Published public var messages: [ChatMessageItem] = []
    @Published public var unreadChatCount: Int = 0
    @Published public var replyingToMessage: ChatMessageItem?
    @Published public var focusedMomentId: UUID?
    @Published public var focusedMessageId: UUID?
    @Published public var focusedCalendarEventId: UUID?
    @Published public var chatOpenedFromLink = false
    @Published public var lastSeq: Int64 = 0
    @Published public var recentTouches: [TouchEventItem] = []
    /// Owner-only saved places used by the map and its editor; never used to label the partner.
    @Published public var savedPlaces: [SavedPlaceItem] = []
    @Published public var savedMomentIds: Set<UUID> = []
    @Published public var momentReactions: [UUID: [UUID: String]] = [:]
    private var momentReactionRequestTokens: [UUID: UUID] = [:]
    /// Distinguishes fully downloaded moment media from thumbnails cached with list pages.
    private var fullResolutionMediaIds: Set<UUID> = []
    private var mediaCacheScope: MediaCacheScope?
    private var mediaRequestEpoch = UUID()
    private var fullMediaRequests: [UUID: InFlightMediaRequest] = [:]
    private var thumbnailRequests: [UUID: InFlightMediaRequest] = [:]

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
            objectWillChange.send()
        }
    }

    // Authorized in-memory media thumbnail cache (wiped on lock/logout/role switch; never holds one-time items!)
    @Published public var mediaCache: [UUID: Data] = [:]
    @Published public var mediaThumbnailCache: [UUID: Data] = [:]

    // Preview clean-screenshot mode & Dark Mode QA override
    @Published public var hidePreviewChromeForCapture: Bool = false
    @Published public var forceDarkMode: Bool = false

    public init(
        config: AppConfig = .fromBundle(),
        clock: ClockProtocol = SystemClock(),
        secureStore: SecureStoreProtocol = KeychainStore(),
        gateway: BackendGatewayProtocol? = nil,
        syncStore: LocalSyncStore? = nil,
        seenStore: MomentSeenStore = MomentSeenStore()
    ) {
        self.baseConfig = config
        let effectiveConfig = (gateway == nil) ? config.applyingRuntimeOverride(from: secureStore) : config
        self.config = effectiveConfig
        self.clock = clock
        self.secureStore = secureStore
        self.seenStore = seenStore
        self.splashCache = LaunchSplashCache()
        self.mediaStore = ProtectedMediaStore(userNamespace: secureStore.getString(forKey: KeychainStore.Key.userId) ?? "guest")
        self.widgetStore = WidgetSnapshotStore(appGroupIdentifier: effectiveConfig.appGroupIdentifier)
        let resolvedGateway = gateway ?? SupabaseBackendGateway(config: config, secureStore: secureStore)
        self.gateway = resolvedGateway
        self.appLock = AppLockManager(store: secureStore)
        self.syncEngine = SyncEngine(gateway: resolvedGateway, mediaStore: self.mediaStore, clock: clock, syncStore: syncStore)
        self.realtime = RealtimeCoordinator()
        self.locationService = LocationPrivacyService(gateway: resolvedGateway, syncEngine: self.syncEngine, clock: clock)
        self.weatherService = HomeWeatherService()
        self.notificationService = NotificationService(config: effectiveConfig, gateway: resolvedGateway, secureStore: secureStore)
        self.voiceHaptic = VoiceAndHapticService()
        self.autoStatus = AutoStatusService()
        self.notificationService.onOpenLink = { [weak self] url in self?.handleIncomingURL(url) }
        self.widgetStore.wipeAll()

        // Forward child ObservableObject updates so @EnvironmentObject views react immediately on iOS 16+
        appLock.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        appLock.$isLockEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                if enabled {
                    self?.splashCache.clear()
                } else if let self, let summary = self.couple, self.authRoute == .ready {
                    self.persistSplashCacheIfAllowed(for: summary)
                }
            }
            .store(in: &childCancellables)
        if appLock.isLockEnabled {
            self.splashCache.clear()
        }
        syncEngine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        realtime.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        locationService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        weatherService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        notificationService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        voiceHaptic.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)
        autoStatus.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &childCancellables)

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

        if isSwitchingServer {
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
        await signOut()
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
        guard [.booting, .authRetry].contains(authRoute), !authOperation else { return }
        authOperation = true
        defer { authOperation = false }
        let revision = authRevision
        do {
            let session: AuthSessionInfo?
            if let privateGateway = gateway as? PrivateOnboardingGateway {
                session = try await privateGateway.verifiedSession()
            } else {
                session = await gateway.restoreAuthSession()
            }
            guard revision == authRevision else { return }
            guard let session else {
                activeUserId = nil
                syncEngine.updateActiveSenderForReconnect(nil)
                authRoute = .login
                return
            }
            activeUserId = session.userId
            mediaStore.updateUserNamespace(session.userId.uuidString.lowercased())
            pendingInvitationID = secureStore.getString(forKey: KeychainStore.Key.pendingInvitation).flatMap(UUID.init(uuidString:))
            syncEngine.updateActiveSenderForReconnect(session.userId)
            await verifyDeviceAndLoadCouple()
        } catch {
            guard revision == authRevision else { return }
            authRoute = .authRetry
            authNotice = "Chưa kiểm tra được phiên. Hãy kiểm tra kết nối và thử lại."
        }
    }

    public func signIn(email: String, password: String) async throws {
        guard !authOperation else { return }
        authOperation = true
        defer { authOperation = false }
        let session = try await gateway.signIn(email: email, password: password)
        activeUserId = session.userId
        mediaStore.updateUserNamespace(session.userId.uuidString.lowercased())
        if let pendingInvitationID, let privateGateway = gateway as? PrivateOnboardingGateway {
            do {
                _ = try await privateGateway.inspectInvitation(id: pendingInvitationID)
                try secureStore.setString(pendingInvitationID.uuidString, forKey: KeychainStore.Key.pendingInvitation)
            } catch {
                self.pendingInvitationID = nil
                secureStore.delete(forKey: KeychainStore.Key.pendingInvitation)
                await gateway.signOut()
                activeUserId = nil
                mediaStore.updateUserNamespace("guest")
                throw OnboardingError.invitationUnavailable
            }
        }
        syncEngine.updateActiveSenderForReconnect(session.userId)
        await verifyDeviceAndLoadCouple()
    }

    public func verifyDeviceAndLoadCouple() async {
        let deviceName = UIDevice.current.name
        let revision = authRevision

        do {
            let deviceId = try stableAuthenticationDevice()
            let result = try await gateway.registerOrVerifyDevice(identifier: deviceId, deviceName: deviceName)
            guard revision == authRevision else { return }
            switch result {
            case .active:
                try await claimPendingInvitation()
                try await loadCoupleAndBootstrap()
            case .replacementRequired(let existingName, let lastSeen):
                secureStore.delete(forKey: KeychainStore.Key.deviceSessionId)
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
            guard revision == authRevision else { return }
            authNotice = error.localizedDescription
            authRoute = .authRetry
        }
    }

    private func stableAuthenticationDevice() throws -> String {
        if let stored = secureStore.getString(forKey: KeychainStore.Key.deviceIdentifier), !stored.isEmpty { return stored }
        let candidate = "ios-\(UUID().uuidString.lowercased())"
        try secureStore.setString(candidate, forKey: KeychainStore.Key.deviceIdentifier)
        guard secureStore.getString(forKey: KeychainStore.Key.deviceIdentifier) == candidate else { throw OnboardingError.retry }
        return candidate
    }

    public func confirmDeviceReplacement() async throws {
        guard case .deviceReplacement = authRoute else { throw OnboardingError.retry }
        let deviceId = try stableAuthenticationDevice()
        _ = try await gateway.replaceDevice(identifier: deviceId, deviceName: UIDevice.current.name)
        try await claimPendingInvitation()
        try await loadCoupleAndBootstrap()
    }

    public func confirmPair(displayName: String, accept: Bool) async throws {
        guard let couple else { throw OnboardingError.retry }
        let coupleId = couple.id
        if let privateGateway = gateway as? PrivateOnboardingGateway {
            try await privateGateway.confirmPairVersion(coupleId: coupleId, version: couple.pairVersion, displayName: displayName, accept: accept)
            try await loadCoupleAndBootstrap()
            return
        }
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
        splashCache.clear()
        hasCompletedInitialBootstrap = false
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
        notificationService.cancelAllCalendarReminders()
        moments = []
        partnerMoments = []
        savedMomentIds = []
        seenMomentIds = []
        momentReactions = [:]
        messages = []
        unreadChatCount = 0
        chatReadRevision &+= 1
        savedPlaces = []
        calendarEventsSnapshot = nil
        activitySnapshotCoupleId = nil
        usPath = []
        replyingToMessage = nil
        focusedMomentId = nil
        focusedMessageId = nil
        focusedCalendarEventId = nil
        chatOpenedFromLink = false
        appLock.pendingDeepLink = nil
        pendingWidgetApproval = nil
        initializedPair = nil
        viewerOverrides = .default
        recentTouches = []
        couple?.selfConfirmed = false
        couple?.partnerConfirmed = false
        couple?.status = "disconnected"
        authRoute = .disconnected
        try? await loadCoupleAndBootstrap()
    }

    public func signOut() async {
        authRevision = UUID()
        let canRevoke: Bool
        if case .deviceReplacement = authRoute { canRevoke = false } else { canRevoke = activeUserId != nil }
        if canRevoke, let sidStr = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId),
           let sid = UUID(uuidString: sidStr) {
            try? await gateway.revokeDevice(sessionId: sid)
        }
        await gateway.signOut()
        await (gateway as? PrivateOnboardingGateway)?.discardTemporaryAuth()
        await cleanupSensitiveLocalState()
        authRoute = .login
    }

    public func handleSessionRevoked() async {
        authRevision = UUID()
        globalBannerMessage = BackendError.deviceRevoked.localizedDescription
        await gateway.signOut()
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
        splashCache.clear()
        hasCompletedInitialBootstrap = false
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
        unreadChatCount = 0
        chatReadRevision &+= 1
        savedPlaces = []
        savedPlacesSnapshotCoupleId = nil
        savedPlacesSnapshotOwnerId = nil
        calendarEventsSnapshot = nil
        activitySnapshotCoupleId = nil
        usPath = []
        couple = nil
        activeUserId = nil
        sharingSettings = .privacyDefault
        viewerOverrides = .default
        recentTouches = []
        selectedTab = .home
        pendingOpenCameraSheet = false
        syncEngine.updateActiveSenderForReconnect(nil)
        mediaStore.updateUserNamespace("guest")
        replyingToMessage = nil
        focusedMomentId = nil
        focusedMessageId = nil
        focusedCalendarEventId = nil
        chatOpenedFromLink = false
        appLock.pendingDeepLink = nil
        pendingWidgetApproval = nil
        onboarding = nil
        incomingInvitation = nil
        pendingInvitationID = nil
        initializedPair = nil
        awaitingUnlockValidation = false
        authNotice = nil
        notifySettingsRequested = false
        lastSeq = 0
    }

    private func loadCoupleAndBootstrap() async throws {
        if let privateGateway = gateway as? PrivateOnboardingGateway {
            let revision = authRevision
            let snapshot = try await privateGateway.onboardingSnapshot()
            guard revision == authRevision else { return }
            onboarding = snapshot
            self.couple = snapshot.couple
            switch snapshot.state {
            case "active":
                if let summary = snapshot.couple { await makePairReady(summary) }
            case "can_invite": authRoute = .invitePartner
            case "invitation_waiting": authRoute = .invitationWaiting
            case "waiting": authRoute = .pairWaiting
            case "pair_declined": authRoute = .pairDeclined
            case "confirm": authRoute = .pairConfirmation
            case "disconnected": authRoute = .disconnected
            case "reconnect_waiting": authRoute = .reconnectWaiting
            case "reconnect_declined": authRoute = .reconnectDeclined
            case "onboarding_success": if authRoute != .coupleSetup { authRoute = .coupleConnected }
            default: authRoute = .notProvisioned
            }
            return
        }
        let summary = try await gateway.fetchCoupleSummary()
        self.couple = summary
        switch summary.status {
        case "active":
            await makePairReady(summary)
        case "disconnected":
            authRoute = .disconnected
        default:
            authRoute = .pairConfirmation
        }
    }

    private func makePairReady(_ summary: CoupleSummary) async {
        guard let user = activeUserId else { return }
        let scope = "\(user):\(summary.id):\(summary.pairVersion)"
        if initializedPair == scope { return }
        initializedPair = scope
        authRoute = .ready
        if appLock.isUnlocked { await finishUnlockOrBootstrap() }
    }

    func finishUnlockOrBootstrap() async {
        guard appLock.isUnlocked else { return }
        if authRoute == .ready, let summary = couple {
            if awaitingUnlockValidation, let privateGateway = gateway as? PrivateOnboardingGateway {
                do {
                    guard let verified = try await privateGateway.verifiedSession(), verified.userId == activeUserId else {
                        await handleSessionRevoked()
                        return
                    }
                    let fresh = try await privateGateway.onboardingSnapshot()
                    if fresh.state != "active" || fresh.couple?.pairVersion != summary.pairVersion {
                        initializedPair = nil
                        awaitingUnlockValidation = false
                        try await loadCoupleAndBootstrap()
                        return
                    }
                    if let updatedCouple = fresh.couple {
                        self.couple = updatedCouple
                    }
                    authNotice = nil
                } catch BackendError.deviceRevoked {
                    await handleSessionRevoked()
                    return
                } catch {
                    authNotice = "Chưa xác minh được phiên. Hãy kết nối mạng và thử lại."
                    return
                }
            }
            awaitingUnlockValidation = false
            if mediaCacheScope == nil { await bootstrapActiveCouple(summary) }
        }
        flushPendingDeepLinkAfterUnlock()
    }

    public func refreshCoupleSummary() async {
        guard authRoute == .ready, appLock.isUnlocked, let current = couple else { return }
        if let privateGateway = gateway as? PrivateOnboardingGateway {
            guard let fresh = try? await privateGateway.onboardingSnapshot() else { return }
            onboarding = fresh
            if fresh.state != "active" || fresh.couple?.pairVersion != current.pairVersion {
                initializedPair = nil
                try? await loadCoupleAndBootstrap()
                return
            }
            if let updated = fresh.couple {
                self.couple = updated
                await preloadIdentityMedia(for: updated)
            }
            return
        }
        guard let updated = try? await gateway.fetchCoupleSummary() else { return }
        if updated.status != "active" || updated.pairVersion != current.pairVersion {
            initializedPair = nil
            try? await loadCoupleAndBootstrap()
            return
        }
        self.couple = updated
        await preloadIdentityMedia(for: updated)
    }

    private func bootstrapActiveCouple(_ summary: CoupleSummary) async {
        if couple?.id != summary.id || couple?.pairVersion != summary.pairVersion {
            unreadChatCount = 0
            chatReadRevision &+= 1
        }
        if let user = activeUserId { notificationService.configureCalendar(user: user, couple: summary.id, version: summary.pairVersion) }
        notificationService.reregisterCachedPushTokenIfNeeded()
        hasCompletedInitialBootstrap = false
        hasMoreOwnMoments = true
        setMediaCacheScope(for: summary)
        hydrateIdentityMediaFromSplashCache(for: summary)
        realtime.attach(coupleId: summary.id)

        async let settingsTask = gateway.fetchSharingSettings(coupleId: summary.id)
        async let overridesTask = gateway.fetchViewerOverrides()

        if let settings = try? await settingsTask {
            self.sharingSettings = settings
            locationService.configure(coupleId: summary.id, ownerId: activeUserId, settings: settings)
        } else {
            locationService.configure(coupleId: summary.id, ownerId: activeUserId, settings: .privacyDefault)
        }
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
        if let ov = try? await overridesTask {
            self.viewerOverrides = ov
            hydrateIdentityMediaFromSplashCache(for: summary)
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
        // Preload avatars/cover concurrently with initial delta sync so Splash -> Home lands populated on Frame 1
        async let identityTask: Void = preloadIdentityMedia(for: summary)
        async let deltaTask: Void = refreshDelta()
        #if !USTWO_PREVIEW
        autoStatus.startMonitoring()
        #endif
        await flushPendingShortcutStatusIfAny()
        await identityTask
        await deltaTask
        hasCompletedInitialBootstrap = true
        await syncEngine.flushAllPending(activeSenderId: activeUserId)
    }

    private func hydrateIdentityMediaFromSplashCache(for summary: CoupleSummary) {
        guard !appLock.isLockEnabled,
              let cached = splashCache.loadIdentity(),
              cached.coupleId == summary.id else {
            return
        }
        if let selfId = summary.selfAvatarMediaId,
           cached.selfAvatarMediaId == selfId,
           mediaCache[selfId] == nil,
           let data = splashCache.loadSelfAvatarData() {
            mediaCache[selfId] = data
        }
        if let partnerId = resolvedPartnerAvatarMediaId,
           cached.partnerAvatarMediaId == partnerId,
           mediaCache[partnerId] == nil,
           let data = splashCache.loadPartnerAvatarData() {
            mediaCache[partnerId] = data
        }
        if let coverId = summary.coverMediaId,
           cached.coverMediaId == coverId,
           mediaCache[coverId] == nil,
           let data = splashCache.loadCoverData() {
            mediaCache[coverId] = data
        }
    }

    public func persistSplashCacheIfAllowed(for summary: CoupleSummary) {
        guard !appLock.isLockEnabled else {
            splashCache.clear()
            return
        }
        let coupleId = summary.id
        let coupleName = summary.relationshipName
        let selfName = summary.selfDisplayName
        let partnerName = viewerOverrides.partnerNickname?.isEmpty == false
            ? viewerOverrides.partnerNickname!
            : summary.partnerDisplayName
        let selfAvatarMediaId = summary.selfAvatarMediaId
        let partnerAvatarMediaId = resolvedPartnerAvatarMediaId
        let coverMediaId = summary.coverMediaId
        let selfData = selfAvatarMediaId.flatMap { mediaCache[$0] }
        let partnerData = partnerAvatarMediaId.flatMap { mediaCache[$0] }
        let coverData = coverMediaId.flatMap { mediaCache[$0] }
        let cache = splashCache
        Task.detached(priority: .utility) {
            cache.save(
                coupleId: coupleId,
                coupleName: coupleName,
                selfName: selfName,
                partnerName: partnerName,
                selfAvatarMediaId: selfAvatarMediaId,
                partnerAvatarMediaId: partnerAvatarMediaId,
                coverMediaId: coverMediaId,
                selfAvatarData: selfData,
                partnerAvatarData: partnerData,
                coverData: coverData
            )
        }
    }

    public func preloadIdentityMedia(for summary: CoupleSummary) async {
        let ids: [UUID] = Array(Set([
            viewerOverrides.customPartnerAvatarMediaId,
            summary.partnerAvatarMediaId,
            summary.selfAvatarMediaId,
            summary.coverMediaId
        ].compactMap { $0 }))
        await withTaskGroup(of: Void.self) { group in
            for mid in ids {
                group.addTask { [weak self] in
                    _ = await self?.loadMediaData(mediaId: mid)
                }
            }
        }
        if couple?.id == summary.id {
            persistSplashCacheIfAllowed(for: couple ?? summary)
        }
    }

    // MARK: - Delta Sync, V6 Partner Pagination & Seen Tracking

    public func refreshDelta() async {
        guard authRoute == .ready, appLock.isUnlocked, let couple else { return }
        let readRevisionAtStart = chatReadRevision
        let savedPlacesOwnerId = activeUserId
        if savedPlacesSnapshotCoupleId != couple.id || savedPlacesSnapshotOwnerId != savedPlacesOwnerId {
            savedPlaces = []
            savedPlacesSnapshotCoupleId = couple.id
            savedPlacesSnapshotOwnerId = savedPlacesOwnerId
            autoStatus.updateSavedPlaces([])
            locationService.updateOwnSavedPlaces([])
        }
        if activitySnapshotCoupleId != couple.id {
            activitySnapshotCoupleId = couple.id
            calendarEventsSnapshot = nil
        }
        do {
            async let newMoments = gateway.fetchMoments(coupleId: couple.id, limit: 60)
            async let partnerPage = gateway.fetchPartnerMomentsPage(coupleId: couple.id, beforeCreatedAt: nil, beforeId: nil, limit: 30)
            async let newMessages = gateway.fetchMessages(coupleId: couple.id, afterSeq: 0, limit: 150)
            async let unreadChatCountResult = gateway.fetchUnreadChatCount(coupleId: couple.id)
            async let oStatus = gateway.fetchOwnStatus(coupleId: couple.id)
            async let pStatus = gateway.fetchPartnerStatus(coupleId: couple.id)
            async let mReactions = gateway.fetchMomentReactions(coupleId: couple.id)
            async let touchesList = gateway.fetchRecentTouches(coupleId: couple.id, limit: 30)
            async let calendarList = gateway.fetchCalendarEvents(coupleId: couple.id)
            async let savedPlacesList = gateway.fetchSavedPlaces(coupleId: couple.id)

            let fetchedMoments = try await newMoments
            let fetchedPartnerPage = try await partnerPage
            let fetchedMessages = try await newMessages
            let fetchedUnreadChatCount = try? await unreadChatCountResult
            let ownStatusResult = try? await oStatus
            let fetchedStatus = try await pStatus
            let fetchedMomentReactions = (try? await mReactions) ?? [:]
            let fetchedTouches = (try? await touchesList) ?? []
            let fetchedCalendarResult = try? await calendarList
            let fetchedPlaces = try? await savedPlacesList

            let activeFetched = fetchedMoments.filter { $0.recalledAt == nil }
            let fetchedIds = Set(activeFetched.map(\.id))
            let oldestHead = activeFetched.min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            let headIsExhaustive = fetchedMoments.count < 60
            var mergedMomentsById: [UUID: MomentItem] = [:]
            for existing in self.moments where existing.recalledAt == nil {
                let inHeadWindow: Bool = {
                    if headIsExhaustive { return true }
                    guard let oldestHead else { return true }
                    return (existing.createdAt, existing.id.uuidString) >= (oldestHead.createdAt, oldestHead.id.uuidString)
                }()
                if inHeadWindow && !fetchedIds.contains(existing.id) {
                    purgeMomentMediaCache(mediaId: existing.mediaId)
                } else {
                    mergedMomentsById[existing.id] = existing
                }
            }
            for m in activeFetched {
                mergedMomentsById[m.id] = m.mergingMediaMetadata(from: mergedMomentsById[m.id])
            }
            self.moments = mergedMomentsById.values.sorted {
                ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString)
            }
            if headIsExhaustive {
                hasMoreOwnMoments = false
            }
            ownMomentHistoryLoadError = nil
            for m in self.moments {
                if let d = m.localThumbnailData {
                    mediaThumbnailCache[m.mediaId] = d
                }
            }

            mergePartnerMomentsPage(fetchedPartnerPage, isRefreshHead: true)
            mergeMessages(fetchedMessages)
            if let fetchedUnreadChatCount, self.couple?.id == couple.id,
               self.activeUserId == savedPlacesOwnerId,
               self.chatReadRevision == readRevisionAtStart {
                unreadChatCount = max(0, fetchedUnreadChatCount)
            }
            // Reflect both set AND cleared own status accurately
            if let ownOpt = ownStatusResult {
                self.ownStatus = ownOpt
                autoStatus.syncCurrentServerStatus(ownOpt)
            }
            self.partnerStatus = fetchedStatus
            if !fetchedMomentReactions.isEmpty || momentReactions.isEmpty {
                self.momentReactions = fetchedMomentReactions
            }
            processFetchedTouches(fetchedTouches)
            if let fetchedCalendarResult {
                let fetchedCalendar = fetchedCalendarResult.sorted { $0.startsAt < $1.startsAt }
                calendarEventsSnapshot = fetchedCalendar
                autoStatus.updateCalendarEvents(fetchedCalendar)
                await notificationService.syncCalendarEventReminders(calendarEventsForLocalReminders(fetchedCalendar))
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
            reloadWidgetsIfEnabled(automatic: true)
        } catch BackendError.deviceRevoked {
            await handleSessionRevoked()
        } catch {
            // Preserve cached state when offline; OfflineStatusBanner reflects status
        }
    }

    func calendarEventsForLocalReminders(_ events: [CalendarEventItem]) -> [CalendarEventItem] {
        guard let couple, couple.status == "active" else { return events }
        var result = events
        let birthdays: [(UUID, String, Date?)] = [
            (activeUserId ?? couple.partnerId, couple.selfDisplayName, couple.selfBirthday),
            (couple.partnerId, couple.partnerDisplayName, couple.partnerBirthday),
        ]
        for (owner, name, birthday) in birthdays {
            guard let birthday, !result.contains(where: { $0.id == owner }) else { continue }
            result.append(CalendarEventItem(
                id: owner,
                title: "Sinh nhật \(name)",
                notes: nil,
                placeName: nil,
                startsAt: birthday,
                endsAt: birthday,
                eventKind: "birthday",
                rsvpStatus: "accepted",
                timeZoneIdentifier: couple.timezone
            ))
        }
        return result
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
        if let calendarEventsSnapshot {
            await notificationService.syncCalendarEventReminders(calendarEventsForLocalReminders(calendarEventsSnapshot))
        }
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
        if isRefreshHead {
            let pageActiveIds = Set(page.items.filter { $0.recalledAt == nil }.map(\.id))
            let oldestInPage = page.items.min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            for (existingId, existing) in byId where !pageActiveIds.contains(existingId) {
                let inHeadWindow: Bool = {
                    if !page.hasMore { return true }
                    guard let oldestInPage else { return true }
                    return (existing.createdAt, existing.id.uuidString) >= (oldestInPage.createdAt, oldestInPage.id.uuidString)
                }()
                if inHeadWindow {
                    byId.removeValue(forKey: existingId)
                    purgeMomentMediaCache(mediaId: existing.mediaId)
                }
            }
        }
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
                self.reloadWidgetsIfEnabled(automatic: true)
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
            reloadWidgetsIfEnabled()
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
        let coupleId = couple.id
        let ownerId = activeUserId
        guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: imageData) else {
            throw BackendError.serverError("Không thể xử lý ảnh bìa.")
        }
        let mediaId = try await gateway.reserveAndUploadMedia(
            coupleId: coupleId, kind: "photo", mimeType: "image/jpeg",
            data: processed.fullJpegData, thumbnailData: processed.thumbnailJpegData,
            durationSeconds: nil, isOneTime: false, unlockAt: nil
        )
        guard self.couple?.id == coupleId, activeUserId == ownerId else {
            throw BackendError.forbidden("Cặp đôi hoặc tài khoản đã thay đổi. Hãy mở lại thông tin hai đứa.")
        }
        try await gateway.updateCoupleCover(coupleId: coupleId, mediaId: mediaId)
        guard self.couple?.id == coupleId, activeUserId == ownerId else {
            throw BackendError.forbidden("Cặp đôi hoặc tài khoản đã thay đổi. Ảnh bìa chưa được cập nhật trên thiết bị này.")
        }
        self.couple?.coverMediaId = mediaId
        self.mediaCache[mediaId] = processed.fullJpegData
        self.mediaThumbnailCache[mediaId] = processed.thumbnailJpegData
        fullResolutionMediaIds.insert(mediaId)
        if let updatedCouple = self.couple {
            persistSplashCacheIfAllowed(for: updatedCouple)
        }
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
        if let updatedCouple = self.couple {
            persistSplashCacheIfAllowed(for: updatedCouple)
        }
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

    public func markVisibleChatRead(coupleId: UUID, userId: UUID, throughSeq: Int64) async throws -> Int? {
        let remaining = try await gateway.markChatRead(coupleId: coupleId, throughSeq: throughSeq)
        guard self.couple?.id == coupleId, activeUserId == userId else { return nil }
        chatReadRevision &+= 1
        unreadChatCount = max(0, remaining)
        return unreadChatCount
    }

    /// WidgetKit reads authorized data through HTTPS. Clear any snapshot from an earlier release.
    public func updateWidgetSnapshot() {
        widgetStore.wipeAll()
        reloadWidgetsIfEnabled()
    }

    public func reloadWidgetsIfEnabled(automatic: Bool = false) {
        guard config.widgetsEnabled else { return }
        let now = clock.now
        if automatic, let previous = lastAutomaticWidgetReload, (0..<120).contains(now.timeIntervalSince(previous)) { return }
        lastAutomaticWidgetReload = now
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetContract.kind)
    }

    // MARK: - Safe Deep Link & Typed Route Navigation (B06 / U05)

    public func navigateToUs(_ route: UsRoute) {
        selectedTab = .us
        if usPath.last != route {
            usPath.append(route)
        }
    }

    public func handleIncomingURL(_ url: URL) {
        if AuthCallback.isAuthURL(url) {
            Task { await handleAuthCallback(url) }
            return
        }
        deepLinkRevision = UUID()
        guard let link = UsTwoDeepLink.parse(url) else {
            return
        }
        if !appLock.isUnlocked || awaitingUnlockValidation {
            voiceHaptic.stopAllPlayback()
            appLock.enqueueDeepLink(link)
            return
        }
        routeDeepLink(link)
    }

#if USTWO_PREVIEW
    public func previewAuthScene(_ scene: String) {
        let now = clock.now
        let invitationID = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!
        incomingInvitation = IncomingCoupleInvitation(id: invitationID, email: "binh@example.test",
            inviterName: "An", expiresAt: now.addingTimeInterval(3600), requiresPassword: true)
        let pending = CoupleInvitationSummary(id: invitationID, emailHint: "b•••@example.test",
            status: "sent", expiresAt: now.addingTimeInterval(3600), resendAt: now)
        switch scene {
        case "login": authRoute = .login
        case "recovery": authRoute = .recovery
        case "registration": authRoute = .invitationRegistration
        case "retry": authRoute = .authRetry
        case "not-provisioned": authRoute = .notProvisioned
        case "device-replacement": authRoute = .deviceReplacement(existingDeviceName: "iPhone của An", lastSeenAt: now.addingTimeInterval(-1800))
        case "invite-waiting":
            onboarding = OnboardingSnapshot(state: "invitation_waiting", displayName: "An", invitation: pending, couple: nil, inviteCreatedPair: nil)
            authRoute = .invitationWaiting
        case "invite":
            onboarding = OnboardingSnapshot(state: "can_invite", displayName: "An", invitation: nil, couple: nil, inviteCreatedPair: nil)
            authRoute = .invitePartner
        default:
            guard var previewCouple = couple else { authRoute = .authRetry; return }
            switch scene {
            case "pair-confirm": previewCouple.status = "pending"; previewCouple.selfConfirmed = false; previewCouple.partnerConfirmed = false; authRoute = .pairConfirmation
            case "pair-waiting": previewCouple.status = "pending"; previewCouple.selfConfirmed = true; previewCouple.partnerConfirmed = false; authRoute = .pairWaiting
            case "pair-declined": previewCouple.status = "pending"; previewCouple.selfConfirmed = false; previewCouple.partnerConfirmed = false; authRoute = .pairDeclined
            case "disconnected": previewCouple.status = "disconnected"; previewCouple.selfConfirmed = false; previewCouple.partnerConfirmed = false; authRoute = .disconnected
            case "reconnect-waiting": previewCouple.status = "disconnected"; previewCouple.selfConfirmed = true; previewCouple.partnerConfirmed = false; authRoute = .reconnectWaiting
            case "reconnect-declined": previewCouple.status = "disconnected"; previewCouple.selfConfirmed = false; previewCouple.partnerConfirmed = false; authRoute = .reconnectDeclined
            case "connected": previewCouple.status = "active"; authRoute = .coupleConnected
            case "setup": previewCouple.status = "active"; authRoute = .coupleSetup
            default: authRoute = .login
            }
            couple = previewCouple
        }
        selectedTab = .home
        usPath = []
        appLock.pendingDeepLink = nil
    }
#endif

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
            openLinkedMoment(id, link: link, requiresWidgetPermission: true)
        case .notificationMoment(let id):
            openLinkedMoment(id, link: link, requiresWidgetPermission: false)
        case .chat(let messageId):
            openLinkedChat(messageId)
        case .map:
            selectedTab = .map
        case .capture:
            pendingOpenCameraSheet = true
            selectedTab = .capture
        case .touch(kind: _):
            // Older touch notifications can still open the app, but the touch UI has been removed.
            selectedTab = .home
        case .letter(let id):
            _ = id // Legacy notifications remain parseable; their destination has been retired.
            usPath = []
            selectedTab = .home
            globalBannerMessage = "Mục Thư không còn trong ứng dụng này."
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
        case .notifySettings:
            notifySettingsRequested = true
            selectedTab = .us
            usPath = [.settingsHub, .widgetAndNotify]
        case .fun:
            selectedTab = .us
            usPath = [.funHub]
        case .calendar(let eventId):
            focusedCalendarEventId = eventId
            selectedTab = .us
            usPath = [.calendarAndLists]
        case .pair(let purpose, let code):
            selectedTab = .us
            usPath = [.settingsHub, .widgetAndNotify]
            if purpose == "notify" { notifySettingsRequested = true }
            requestWidgetApproval(purpose: purpose, code: code)
        }
    }

    private func openLinkedChat(_ messageId: UUID?) {
        chatOpenedFromLink = true
        focusedMessageId = nil
        selectedTab = .chat
        guard let messageId, let couple, let user = activeUserId else { return }
        let revision = deepLinkRevision
        Task {
            do {
                let message = try await gateway.fetchLinkedMessage(coupleId: couple.id, id: messageId)
                guard revision == deepLinkRevision, activeUserId == user, self.couple?.id == couple.id,
                      self.couple?.pairVersion == couple.pairVersion, authRoute == .ready,
                      appLock.isUnlocked, selectedTab == .chat else { return }
                guard let message, message.recalledAt == nil,
                      message.expiresAt.map({ $0 > clock.now }) ?? true,
                      message.scheduledFor.map({ $0 <= clock.now }) ?? true else {
                    globalBannerMessage = "Tin nhắn không còn khả dụng."
                    return
                }
                messages.removeAll { $0.id == messageId }
                messages.append(message)
                messages.sort { $0.seq < $1.seq }
                focusedMessageId = messageId
            } catch {
                guard revision == deepLinkRevision, activeUserId == user, selectedTab == .chat, appLock.isUnlocked else { return }
                globalBannerMessage = "Chưa tải được tin nhắn. Hãy thử lại khi có mạng."
            }
        }
    }

    func requestWidgetApproval(purpose: String, code: String) {
        guard ["widgetkit", "scriptable", "notify"].contains(purpose), WidgetContract.isPairingCode(code),
              authRoute == .ready, appLock.isUnlocked, let user = activeUserId, let couple, couple.status == "active" else { return }
        pendingWidgetApproval = WidgetApprovalRequest(purpose: purpose, code: code, userId: user, coupleId: couple.id, pairVersion: couple.pairVersion)
    }

    private func handleAuthCallback(_ url: URL) async {
        guard let handler = gateway as? PrivateOnboardingGateway else { return }
        guard config.isConfigured, let callback = AuthCallback.parse(url) else {
            globalBannerMessage = config.isConfigured ? OnboardingError.linkUnavailable.localizedDescription : "Hãy chọn đúng máy chủ UsTwo rồi mở lại liên kết."
            return
        }
        guard authRoute != .authCallback else { return }
        if case .join(let id) = callback {
            guard activeUserId == nil, secureStore.getString(forKey: KeychainStore.Key.userId) == nil else {
                globalBannerMessage = OnboardingError.anotherAccount.localizedDescription
                return
            }
            authRevision = UUID()
            pendingInvitationID = id
            authRoute = .login
            authNotice = "Đăng nhập bằng email đã nhận lời mời."
            return
        }
        guard activeUserId == nil, secureStore.getString(forKey: KeychainStore.Key.userId) == nil else {
            globalBannerMessage = OnboardingError.anotherAccount.localizedDescription
            return
        }
        let revision = UUID()
        authRevision = revision
        authRoute = .authCallback
        globalBannerMessage = nil
        appLock.pendingDeepLink = nil
        authNotice = nil
        do {
            switch callback {
            case .recovery(let token):
                _ = try await handler.resolveAuthLink(token: token, invitation: nil, magicLink: false)
                guard revision == authRevision else { await handler.discardTemporaryAuth(); return }
                authRoute = .recovery
            case .invitation(let id, let token, let magicLink):
                let info = try await handler.resolveAuthLink(token: token, invitation: id, magicLink: magicLink)
                guard revision == authRevision else { await handler.discardTemporaryAuth(); return }
                incomingInvitation = info
                authRoute = .invitationRegistration
            case .join: break
            }
        } catch {
            guard revision == authRevision else { return }
            authRoute = .login
            authNotice = error.localizedDescription
        }
    }

    private func claimPendingInvitation() async throws {
        guard let id = pendingInvitationID, let privateGateway = gateway as? PrivateOnboardingGateway else { return }
        try await privateGateway.claimInvitation(id: id)
        pendingInvitationID = nil
        secureStore.delete(forKey: KeychainStore.Key.pendingInvitation)
    }

    func cancelTemporaryAuth() async {
        authRevision = UUID()
        await (gateway as? PrivateOnboardingGateway)?.discardTemporaryAuth()
        incomingInvitation = nil
        pendingInvitationID = nil
        authRoute = .login
    }

    func updateRecoveredPassword(_ password: String) async throws {
        guard authRoute == .recovery, let handler = gateway as? PrivateOnboardingGateway else { throw OnboardingError.linkUnavailable }
        try await handler.finishRecovery(password: password)
        authRoute = .login
        authNotice = "Đã cập nhật mật khẩu. Hãy đăng nhập lại."
    }

    func createInvitedAccount(name: String, password: String?) async throws {
        guard authRoute == .invitationRegistration, let info = incomingInvitation,
              let handler = gateway as? PrivateOnboardingGateway else { throw OnboardingError.invitationUnavailable }
        let session = try await handler.finishInvitationAccount(id: info.id, name: name, password: password)
        pendingInvitationID = info.id
        try secureStore.setString(info.id.uuidString, forKey: KeychainStore.Key.pendingInvitation)
        activeUserId = session.userId
        mediaStore.updateUserNamespace(session.userId.uuidString.lowercased())
        incomingInvitation = nil
        syncEngine.updateActiveSenderForReconnect(session.userId)
        await verifyDeviceAndLoadCouple()
    }

    func refreshOnboarding() async {
        guard !onboardingRefresh, activeUserId != nil, [.invitePartner, .invitationWaiting, .pairConfirmation, .pairWaiting,
            .pairDeclined, .disconnected, .reconnectWaiting, .reconnectDeclined, .coupleSetup].contains(authRoute) else { return }
        onboardingRefresh = true
        defer { onboardingRefresh = false }
        do { try await loadCoupleAndBootstrap(); authNotice = nil }
        catch { authNotice = "Chưa kiểm tra được trạng thái. Hãy thử lại khi có mạng." }
    }

    func sendCoupleInvitation(email: String?, existing: UUID? = nil) async throws {
        guard let handler = gateway as? PrivateOnboardingGateway else { throw OnboardingError.retry }
        do { try await handler.sendInvitation(email: email, replacing: existing) }
        catch { await refreshOnboarding(); throw error }
        try await loadCoupleAndBootstrap()
    }

    func revokeCoupleInvitation(_ id: UUID) async throws {
        guard let handler = gateway as? PrivateOnboardingGateway else { throw OnboardingError.retry }
        try await handler.revokeInvitation(id: id)
        try await loadCoupleAndBootstrap()
    }

    func dismissDeclinedPair() async throws {
        guard let handler = gateway as? PrivateOnboardingGateway, let couple else { throw OnboardingError.retry }
        try await handler.cancelInvitedPair(coupleId: couple.id, version: couple.pairVersion)
        try await loadCoupleAndBootstrap()
    }

    func completeCoupleSetup() async throws {
        guard let handler = gateway as? PrivateOnboardingGateway, let couple else { throw OnboardingError.retry }
        try await handler.finishCoupleSetup(coupleId: couple.id, version: couple.pairVersion)
        updateWidgetSnapshot()
        try await loadCoupleAndBootstrap()
    }

    func saveFirstCoupleFields(_ previous: CoupleSummary, name: String, date: Date?, label: String) async throws {
        guard let handler = gateway as? PrivateOnboardingGateway else { throw OnboardingError.retry }
        try await handler.saveFirstCoupleFields(previous, name: name, date: date, label: label)
    }

    func matchesWidgetApproval(_ request: WidgetApprovalRequest) -> Bool {
        authRoute == .ready && appLock.isUnlocked && activeUserId == request.userId && couple?.status == "active" &&
            couple?.id == request.coupleId && couple?.pairVersion == request.pairVersion
    }

    private func openLinkedMoment(_ id: UUID, link: UsTwoDeepLink, requiresWidgetPermission: Bool) {
        guard let couple, couple.status == "active", let viewer = activeUserId else { return }
        let revision = deepLinkRevision
        let server = config.supabaseURL
        let device = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId)
        Task {
            var fetched = try? await gateway.fetchMomentById(coupleId: couple.id, momentId: id)
            if requiresWidgetPermission,
               (try? await gateway.canOpenWidgetMoment(coupleId: couple.id, momentId: id)) != true {
                fetched = nil
            }
            guard deepLinkRevision == revision, activeUserId == viewer, self.couple?.id == couple.id,
                  self.couple?.pairVersion == couple.pairVersion, self.couple?.status == "active",
                  config.supabaseURL == server, secureStore.getString(forKey: KeychainStore.Key.deviceSessionId) == device,
                  authRoute == .ready else { return }
            guard appLock.isUnlocked else { appLock.enqueueDeepLink(link); return }
            guard let fetched, fetched.id == id, fetched.coupleId == couple.id, fetched.senderId == couple.partnerId,
                  fetched.recalledAt == nil, !requiresWidgetPermission || fetched.allowWidget else {
                selectedTab = .home
                focusedMomentId = nil
                globalBannerMessage = "Khoảnh khắc này không còn khả dụng."
                return
            }
            if let index = partnerMoments.firstIndex(where: { $0.id == id }) {
                partnerMoments[index] = fetched.mergingMediaMetadata(from: partnerMoments[index])
            } else {
                partnerMoments.append(fetched)
                partnerMoments.sort { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
            }
            selectedHomeMomentId = id
            focusedMomentId = id
            selectedTab = .capture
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
