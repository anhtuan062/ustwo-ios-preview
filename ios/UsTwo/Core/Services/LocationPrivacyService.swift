import Combine
import CoreLocation
import Foundation
import UIKit

/// Smart privacy-first Location service (T04 / AC09 / AC10 / AC11 / B03 / U06–U10).
/// - Single canonical freshness + accuracy + consent check shared across Map, Home, distance, and directions.
/// - Confirms mode transitions with server BEFORE reporting active; retains previous choice on failure.
/// - Distinguishes network fetch errors from revoked/expired permissions (clears partner pin immediately on revoke).
@MainActor
public final class LocationPrivacyService: NSObject, ObservableObject {
    @Published public private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published public private(set) var sharingMode: LocationSharingMode = .smart
    @Published public private(set) var previousMode: LocationSharingMode = .smart
    @Published public private(set) var precision: LocationPrecision = .precise
    @Published public private(set) var grantVersion: Int64 = 1
    @Published public private(set) var liveExpiresAt: Date?
    @Published public private(set) var lastOwnFix: CLLocation?
    @Published public private(set) var partnerLocation: PartnerLocationDTO?
    @Published public private(set) var partnerFetchError: String?
    @Published public private(set) var pendingOfflineStopSync: Bool = false
    @Published public private(set) var lastPublishAttemptAt: Date?
    @Published public private(set) var lastSuccessfulPublishAt: Date?
    @Published public private(set) var ownPlaceLabel: String?
    public var onOwnLocationUpdated: ((CLLocation) -> Void)?

    private let manager = CLLocationManager()
    private let gateway: BackendGatewayProtocol
    private let syncEngine: SyncEngine
    private let clock: ClockProtocol
    private let defaults: UserDefaults
    private var activeCoupleId: UUID?
    private var activeOwnerId: UUID?
    private var baseSharingSettings: SharingSettingsDTO = .privacyDefault
    private var hasSyncedServerGrant: Bool = false
    private var pendingRevocationCoupleId: UUID?
    private var pendingRevocationGrantVersion: Int64?
    private var pendingRevocationRevertToPrevious = false
    private var hasRequestedAlwaysUpgrade: Bool = false
    private var lastPublishThrottleAt: Date?
    private var publishTask: Task<Void, Never>?
    private var lastGeocodedOwnLocation: CLLocation?
    private var ownGeocodeRequestID = UUID()
    private let ownGeocoder = CLGeocoder()
    private var ownSavedPlaces: [SavedPlaceItem] = []
    private var lastPublishedSavedPlaceName: String?

    public static let maxFreshAgeSeconds: TimeInterval = 30 * 60
    public static let maxDistanceAccuracyMeters: Double = 300

    private struct CachedOwnLocation: Codable {
        let latitude: Double
        let longitude: Double
        let accuracyMeters: Double
        let timestamp: Date
        let placeLabel: String?
    }

    public init(
        gateway: BackendGatewayProtocol,
        syncEngine: SyncEngine,
        clock: ClockProtocol = SystemClock(),
        defaults: UserDefaults = .standard
    ) {
        self.gateway = gateway
        self.syncEngine = syncEngine
        self.clock = clock
        self.defaults = defaults
        super.init()
        self.manager.delegate = self
        self.authorizationStatus = manager.authorizationStatus
        self.manager.pausesLocationUpdatesAutomatically = true
        self.syncEngine.onLocationRevocationSynced = { [weak self] coupleId, grantVersion in
            self?.handleSyncedLocationRevocation(coupleId: coupleId, grantVersion: grantVersion)
        }
    }

