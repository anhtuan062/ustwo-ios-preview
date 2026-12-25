import CoreLocation
import Foundation
import Observation
import UIKit

/// Smart privacy-first Location service (T04 / AC09 / AC10 / AC11).
/// - Separates iOS CoreLocation permission from partner-sharing consent (defaults to `.private`).
/// - Adapts accuracy & update cadence to movement, battery (<20% / <10%), and Low Power Mode.
/// - Fuzzes coordinates locally BEFORE upload when precision == `.approximate`.
/// - Handles offline stop immediately with monotonic `grantVersion` + durable revocation queue (AC10).
/// - Never computes fake distance or arrival alerts from stale/inaccurate coordinates (AC11).
@MainActor
@Observable
public final class LocationPrivacyService: NSObject {
    public private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    public private(set) var sharingMode: LocationSharingMode = .private
    public private(set) var previousMode: LocationSharingMode = .private
    public private(set) var precision: LocationPrecision = .approximate
    public private(set) var grantVersion: Int64 = 1
    public private(set) var liveExpiresAt: Date?
    public private(set) var lastOwnFix: CLLocation?
    public private(set) var partnerLocation: PartnerLocationDTO?
    public private(set) var pendingOfflineStopSync: Bool = false

    private let manager = CLLocationManager()
    private let gateway: BackendGatewayProtocol
    private let syncEngine: SyncEngine
    private let clock: ClockProtocol
    private var activeCoupleId: UUID?
    private var lastPublishedAt: Date?

    public init(gateway: BackendGatewayProtocol, syncEngine: SyncEngine, clock: ClockProtocol = SystemClock()) {
        self.gateway = gateway
        self.syncEngine = syncEngine
        self.clock = clock
        super.init()
        self.manager.delegate = self
        self.authorizationStatus = manager.authorizationStatus
        self.manager.pausesLocationUpdatesAutomatically = true
    }

    public func configure(coupleId: UUID, settings: SharingSettingsDTO) {
        self.activeCoupleId = coupleId
        self.sharingMode = settings.locationMode
        self.precision = settings.locationPrecision
        applyCoreLocationMode()
    }

    public func requestWhenInUsePermission() {
        manager.requestWhenInUseAuthorization()
    }

    public func requestAlwaysPermission() {
        manager.requestAlwaysAuthorization()
    }

    public func setMode(_ mode: LocationSharingMode, precision: LocationPrecision) async throws {
        guard let coupleId = activeCoupleId else { return }
        if mode == .private {
            await stopSharingImmediately(revertToPrevious: false)
            return
        }
        self.sharingMode = mode
        self.previousMode = mode
        self.precision = precision
        self.liveExpiresAt = nil
        var dto = SharingSettingsDTO.privacyDefault
        dto.locationMode = mode
        dto.locationPrecision = precision
        let version = try await gateway.updateSharingSettings(coupleId: coupleId, settings: dto)
        self.grantVersion = version
        applyCoreLocationMode()
    }

    public func startLive(durationMinutes: Int, precision: LocationPrecision) async throws {
        guard [15, 30, 60].contains(durationMinutes), let coupleId = activeCoupleId else { return }
        if sharingMode != .live {
            previousMode = sharingMode
        }
        let result = try await gateway.startLiveLocation(coupleId: coupleId, durationMinutes: durationMinutes, precision: precision)
        self.grantVersion = result.grantVersion
        self.liveExpiresAt = result.expiresAt
        self.sharingMode = .live
        self.precision = precision
        applyCoreLocationMode()
    }

    /// Stops sharing immediately on device, drops any pending fix, bumps grantVersion, and persists offline revocation if offline (AC10).
    public func stopSharingImmediately(revertToPrevious: Bool = false) async {
        let nextMode: LocationSharingMode = (revertToPrevious && sharingMode == .live) ? previousMode : .private
        sharingMode = nextMode
        liveExpiresAt = nil
        grantVersion += 1
        applyCoreLocationMode()

        guard let coupleId = activeCoupleId else { return }
        do {
            let serverVersion = try await gateway.stopLocationSharing(
                coupleId: coupleId,
                revertToPrevious: revertToPrevious,
                minGrantVersion: grantVersion
            )
            grantVersion = max(grantVersion, serverVersion)
            pendingOfflineStopSync = false
        } catch {
            // Queue durable revocation to execute FIRST on reconnect (AC10)
            syncEngine.enqueueLocationRevocation(coupleId: coupleId, minGrantVersion: grantVersion, revertToPrevious: revertToPrevious)
            pendingOfflineStopSync = true
        }
    }

    public func refreshPartnerLocation() async {
        guard let coupleId = activeCoupleId else { return }
        if let loc = try? await gateway.readPartnerLocation(coupleId: coupleId) {
            self.partnerLocation = loc
        }
    }