    public func configure(coupleId: UUID, ownerId: UUID? = nil, settings: SharingSettingsDTO) {
        let scopeChanged = activeCoupleId != coupleId || activeOwnerId != ownerId
        if scopeChanged {
            publishTask?.cancel()
            publishTask = nil
            ownGeocoder.cancelGeocode()
            ownGeocodeRequestID = UUID()
            lastOwnFix = nil
            partnerLocation = nil
            partnerFetchError = nil
            lastPublishThrottleAt = nil
            lastPublishAttemptAt = nil
            lastSuccessfulPublishAt = nil
            lastGeocodedOwnLocation = nil
            ownPlaceLabel = nil
            ownSavedPlaces = []
            lastPublishedSavedPlaceName = nil
        }
        self.activeCoupleId = coupleId
        self.activeOwnerId = ownerId
        self.baseSharingSettings = settings
        self.hasSyncedServerGrant = false
        let pendingRevocation = syncEngine.pendingLocationRevocation(for: coupleId)
        self.pendingOfflineStopSync = pendingRevocation != nil
        self.pendingRevocationCoupleId = pendingRevocation == nil ? nil : coupleId
        self.pendingRevocationGrantVersion = pendingRevocation?.minGrantVersion
        self.pendingRevocationRevertToPrevious = pendingRevocation?.revertToPrevious ?? false
        // Always-on precise continuous sharing per user requirement
        self.sharingMode = pendingRevocation == nil ? .smart : .private
        self.previousMode = .smart
        self.precision = .precise
        self.liveExpiresAt = nil
        hydrateCachedLocationsIfAvailable()
        applyCoreLocationMode()
    }

    public func syncBaseSharingSettings(_ settings: SharingSettingsDTO) {
        var merged = settings
        if hasSyncedServerGrant && sharingMode != .private {
            merged.locationMode = sharingMode
            merged.locationPrecision = precision
        }
        self.baseSharingSettings = merged
    }

    public var hasConfirmedShareWithPartner: Bool {
        hasSyncedServerGrant && sharingMode != .private && !pendingOfflineStopSync
    }

    public var accuracyAuthorization: CLAccuracyAuthorization {
        manager.accuracyAuthorization
    }

    public func clearPartnerState() {
        clearPersistedPartnerLocation(coupleId: activeCoupleId, ownerId: activeOwnerId)
        clearPersistedOwnFix(coupleId: activeCoupleId, ownerId: activeOwnerId)
        publishTask?.cancel()
        publishTask = nil
        ownGeocoder.cancelGeocode()
        ownGeocodeRequestID = UUID()
        activeCoupleId = nil
        activeOwnerId = nil
        hasSyncedServerGrant = false
        pendingOfflineStopSync = false
        pendingRevocationCoupleId = nil
        pendingRevocationGrantVersion = nil
        pendingRevocationRevertToPrevious = false
        lastOwnFix = nil
        ownPlaceLabel = nil
        ownSavedPlaces = []
        lastPublishedSavedPlaceName = nil
        partnerLocation = nil
        partnerFetchError = nil
        applyCoreLocationMode()
    }

    #if USTWO_PREVIEW
    public func seedPreviewOwnFix(
        location: CLLocation,
        liveExpiresAt: Date?,
        lastSuccessfulPublishAt: Date? = nil
    ) {
        self.lastOwnFix = location
        self.lastSuccessfulPublishAt = lastSuccessfulPublishAt
        self.lastPublishAttemptAt = lastSuccessfulPublishAt
        self.hasSyncedServerGrant = true
        if let exp = liveExpiresAt, exp > clock.now {
            self.sharingMode = .live
            self.liveExpiresAt = exp
        }
    }
    #endif

    public func requestWhenInUsePermission() {
        manager.requestWhenInUseAuthorization()
    }

    public func requestAlwaysPermission() {
        hasRequestedAlwaysUpgrade = true
        manager.requestAlwaysAuthorization()
    }

    /// Re-reads the OS authorization after returning from Settings; CoreLocation remains the source of truth.
    /// Updates the owner's saved places for outgoing `place_label` matching.
    /// When the owner creates/edits/deletes a saved place while inside its radius,
    /// triggers an immediate republish so the partner sees the updated place name right away.
    public func updateOwnSavedPlaces(_ places: [SavedPlaceItem], republishIfChanged: Bool = false) {
        ownSavedPlaces = places
        guard republishIfChanged,
              activeCoupleId != nil,
              sharingMode != .private,
              precision == .precise,
              let fix = lastOwnFix else { return }
        let matched = matchedOwnSavedPlaceName(for: fix)
        if matched != lastPublishedSavedPlaceName {
            lastPublishThrottleAt = nil
            handleIncomingLocation(fix)
        }
    }

    private func matchedOwnSavedPlaceName(for location: CLLocation) -> String? {
        SavedPlaceMatcher.matchForDisplay(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracyMeters: location.horizontalAccuracy,
            measuredAt: location.timestamp,
            precisionLevel: precision,
            now: clock.now,
            places: ownSavedPlaces,
            requireFresh: false
        )
    }

    public func refreshAuthorizationStatus() {
        authorizationStatus = manager.authorizationStatus
    }

    /// Requests one current fix using the existing CLLocationManager and current OS permission.
    public func requestLocationRefresh() {
        refreshAuthorizationStatus()
        guard authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse else { return }
        manager.requestLocation()
        if sharingMode != .private { manager.startUpdatingLocation() }
    }

    public var hasPromptedAlwaysUpgrade: Bool {
        hasRequestedAlwaysUpgrade
    }

    /// Always-on precise continuous sharing: auto-requests Always background permission and keeps smart+precise active.
    public func ensureDefaultSharingOnMapOpen() async {
        let status = manager.authorizationStatus
        self.authorizationStatus = status
        if status == .notDetermined {
            hasRequestedAlwaysUpgrade = true
            manager.requestAlwaysAuthorization()
            return
        }
        if status == .authorizedWhenInUse && !hasRequestedAlwaysUpgrade {
            hasRequestedAlwaysUpgrade = true
            manager.requestAlwaysAuthorization()
        }
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            guard activeCoupleId != nil, !pendingOfflineStopSync else { return }
            if sharingMode != .live {
                self.sharingMode = .smart
            }
            self.precision = .precise
            let allowBackground = (status == .authorizedAlways)
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 20
            manager.allowsBackgroundLocationUpdates = allowBackground
            manager.pausesLocationUpdatesAutomatically = !allowBackground
            manager.startMonitoringSignificantLocationChanges()
            manager.startUpdatingLocation()
            hydrateCachedLocationsIfAvailable()
            if lastOwnFix == nil || clock.now.timeIntervalSince(lastOwnFix!.timestamp) > 60 {
                manager.requestLocation()
            }
            if !hasSyncedServerGrant && sharingMode != .live {
                try? await setMode(.smart, precision: .precise)
            } else if let fix = lastOwnFix,
                      Self.isOwnFixFresh(fix, now: clock.now),
                      (lastPublishThrottleAt == nil || clock.now.timeIntervalSince(lastPublishThrottleAt!) >= 20) {
                lastPublishThrottleAt = nil
                handleIncomingLocation(fix)
            }
        }
    }

    /// Waits for server confirmation before marking sharing active (U08 / B03).
    public func setMode(_ mode: LocationSharingMode, precision: LocationPrecision) async throws {
        guard let coupleId = activeCoupleId else { throw BackendError.unauthenticated }
        if mode == .private {
            await stopSharingImmediately(revertToPrevious: false)
            return
        }
        var dto = baseSharingSettings
        dto.locationMode = mode
        dto.locationPrecision = precision
        let version = try await gateway.updateSharingSettings(coupleId: coupleId, settings: dto)
        self.baseSharingSettings = dto
        self.grantVersion = version
        self.hasSyncedServerGrant = true
        self.sharingMode = mode
        self.previousMode = mode
        self.precision = precision
        self.liveExpiresAt = nil
        self.pendingOfflineStopSync = false
        self.pendingRevocationCoupleId = nil
        self.pendingRevocationGrantVersion = nil
        self.pendingRevocationRevertToPrevious = false
        self.lastPublishThrottleAt = nil
        applyCoreLocationMode()
        if let fix = lastOwnFix, Self.isOwnFixFresh(fix, now: clock.now) {
            handleIncomingLocation(fix)
        }
    }

    /// Live sharing strictly supports 15/30/60 minutes and requires server confirmation (B03 / U08).
    public func startLive(durationMinutes: Int, precision: LocationPrecision) async throws {
        guard [15, 30, 60].contains(durationMinutes), let coupleId = activeCoupleId else {
            throw BackendError.forbidden("Thời lượng chia sẻ trực tiếp chỉ hỗ trợ 15, 30 hoặc 60 phút.")
        }
        let priorMode = (sharingMode == .live) ? previousMode : sharingMode
        let result = try await gateway.startLiveLocation(coupleId: coupleId, durationMinutes: durationMinutes, precision: precision)
        self.previousMode = priorMode
        self.grantVersion = result.grantVersion
        self.liveExpiresAt = result.expiresAt
        self.sharingMode = .live
        self.precision = precision
        self.pendingOfflineStopSync = false
        self.pendingRevocationCoupleId = nil
        self.pendingRevocationGrantVersion = nil
        self.pendingRevocationRevertToPrevious = false
        self.hasSyncedServerGrant = true
        applyCoreLocationMode()
    }

    /// Stops sharing immediately on device, bumps grantVersion, and persists durable revocation if offline (AC10 / B03 / U09).
    public func stopSharingImmediately(revertToPrevious: Bool = false) async {
        let nextMode: LocationSharingMode = (revertToPrevious && sharingMode == .live) ? previousMode : .private
        sharingMode = nextMode
        liveExpiresAt = nil
        grantVersion += 1
        lastPublishThrottleAt = nil
        publishTask?.cancel()
        publishTask = nil
        if nextMode == .private { lastPublishAttemptAt = nil }
        applyCoreLocationMode()

        guard let coupleId = activeCoupleId else { return }
        do {
            let serverVersion = try await gateway.stopLocationSharing(
                coupleId: coupleId,
                revertToPrevious: revertToPrevious,
                minGrantVersion: grantVersion
            )
            grantVersion = max(grantVersion, serverVersion)
            hasSyncedServerGrant = true
            pendingOfflineStopSync = false
            pendingRevocationCoupleId = nil
            pendingRevocationGrantVersion = nil
            pendingRevocationRevertToPrevious = false
        } catch {
            hasSyncedServerGrant = false
            pendingOfflineStopSync = true
            pendingRevocationCoupleId = coupleId
            pendingRevocationGrantVersion = grantVersion
            pendingRevocationRevertToPrevious = revertToPrevious
            syncEngine.enqueueLocationRevocation(coupleId: coupleId, minGrantVersion: grantVersion, revertToPrevious: revertToPrevious)
            await syncEngine.flushAllPending(activeSenderId: activeOwnerId)
        }
    }

    private func handleSyncedLocationRevocation(coupleId: UUID, grantVersion: Int64) {
        guard LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: pendingRevocationCoupleId,
            pendingGrantVersion: pendingRevocationGrantVersion,
            acknowledgedCoupleId: coupleId,
            acknowledgedGrantVersion: grantVersion
        ) else { return }
        pendingOfflineStopSync = false
        pendingRevocationCoupleId = nil
        pendingRevocationGrantVersion = nil
        if pendingRevocationRevertToPrevious {
            sharingMode = previousMode
            applyCoreLocationMode()
        }
        pendingRevocationRevertToPrevious = false
        hasSyncedServerGrant = true
    }

    /// Refreshes partner location: clears pin immediately when revoked or live-expired; retains last-known authorized location when sharing remains active without a brand-new fix (B03 / U09).
    public func refreshPartnerLocation() async {
        guard let coupleId = activeCoupleId else { return }
        let ownerId = activeOwnerId
        do {
            let loc = try await gateway.readPartnerLocation(coupleId: coupleId)
            guard activeCoupleId == coupleId, activeOwnerId == ownerId else { return }
            partnerFetchError = nil
            if !loc.shared || loc.mode == .private {
                partnerLocation = nil
                clearPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId)
            } else if loc.mode == .live, let liveExp = loc.liveExpiresAt, clock.now >= liveExp {
                partnerLocation = nil
                clearPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId)
            } else if loc.hasFix, Self.isPartnerFixAuthorized(loc, now: clock.now) {
                partnerLocation = loc
                persistPartnerLocation(loc)
            } else if !loc.hasFix, loc.mode != .live {
                // Partner still has continuous sharing enabled, but no new fix has arrived yet:
                // keep showing their last-known authorized location only if mode & precision still match.
                let isCompatible: (PartnerLocationDTO) -> Bool = { cached in
                    Self.isPartnerFixAuthorized(cached, now: self.clock.now)
                        && cached.mode != .live
                        && (loc.precisionLevel == nil || cached.precisionLevel == loc.precisionLevel)
                }
                if let existing = partnerLocation, isCompatible(existing) {
                    return
                }
                if let cached = loadPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId),
                   isCompatible(cached) {
                    partnerLocation = cached
                } else {
                    partnerLocation = nil
                    clearPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId)
                }
            } else {
                partnerLocation = nil
                clearPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId)
            }
        } catch BackendError.forbidden {
            guard activeCoupleId == coupleId, activeOwnerId == ownerId else { return }
            partnerLocation = nil
            partnerFetchError = nil
            clearPersistedPartnerLocation(coupleId: coupleId, ownerId: ownerId)
        } catch {
            guard activeCoupleId == coupleId, activeOwnerId == ownerId else { return }
            partnerFetchError = "Không thể cập nhật vị trí lúc này. Thử lại khi có mạng."
        }
    }

    // MARK: - Canonical Freshness & Privacy Helpers (Single Source of Truth for Map, Home, Distance & Directions)

    public static func isValidCoordinate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude.isFinite
            && coordinate.longitude.isFinite
            && (-90...90).contains(coordinate.latitude)
            && (-180...180).contains(coordinate.longitude)
    }

    public static func isValidFix(_ location: CLLocation) -> Bool {
        isValidCoordinate(location.coordinate)
            && location.horizontalAccuracy.isFinite
            && location.horizontalAccuracy >= 0
    }

    public static func isOwnFixFresh(_ fix: CLLocation?, now: Date) -> Bool {
        guard let fix, isValidFix(fix) else { return false }
        let age = now.timeIntervalSince(fix.timestamp)
        return age >= -60 && age <= maxFreshAgeSeconds
    }

    public static func isPartnerFixAuthorized(_ partner: PartnerLocationDTO?, now: Date) -> Bool {
        guard let p = partner, p.shared, p.hasFix,
              p.mode != .private,
              let latitude = p.latitude, let longitude = p.longitude,
              latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return false }
        if p.mode == .live {
            if let liveExp = p.liveExpiresAt, now >= liveExp { return false }
            if let exp = p.expiresAt, now >= exp { return false }
        }
        return true
    }

    public static func isPartnerFixFresh(_ partner: PartnerLocationDTO?, now: Date) -> Bool {
        guard isPartnerFixAuthorized(partner, now: now),
              let p = partner,
              let measured = p.measuredAt else { return false }
        let age = now.timeIntervalSince(measured)
        return age >= -60 && age <= maxFreshAgeSeconds
    }

    public static func canOpenDirectDirections(partner: PartnerLocationDTO?, now: Date) -> Bool {
        guard isPartnerFixFresh(partner, now: now),
              let p = partner,
              let latitude = p.latitude, let longitude = p.longitude,
              latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude),
              let accuracy = p.accuracyMeters,
              accuracy.isFinite, accuracy >= 0, accuracy <= maxDistanceAccuracyMeters else { return false }
        return true
    }

    public static func recommendedIntervalSeconds(
        mode: LocationSharingMode,
        speedMps: Double,
        batteryPercent: Int,
        isLowPowerMode: Bool
    ) -> TimeInterval {
        if mode == .private { return .infinity }
        if batteryPercent < 10 || isLowPowerMode {
            return mode == .live ? 60 : 300
        }
        if mode == .live {
            return batteryPercent < 20 ? 15 : 5
        }
        if mode == .batterySaver {
            return 300
        }
        let multiplier: Double = batteryPercent < 20 ? 2.0 : 1.0
        if speedMps >= 3.0 { return 15 * multiplier }
        if speedMps >= 0.5 { return 30 * multiplier }
        return 120 * multiplier
    }

    public static func fuzzCoordinate(lat: Double, lng: Double) -> (lat: Double, lng: Double) {
        let step = 0.005
        return (
            lat: (lat / step).rounded() * step,
            lng: (lng / step).rounded() * step
        )
    }

    public static func safeDistanceMeters(
        ownLocation: CLLocation?,
        partner: PartnerLocationDTO?,
        now: Date
    ) -> Double? {
        guard let own = ownLocation,
              isPartnerFixFresh(partner, now: now),
              let p = partner,
              let pLat = p.latitude, let pLng = p.longitude,
              pLat.isFinite, pLng.isFinite,
              (-90...90).contains(pLat), (-180...180).contains(pLng),
              let pAcc = p.accuracyMeters else { return nil }

        let ownAge = now.timeIntervalSince(own.timestamp)
        guard ownAge >= -60 && ownAge <= maxFreshAgeSeconds,
              own.coordinate.latitude.isFinite, own.coordinate.longitude.isFinite,
              (-90...90).contains(own.coordinate.latitude), (-180...180).contains(own.coordinate.longitude),
              own.horizontalAccuracy.isFinite, own.horizontalAccuracy >= 0 && own.horizontalAccuracy <= maxDistanceAccuracyMeters,
              pAcc.isFinite, pAcc >= 0 && pAcc <= maxDistanceAccuracyMeters else {
            return nil
        }
        let partnerLoc = CLLocation(latitude: pLat, longitude: pLng)
        return own.distance(from: partnerLoc)
    }

    public func checkLiveExpiryIfNeeded() {
        if sharingMode == .live, let exp = liveExpiresAt, clock.now >= exp {
            sharingMode = previousMode
            liveExpiresAt = nil
            applyCoreLocationMode()
        }
        if let p = partnerLocation, !Self.isPartnerFixAuthorized(p, now: clock.now) {
            partnerLocation = nil
        }
    }

    private func applyCoreLocationMode() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()

        guard sharingMode != .private else {
            manager.allowsBackgroundLocationUpdates = false
            manager.pausesLocationUpdatesAutomatically = true
            return
        }

        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let allowBackground = (authorizationStatus == .authorizedAlways)
        switch sharingMode {
        case .private:
            break
        case .batterySaver:
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 250
            manager.allowsBackgroundLocationUpdates = allowBackground
            manager.pausesLocationUpdatesAutomatically = !allowBackground
            manager.startMonitoringSignificantLocationChanges()
        case .smart:
            manager.desiredAccuracy = lowPower ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyBest
            manager.distanceFilter = lowPower ? 50 : 20
            manager.allowsBackgroundLocationUpdates = allowBackground
            manager.pausesLocationUpdatesAutomatically = !allowBackground
            manager.startMonitoringSignificantLocationChanges()
            manager.startUpdatingLocation()
        case .live:
            manager.desiredAccuracy = precision == .precise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 10
            manager.allowsBackgroundLocationUpdates = allowBackground
            manager.pausesLocationUpdatesAutomatically = !allowBackground
            manager.startMonitoringSignificantLocationChanges()
            manager.startUpdatingLocation()
        }
    }

    private func handleIncomingLocation(_ location: CLLocation) {
        checkLiveExpiryIfNeeded()
        guard Self.isValidFix(location) else { return }
        lastOwnFix = location
        onOwnLocationUpdated?(location)
        persistOwnFix(location, placeLabel: ownPlaceLabel)

        guard activeCoupleId != nil else { return }
        resolveOwnPlaceLabelIfNeeded(for: location)

        guard let coupleId = activeCoupleId, sharingMode != .private else { return }

        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBattery = UIDevice.current.batteryLevel
        let batteryPct = rawBattery >= 0 ? Int(rawBattery * 100) : 100
        let interval = Self.recommendedIntervalSeconds(
            mode: sharingMode,
            speedMps: max(0, location.speed),
            batteryPercent: batteryPct,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )

        if let last = lastPublishThrottleAt, clock.now.timeIntervalSince(last) < interval {
            return
        }
        lastPublishThrottleAt = clock.now
        lastPublishAttemptAt = clock.now

        let coords: (lat: Double, lng: Double)
        if precision == .approximate {
            coords = Self.fuzzCoordinate(lat: location.coordinate.latitude, lng: location.coordinate.longitude)
        } else {
            coords = (location.coordinate.latitude, location.coordinate.longitude)
        }

        let currentVersion = grantVersion
        let speedVal: Double? = (precision == .precise && location.speed >= 0) ? location.speed : nil
        let headingVal: Double? = (precision == .precise && location.course >= 0) ? location.course : nil

        let matchedSavedName = precision == .precise ? matchedOwnSavedPlaceName(for: location) : nil
        let resolvedPlaceLabel = precision == .precise ? (matchedSavedName ?? ownPlaceLabel) : nil
        lastPublishedSavedPlaceName = matchedSavedName

        let ownerID = activeOwnerId
        let gateway = self.gateway
        publishTask?.cancel()
        publishTask = Task { [weak self, gateway] in
            do {
                let accepted = try await gateway.publishLocation(
                    coupleId: coupleId,
                    grantVersion: currentVersion,
                    lat: coords.lat,
                    lng: coords.lng,
                    accuracy: location.horizontalAccuracy,
                    measuredAt: location.timestamp,
                    speed: speedVal,
                    heading: headingVal,
                    placeLabel: resolvedPlaceLabel
                )
                guard let self,
                      Self.shouldRecordSuccessfulPublish(
                        accepted: accepted,
                        isCancelled: Task.isCancelled,
                        activeCoupleMatches: self.activeCoupleId == coupleId,
                        activeOwnerMatches: self.activeOwnerId == ownerID,
                        grantVersionMatches: self.grantVersion == currentVersion,
                        sharingIsActive: self.sharingMode != .private
                      ) else { return }
                self.lastSuccessfulPublishAt = self.clock.now
            } catch {
                // A failed attempt must not move the last-successful timestamp.
            }
        }
    }

    private func resolveOwnPlaceLabelIfNeeded(for location: CLLocation) {
        guard let coupleId = activeCoupleId else { return }
        let ownerSnapshot = activeOwnerId
        let previousGeocodedLocation = lastGeocodedOwnLocation
        let movedEnough = previousGeocodedLocation.map { location.distance(from: $0) >= 200 } ?? true
        let shouldGeocode = movedEnough || ownPlaceLabel == nil
        guard shouldGeocode else { return }

        ownGeocoder.cancelGeocode()
        let requestID = UUID()
        ownGeocodeRequestID = requestID
        lastGeocodedOwnLocation = location
        if movedEnough {
            ownPlaceLabel = nil
        }
        let locSnapshot = location
        ownGeocoder.reverseGeocodeLocation(locSnapshot, preferredLocale: Locale(identifier: "vi_VN")) { [weak self] placemarks, _ in
            guard let pm = placemarks?.first else { return }
            let parts = [pm.subLocality, pm.locality ?? pm.subAdministrativeArea, pm.administrativeArea]
                .compactMap { raw -> String? in
                    guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                    return t
                }
            var unique: [String] = []
            for p in parts where !unique.contains(p) { unique.append(p) }
            let shortLabel = unique.prefix(2).joined(separator: ", ")
            guard !shortLabel.isEmpty else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      self.ownGeocodeRequestID == requestID,
                      self.activeCoupleId == coupleId,
                      self.activeOwnerId == ownerSnapshot,
                      let currentFix = self.lastOwnFix,
                      currentFix.distance(from: locSnapshot) < 200 else { return }
                self.ownPlaceLabel = shortLabel
                self.persistOwnFix(currentFix, placeLabel: shortLabel)
            }
        }
    }

    private func hydrateCachedLocationsIfAvailable() {
        guard let coupleId = activeCoupleId else { return }
        let status = manager.authorizationStatus
        self.authorizationStatus = status

        if status == .authorizedAlways || status == .authorizedWhenInUse {
            var candidateFix = lastOwnFix
            var candidateLabel = ownPlaceLabel

            if let persisted = loadPersistedOwnFix(coupleId: coupleId, ownerId: activeOwnerId) {
                if candidateFix == nil || persisted.location.timestamp > candidateFix!.timestamp {
                    candidateFix = persisted.location
                    candidateLabel = persisted.placeLabel ?? candidateLabel
                } else if candidateLabel == nil,
                          let current = candidateFix,
                          current.distance(from: persisted.location) < 200 {
                    candidateLabel = persisted.placeLabel
                }
            }

            if let osCached = manager.location,
               Self.isValidFix(osCached),
               clock.now.timeIntervalSince(osCached.timestamp) >= -60 {
                if candidateFix == nil || osCached.timestamp > candidateFix!.timestamp {
                    let moved = candidateFix.map { osCached.distance(from: $0) >= 200 } ?? true
                    candidateFix = osCached
                    if moved { candidateLabel = nil }
                }
            }

            if let resolved = candidateFix {
                lastOwnFix = resolved
                ownPlaceLabel = candidateLabel
                if candidateLabel == nil {
                    resolveOwnPlaceLabelIfNeeded(for: resolved)
                }
            }
        }

        if partnerLocation == nil,
           let cachedPartner = loadPersistedPartnerLocation(coupleId: coupleId, ownerId: activeOwnerId),
           Self.isPartnerFixAuthorized(cachedPartner, now: clock.now) {
            partnerLocation = cachedPartner
        }
    }

    private func ownCacheKey(coupleId: UUID, ownerId: UUID?) -> String {
        "ustwo.location.lastOwn.\(ownerId?.uuidString ?? "self").\(coupleId.uuidString)"
    }

    private func partnerCacheKey(coupleId: UUID, ownerId: UUID?) -> String {
        "ustwo.location.lastPartner.\(ownerId?.uuidString ?? "self").\(coupleId.uuidString)"
    }

    private func persistOwnFix(_ location: CLLocation, placeLabel: String?) {
        #if USTWO_PREVIEW
        return
        #else
        guard let coupleId = activeCoupleId, Self.isValidFix(location) else { return }
        let payload = CachedOwnLocation(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracyMeters: location.horizontalAccuracy,
            timestamp: location.timestamp,
            placeLabel: placeLabel
        )
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: ownCacheKey(coupleId: coupleId, ownerId: activeOwnerId))
        }
        #endif
    }

    private func loadPersistedOwnFix(coupleId: UUID, ownerId: UUID?) -> (location: CLLocation, placeLabel: String?)? {
        #if USTWO_PREVIEW
        return nil
        #else
        guard let data = defaults.data(forKey: ownCacheKey(coupleId: coupleId, ownerId: ownerId)),
              let cached = try? JSONDecoder().decode(CachedOwnLocation.self, from: data) else { return nil }
        let coord = CLLocationCoordinate2D(latitude: cached.latitude, longitude: cached.longitude)
        guard Self.isValidCoordinate(coord), clock.now.timeIntervalSince(cached.timestamp) >= -60 else { return nil }
        let loc = CLLocation(
            coordinate: coord,
            altitude: 0,
            horizontalAccuracy: cached.accuracyMeters,
            verticalAccuracy: cached.accuracyMeters,
            timestamp: cached.timestamp
        )
        return (loc, cached.placeLabel)
        #endif
    }

    private func clearPersistedOwnFix(coupleId: UUID?, ownerId: UUID?) {
        guard let coupleId else { return }
        defaults.removeObject(forKey: ownCacheKey(coupleId: coupleId, ownerId: ownerId))
    }

    private func persistPartnerLocation(_ partner: PartnerLocationDTO) {
        #if USTWO_PREVIEW
        return
        #else
        guard let coupleId = activeCoupleId, Self.isPartnerFixAuthorized(partner, now: clock.now) else { return }
        if let data = try? JSONEncoder().encode(partner) {
            defaults.set(data, forKey: partnerCacheKey(coupleId: coupleId, ownerId: activeOwnerId))
        }
        #endif
    }

    private func loadPersistedPartnerLocation(coupleId: UUID, ownerId: UUID?) -> PartnerLocationDTO? {
        #if USTWO_PREVIEW
        return nil
        #else
        guard let data = defaults.data(forKey: partnerCacheKey(coupleId: coupleId, ownerId: ownerId)),
              let cached = try? JSONDecoder().decode(PartnerLocationDTO.self, from: data) else { return nil }
        return cached
        #endif
    }

    private func clearPersistedPartnerLocation(coupleId: UUID?, ownerId: UUID?) {
        guard let coupleId else { return }
        defaults.removeObject(forKey: partnerCacheKey(coupleId: coupleId, ownerId: ownerId))
    }

    static func shouldRecordSuccessfulPublish(
        accepted: Bool,
        isCancelled: Bool,
        activeCoupleMatches: Bool,
        activeOwnerMatches: Bool,
        grantVersionMatches: Bool,
        sharingIsActive: Bool
    ) -> Bool {
        accepted && !isCancelled && activeCoupleMatches && activeOwnerMatches && grantVersionMatches && sharingIsActive
    }
}