    /// Pure adaptive cadence helper (unit-testable): respects battery <20%, <10%, Low Power Mode, and movement speed.
    public static func recommendedIntervalSeconds(
        mode: LocationSharingMode,
        speedMps: Double,
        batteryPercent: Int,
        isLowPowerMode: Bool
    ) -> TimeInterval {
        if mode == .private { return .infinity }
        if batteryPercent < 10 || isLowPowerMode {
            return mode == .live ? 60 : 1200 // Save battery under 10% or LPM
        }
        if mode == .live {
            return batteryPercent < 20 ? 15 : 5
        }
        if mode == .batterySaver {
            return 900
        }
        // Smart mode
        let multiplier: Double = batteryPercent < 20 ? 2.0 : 1.0
        if speedMps >= 5.0 { return 20 * multiplier }      // Driving: 10-30s
        if speedMps >= 0.8 { return 45 * multiplier }      // Walking: 30-60s
        return 900 * multiplier                             // Stationary: 10-30m
    }

    /// Client-side approximate coordinate fuzzing (~500m grid) applied BEFORE sending (AC11).
    public static func fuzzCoordinate(lat: Double, lng: Double) -> (lat: Double, lng: Double) {
        let step = 0.005
        return (
            lat: (lat / step).rounded() * step,
            lng: (lng / step).rounded() * step
        )
    }

    /// Computes distance ONLY when both fixes are fresh (<30 min) and have acceptable accuracy (<300m) (AC11).
    public static func safeDistanceMeters(
        ownLocation: CLLocation?,
        partner: PartnerLocationDTO?,
        now: Date
    ) -> Double? {
        guard let own = ownLocation,
              let p = partner,
              p.shared, p.hasFix,
              let pLat = p.latitude, let pLng = p.longitude,
              let pMeasured = p.measuredAt,
              let pAcc = p.accuracyMeters else { return nil }

        let maxAge: TimeInterval = 30 * 60
        guard now.timeIntervalSince(own.timestamp) <= maxAge,
              now.timeIntervalSince(pMeasured) <= maxAge,
              own.horizontalAccuracy >= 0 && own.horizontalAccuracy <= 300,
              pAcc <= 300 else {
            return nil
        }
        let partnerLoc = CLLocation(latitude: pLat, longitude: pLng)
        return own.distance(from: partnerLoc)
    }

    /// Checks whether a live session has expired on clock and reverts to previousMode (AC09).
    public func checkLiveExpiryIfNeeded() {
        if sharingMode == .live, let exp = liveExpiresAt, clock.now >= exp {
            sharingMode = previousMode
            liveExpiresAt = nil
            applyCoreLocationMode()
        }
    }

    private func applyCoreLocationMode() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()

        guard sharingMode != .private else {
            manager.allowsBackgroundLocationUpdates = false
            return
        }

        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        switch sharingMode {
        case .private:
            break
        case .batterySaver:
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 250
            manager.startMonitoringSignificantLocationChanges()
        case .smart:
            manager.desiredAccuracy = lowPower ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = lowPower ? 150 : 35
            manager.allowsBackgroundLocationUpdates = (authorizationStatus == .authorizedAlways)
            manager.startMonitoringSignificantLocationChanges()
            manager.startUpdatingLocation()
        case .live:
            manager.desiredAccuracy = precision == .precise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 10
            manager.allowsBackgroundLocationUpdates = (authorizationStatus == .authorizedAlways)
            manager.startUpdatingLocation()
        }
    }

    private func handleIncomingLocation(_ location: CLLocation) {
        checkLiveExpiryIfNeeded()
        lastOwnFix = location

        guard sharingMode != .private, let coupleId = activeCoupleId else { return }

        UIDevice.current.isBatteryMonitoringEnabled = true
        let batteryPct = UIDevice.current.batteryLevel >= 0 ? Int(UIDevice.current.batteryLevel * 100) : 100
        let interval = Self.recommendedIntervalSeconds(
            mode: sharingMode,
            speedMps: max(0, location.speed),
            batteryPercent: batteryPct,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )

        if let last = lastPublishedAt, clock.now.timeIntervalSince(last) < interval {
            return
        }
        lastPublishedAt = clock.now

        let coords: (lat: Double, lng: Double)
        if precision == .approximate {
            coords = Self.fuzzCoordinate(lat: location.coordinate.latitude, lng: location.coordinate.longitude)
        } else {
            coords = (location.coordinate.latitude, location.coordinate.longitude)
        }

        let currentVersion = grantVersion
        let speedVal: Double? = (precision == .precise && location.speed >= 0) ? location.speed : nil
        let headingVal: Double? = (precision == .precise && location.course >= 0) ? location.course : nil

        Task {
            _ = try? await gateway.publishLocation(
                coupleId: coupleId,
                grantVersion: currentVersion,
                lat: coords.lat,
                lng: coords.lng,
                accuracy: location.horizontalAccuracy,
                measuredAt: location.timestamp,
                speed: speedVal,
                heading: headingVal,
                placeLabel: nil
            )
        }
    }
}

extension LocationPrivacyService: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            self.applyCoreLocationMode()
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.handleIncomingLocation(latest)
        }
    }
}