extension LocationPrivacyService: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse && !self.hasRequestedAlwaysUpgrade {
                self.hasRequestedAlwaysUpgrade = true
                self.manager.requestAlwaysAuthorization()
            }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                guard self.activeCoupleId != nil, !self.pendingOfflineStopSync else {
                    self.applyCoreLocationMode()
                    return
                }
                if self.sharingMode != .live {
                    self.sharingMode = .smart
                }
                self.precision = .precise
                let allowBackground = (status == .authorizedAlways)
                self.manager.desiredAccuracy = kCLLocationAccuracyBest
                self.manager.distanceFilter = 20
                self.manager.allowsBackgroundLocationUpdates = allowBackground
                self.manager.pausesLocationUpdatesAutomatically = !allowBackground
                self.manager.startMonitoringSignificantLocationChanges()
                self.manager.startUpdatingLocation()
                self.hydrateCachedLocationsIfAvailable()
                if self.sharingMode != .live {
                    try? await self.setMode(.smart, precision: .precise)
                }
            } else {
                if status == .denied || status == .restricted {
                    self.lastOwnFix = nil
                    self.ownPlaceLabel = nil
                    self.clearPersistedOwnFix(coupleId: self.activeCoupleId, ownerId: self.activeOwnerId)
                }
                self.applyCoreLocationMode()
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.handleIncomingLocation(latest)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Required by CoreLocation when calling requestLocation(); transient fix errors recover on next update
    }
}
