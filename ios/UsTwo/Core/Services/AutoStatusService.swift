import CallKit
import Combine
import CoreLocation
import CoreMotion
import Foundation
import UIKit

/// Role assigned to an automatically learned daytime anchor (Work vs Study).
public enum AutoDaytimeRole: String, Codable, CaseIterable, Sendable, Identifiable {
    case work
    case study

    public var id: String { rawValue }

    public var labelVi: String {
        switch self {
        case .work: return "Chỗ làm"
        case .study: return "Chỗ học"
        }
    }

    public var statusLabelVi: String {
        switch self {
        case .work: return "Đang làm"
        case .study: return "Đang học"
        }
    }
}

/// On-device learned anchor for Home / Work / School (NEVER stored in any GPS history table).
public struct LearnedPlaceAnchor: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var radiusMeters: Double
    public var visitDays: [String] // "yyyy-MM-dd" distinct days seen
    public var isConfirmed: Bool
    public var updatedAt: Date

    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

public struct AutoDetectedStatus: Equatable, Sendable {
    public let preset: StatusPreset
    public let customText: String?
    public let reasonVi: String

    public var displayLabel: String {
        if preset == .custom, let custom = customText, !custom.isEmpty {
            return custom
        }
        return preset.labelVi
    }
}

/// Smart Automatic Status Engine (100% Free Apple ID compatible):
/// - Sleep detection: screen locked / phone unused for a sustained window + stationary CoreMotion.
/// - Free detection: sustained active phone usage (screen unlocked / interacting) without call or commute.
/// - Commute & Direction: CoreMotion + GPS speed + vector toward/away from Home, Work, or School
///   (distinguishes Đang về, Đang đi làm, Đang đi học, Đang đi).
/// - Work / Study detection: explicit SavedPlaces + on-device automatic learning of Home, Work, and School.
/// - Busy detection: active phone call (CallKit CXCallObserver) or active shared calendar event.
@MainActor
public final class AutoStatusService: NSObject, ObservableObject {
    // MARK: - Persisted User Preferences

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.isEnabled)
            if isEnabled {
                startMonitoring()
            } else {
                stopMonitoring()
            }
        }
    }

    @Published public var daytimeRole: AutoDaytimeRole {
        didSet {
            UserDefaults.standard.set(daytimeRole.rawValue, forKey: Keys.daytimeRole)
        }
    }

    /// Minutes of continuous phone inactivity (locked + stationary) before inferring Sleeping during night hours.
    @Published public var inactivitySleepMinutes: Int {
        didSet {
            UserDefaults.standard.set(inactivitySleepMinutes, forKey: Keys.inactivitySleepMinutes)
        }
    }

    /// Minutes of continuous phone usage (unlocked / active) before inferring Free.
    @Published public var activeUsageFreeMinutes: Int {
        didSet {
            UserDefaults.standard.set(activeUsageFreeMinutes, forKey: Keys.activeUsageFreeMinutes)
        }
    }

    // MARK: - Live Observable State

    @Published public private(set) var learnedHome: LearnedPlaceAnchor?
    @Published public private(set) var learnedWork: LearnedPlaceAnchor?
    @Published public private(set) var learnedSchool: LearnedPlaceAnchor?
    @Published public private(set) var lastDetectedStatus: AutoDetectedStatus?
    @Published public private(set) var manualOverrideUntil: Date?
    @Published public private(set) var isOnPhoneCall: Bool = false
    @Published public private(set) var motionSummary: String = "Đang theo dõi"

    /// Callback invoked when a debounced automatic status change should be published to Supabase.
    public var onPublishAutoStatus: ((AutoDetectedStatus) async -> Void)?

    // MARK: - Private Signal State

    private let motionManager = CMMotionActivityManager()
    private let callObserver = CXCallObserver()
    private var evaluationTimer: Timer?
    private var notificationTokens: [NSObjectProtocol] = []

    private var savedPlaces: [SavedPlaceItem] = []
    private var upcomingCalendarEvents: [CalendarEventItem] = []
    private var previousFix: CLLocation?
    private var latestFix: CLLocation?
    private var stationarySince: Date?
    private var daytimeStayStart: Date?
    private var daytimeStayAnchor: CLLocation?

    private var screenLockedAt: Date?
    private var screenUnlockedAt: Date?
    private var isStationaryMotion = true
    private var isVehicleMotion = false
    private var isWalkingMotion = false

    private var pendingCandidate: AutoDetectedStatus?
    private var pendingCandidateSince: Date?
    private var lastPublishedSignature: String?
    private var isMonitoringStarted = false

    private enum Keys {
        static let isEnabled = "ustwo.auto_status.enabled"
        static let daytimeRole = "ustwo.auto_status.daytime_role"
        static let inactivitySleepMinutes = "ustwo.auto_status.sleep_minutes"
        static let activeUsageFreeMinutes = "ustwo.auto_status.free_minutes"
        static let learnedHome = "ustwo.auto_status.learned_home"
        static let learnedWork = "ustwo.auto_status.learned_work"
        static let learnedSchool = "ustwo.auto_status.learned_school"
        static let manualOverrideUntil = "ustwo.auto_status.manual_override_until"
    }

    public override init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.isEnabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = defaults.bool(forKey: Keys.isEnabled)
        }
        self.daytimeRole = AutoDaytimeRole(rawValue: defaults.string(forKey: Keys.daytimeRole) ?? "") ?? .work
        let storedSleep = defaults.integer(forKey: Keys.inactivitySleepMinutes)
        self.inactivitySleepMinutes = storedSleep > 0 ? storedSleep : 45
        let storedFree = defaults.integer(forKey: Keys.activeUsageFreeMinutes)
        self.activeUsageFreeMinutes = storedFree > 0 ? storedFree : 8

        self.learnedHome = Self.decodeAnchor(forKey: Keys.learnedHome)
        self.learnedWork = Self.decodeAnchor(forKey: Keys.learnedWork)
        self.learnedSchool = Self.decodeAnchor(forKey: Keys.learnedSchool)
        if let ts = defaults.object(forKey: Keys.manualOverrideUntil) as? Double {
            let dt = Date(timeIntervalSince1970: ts)
            self.manualOverrideUntil = dt > Date() ? dt : nil
        }

        super.init()
        self.callObserver.setDelegate(self, queue: nil)
        self.isOnPhoneCall = callObserver.calls.contains(where: { !$0.hasEnded })
        self.screenUnlockedAt = Date()
    }

    // MARK: - Lifecycle

    public func startMonitoring() {
        guard isEnabled, !isMonitoringStarted else { return }
        isMonitoringStarted = true
        registerScreenAndLifecycleObservers()
        startCoreMotionIfAvailable()

        evaluationTimer?.invalidate()
        evaluationTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAndPublishIfNeeded(now: Date())
            }
        }
    }

    public func stopMonitoring() {
        isMonitoringStarted = false
        evaluationTimer?.invalidate()
        evaluationTimer = nil
        motionManager.stopActivityUpdates()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
    }

    // MARK: - External Inputs (Location, Saved Places, Calendar, Manual Override)

    public func updateSavedPlaces(_ places: [SavedPlaceItem]) {
        self.savedPlaces = places
        evaluateAndPublishIfNeeded(now: Date())
    }

    public func updateCalendarEvents(_ events: [CalendarEventItem]) {
        self.upcomingCalendarEvents = events
    }

    public func ingestLocationFix(_ location: CLLocation, now: Date = Date()) {
        guard location.horizontalAccuracy >= 0 && location.horizontalAccuracy <= 250 else { return }
        if let prev = latestFix {
            let moved = location.distance(from: prev)
            if moved >= 35 {
                previousFix = prev
                stationarySince = nil
                daytimeStayStart = nil
                daytimeStayAnchor = nil
            } else if stationarySince == nil {
                stationarySince = now
            }
        } else {
            stationarySince = now
        }
        latestFix = location
        learnAnchorsIfApplicable(location: location, now: now)
        evaluateAndPublishIfNeeded(now: now)
    }

    public func recordManualOverride(durationSeconds: TimeInterval = 2 * 3600, now: Date = Date()) {
        let until = now.addingTimeInterval(durationSeconds)
        manualOverrideUntil = until
        UserDefaults.standard.set(until.timeIntervalSince1970, forKey: Keys.manualOverrideUntil)
        pendingCandidate = nil
        pendingCandidateSince = nil
    }

    public func clearManualOverride() {
        manualOverrideUntil = nil
        UserDefaults.standard.removeObject(forKey: Keys.manualOverrideUntil)
        lastPublishedSignature = nil
        evaluateAndPublishIfNeeded(now: Date(), bypassDebounce: true)
    }

    public func syncCurrentServerStatus(_ status: PartnerStatusDTO?) {
        if let status {
            lastPublishedSignature = "\(status.preset.rawValue)|\(status.customText ?? "")"
        } else {
            lastPublishedSignature = nil
        }
    }

    // MARK: - 1-Tap Anchor Management (Home / Work / School)

    public func pinCurrentLocationAsHome(_ location: CLLocation, now: Date = Date()) {
        let anchor = LearnedPlaceAnchor(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            radiusMeters: 180,
            visitDays: [Self.dayKey(now)],
            isConfirmed: true,
            updatedAt: now
        )
        learnedHome = anchor
        Self.encodeAnchor(anchor, forKey: Keys.learnedHome)
        evaluateAndPublishIfNeeded(now: now, bypassDebounce: true)
    }

    public func pinCurrentLocationAsWork(_ location: CLLocation, now: Date = Date()) {
        let anchor = LearnedPlaceAnchor(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            radiusMeters: 200,
            visitDays: [Self.dayKey(now)],
            isConfirmed: true,
            updatedAt: now
        )
        learnedWork = anchor
        Self.encodeAnchor(anchor, forKey: Keys.learnedWork)
        evaluateAndPublishIfNeeded(now: now, bypassDebounce: true)
    }

    public func pinCurrentLocationAsSchool(_ location: CLLocation, now: Date = Date()) {
        let anchor = LearnedPlaceAnchor(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            radiusMeters: 220,
            visitDays: [Self.dayKey(now)],
            isConfirmed: true,
            updatedAt: now
        )
        learnedSchool = anchor
        Self.encodeAnchor(anchor, forKey: Keys.learnedSchool)
        evaluateAndPublishIfNeeded(now: now, bypassDebounce: true)
    }

    public func resetLearnedPlaces() {
        learnedHome = nil
        learnedWork = nil
        learnedSchool = nil
        UserDefaults.standard.removeObject(forKey: Keys.learnedHome)
        UserDefaults.standard.removeObject(forKey: Keys.learnedWork)
        UserDefaults.standard.removeObject(forKey: Keys.learnedSchool)
    }

    // MARK: - Resolved Place Anchors (Explicit SavedPlaces > Confirmed/Learned Anchors)

    public var resolvedHomeAnchor: (location: CLLocation, radius: Double, sourceLabel: String)? {
        if let place = savedPlaces.first(where: { Self.matchesKeywords($0.name, ["nhà", "nha", "home", "phòng trọ", "phong tro", "ký túc", "ky tuc", "ktx"]) }) {
            return (CLLocation(latitude: place.latitude, longitude: place.longitude), max(place.radiusMeters, 150), "Từ Địa điểm quen thuộc")
        }
        if let h = learnedHome, h.isConfirmed || h.visitDays.count >= 2 {
            return (h.location, h.radiusMeters, h.isConfirmed ? "Đã ghim nhanh" : "Tự nhận diện qua \(h.visitDays.count) đêm")
        }
        return nil
    }

    public var resolvedWorkAnchor: (location: CLLocation, radius: Double, sourceLabel: String)? {
        if let place = savedPlaces.first(where: { Self.matchesKeywords($0.name, ["công ty", "cong ty", "văn phòng", "van phong", "chỗ làm", "cho lam", "cơ quan", "co quan", "work", "office"]) }) {
            return (CLLocation(latitude: place.latitude, longitude: place.longitude), max(place.radiusMeters, 180), "Từ Địa điểm quen thuộc")
        }
        if let w = learnedWork, w.isConfirmed || w.visitDays.count >= 2 {
            return (w.location, w.radiusMeters, w.isConfirmed ? "Đã ghim nhanh" : "Tự nhận diện qua \(w.visitDays.count) ngày")
        }
        return nil
    }

    public var resolvedSchoolAnchor: (location: CLLocation, radius: Double, sourceLabel: String)? {
        if let place = savedPlaces.first(where: { Self.matchesKeywords($0.name, ["trường", "truong", "đại học", "dai hoc", "lớp", "lop", "học", "thư viện", "thu vien", "school", "campus", "university"]) }) {
            return (CLLocation(latitude: place.latitude, longitude: place.longitude), max(place.radiusMeters, 200), "Từ Địa điểm quen thuộc")
        }
        if let s = learnedSchool, s.isConfirmed || s.visitDays.count >= 2 {
            return (s.location, s.radiusMeters, s.isConfirmed ? "Đã ghim nhanh" : "Tự nhận diện qua \(s.visitDays.count) ngày")
        }
        return nil
    }

    // MARK: - Core Auto-Learning (Home by Night, Work/School by Daytime Stay)

    private func learnAnchorsIfApplicable(location: CLLocation, now: Date) {
        let cal = Self.vnCalendar
        let hour = cal.component(.hour, from: now)
        let weekday = cal.component(.weekday, from: now) // 1 = Sun, 2..7 = Mon..Sat
        let todayKey = Self.dayKey(now)

        // 1. Auto-learn Home during overnight stationary hours (23:00..05:30)
        let isOvernight = (hour >= 23 || hour < 6)
        if isOvernight && isStationaryMotion && location.speed < 1.5 {
            if var existing = learnedHome {
                if !existing.isConfirmed {
                    let dist = location.distance(from: existing.location)
                    if dist <= 180 {
                        if !existing.visitDays.contains(todayKey) {
                            existing.visitDays.append(todayKey)
                            existing.visitDays = Array(existing.visitDays.suffix(14))
                        }
                        // Smooth centroid
                        existing.latitude = (existing.latitude * 0.8) + (location.coordinate.latitude * 0.2)
                        existing.longitude = (existing.longitude * 0.8) + (location.coordinate.longitude * 0.2)
                        existing.updatedAt = now
                        learnedHome = existing
                        Self.encodeAnchor(existing, forKey: Keys.learnedHome)
                    } else if existing.visitDays.count < 2 {
                        let fresh = LearnedPlaceAnchor(
                            latitude: location.coordinate.latitude,
                            longitude: location.coordinate.longitude,
                            radiusMeters: 180,
                            visitDays: [todayKey],
                            isConfirmed: false,
                            updatedAt: now
                        )
                        learnedHome = fresh
                        Self.encodeAnchor(fresh, forKey: Keys.learnedHome)
                    }
                }
            } else {
                let fresh = LearnedPlaceAnchor(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    radiusMeters: 180,
                    visitDays: [todayKey],
                    isConfirmed: false,
                    updatedAt: now
                )
                learnedHome = fresh
                Self.encodeAnchor(fresh, forKey: Keys.learnedHome)
            }
            return
        }

        // 2. Auto-learn Work/School during daytime stationary stays (>= 45 min, > 350m away from Home)
        let isDaytimeWorkWindow = (weekday >= 2 && weekday <= 7) && (hour >= 8 && hour <= 17)
        guard isDaytimeWorkWindow && isStationaryMotion && location.speed < 1.5 else {
            return
        }
        if let home = resolvedHomeAnchor, location.distance(from: home.location) < 350 {
            return
        }

        if let anchor = daytimeStayAnchor, let start = daytimeStayStart {
            if location.distance(from: anchor) <= 180 {
                if now.timeIntervalSince(start) >= 45 * 60 {
                    recordDaytimePlaceVisit(at: location, todayKey: todayKey, now: now)
                }
            } else {
                daytimeStayAnchor = location
                daytimeStayStart = now
            }
        } else {
            daytimeStayAnchor = location
            daytimeStayStart = now
        }
    }

    private func recordDaytimePlaceVisit(at location: CLLocation, todayKey: String, now: Date) {
        switch daytimeRole {
        case .work:
            if var existing = learnedWork {
                if !existing.isConfirmed && location.distance(from: existing.location) <= 200 {
                    if !existing.visitDays.contains(todayKey) {
                        existing.visitDays.append(todayKey)
                        existing.visitDays = Array(existing.visitDays.suffix(14))
                    }
                    existing.latitude = (existing.latitude * 0.8) + (location.coordinate.latitude * 0.2)
                    existing.longitude = (existing.longitude * 0.8) + (location.coordinate.longitude * 0.2)
                    existing.updatedAt = now
                    learnedWork = existing
                    Self.encodeAnchor(existing, forKey: Keys.learnedWork)
                }
            } else {
                let fresh = LearnedPlaceAnchor(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    radiusMeters: 200,
                    visitDays: [todayKey],
                    isConfirmed: false,
                    updatedAt: now
                )
                learnedWork = fresh
                Self.encodeAnchor(fresh, forKey: Keys.learnedWork)
            }
        case .study:
            if var existing = learnedSchool {
                if !existing.isConfirmed && location.distance(from: existing.location) <= 220 {
                    if !existing.visitDays.contains(todayKey) {
                        existing.visitDays.append(todayKey)
                        existing.visitDays = Array(existing.visitDays.suffix(14))
                    }
                    existing.latitude = (existing.latitude * 0.8) + (location.coordinate.latitude * 0.2)
                    existing.longitude = (existing.longitude * 0.8) + (location.coordinate.longitude * 0.2)
                    existing.updatedAt = now
                    learnedSchool = existing
                    Self.encodeAnchor(existing, forKey: Keys.learnedSchool)
                }
            } else {
                let fresh = LearnedPlaceAnchor(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude,
                    radiusMeters: 220,
                    visitDays: [todayKey],
                    isConfirmed: false,
                    updatedAt: now
                )
                learnedSchool = fresh
                Self.encodeAnchor(fresh, forKey: Keys.learnedSchool)
            }
        }
    }

    // MARK: - Core Classification & Debounced Publish

    public func evaluateCandidate(now: Date = Date()) -> AutoDetectedStatus? {
        // 1. Active Phone Call -> Đang bận
        if isOnPhoneCall {
            return AutoDetectedStatus(preset: .busy, customText: nil, reasonVi: "Đang có cuộc gọi")
        }

        // 2. Commuting / Moving -> Đang về / Đang đi làm / Đang đi học / Đang đi
        if let fix = latestFix {
            let speedMoving = fix.speed >= 2.5 // >= 9 km/h
            let distanceMoved: Double = {
                guard let prev = previousFix, fix.timestamp.timeIntervalSince(prev.timestamp) <= 180 else { return 0 }
                return fix.distance(from: prev)
            }()
            let isCommuting = isVehicleMotion || speedMoving || (isWalkingMotion && distanceMoved >= 160)

            if isCommuting {
                if let prev = previousFix {
                    if let home = resolvedHomeAnchor {
                        let dNow = fix.distance(from: home.location)
                        let dPrev = prev.distance(from: home.location)
                        if dNow > home.radius && (dPrev - dNow) >= 80 {
                            return AutoDetectedStatus(preset: .headingHome, customText: nil, reasonVi: "Đang di chuyển về Nhà")
                        }
                    }
                    if let work = resolvedWorkAnchor {
                        let dNow = fix.distance(from: work.location)
                        let dPrev = prev.distance(from: work.location)
                        if dNow > work.radius && (dPrev - dNow) >= 80 {
                            return AutoDetectedStatus(preset: .custom, customText: "Đang đi làm", reasonVi: "Đang di chuyển đến Chỗ làm")
                        }
                    }
                    if let school = resolvedSchoolAnchor {
                        let dNow = fix.distance(from: school.location)
                        let dPrev = prev.distance(from: school.location)
                        if dNow > school.radius && (dPrev - dNow) >= 80 {
                            return AutoDetectedStatus(preset: .custom, customText: "Đang đi học", reasonVi: "Đang di chuyển đến Chỗ học")
                        }
                    }
                }
                return AutoDetectedStatus(preset: .custom, customText: "Đang đi", reasonVi: "Đang di chuyển ngoài đường")
            }
        }

        // 3. Sleeping: phone locked & unused for a long time + stationary
        let cal = Self.vnCalendar
        let hour = cal.component(.hour, from: now)
        let isNightHours = (hour >= 22 || hour < 7)
        if let lockedAt = screenLockedAt, isStationaryMotion {
            let unusedSeconds = now.timeIntervalSince(lockedAt)
            let nightThreshold = TimeInterval(inactivitySleepMinutes * 60)
            let napThreshold = TimeInterval(max(inactivitySleepMinutes * 2, 90) * 60)
            UIDevice.current.isBatteryMonitoringEnabled = true
            let isCharging = (UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full)
            let isAtHome: Bool = {
                guard let fix = latestFix, let home = resolvedHomeAnchor else { return false }
                return fix.distance(from: home.location) <= home.radius
            }()

            if isNightHours && unusedSeconds >= nightThreshold {
                return AutoDetectedStatus(preset: .sleeping, customText: nil, reasonVi: "Không dùng điện thoại hơn \(inactivitySleepMinutes) phút vào ban đêm")
            }
            if !isNightHours && (isAtHome || isCharging) && unusedSeconds >= napThreshold {
                return AutoDetectedStatus(preset: .sleeping, customText: nil, reasonVi: "Không dùng điện thoại trong thời gian dài")
            }
        }

        // 4. Active calendar event right now -> Đang bận
        let hasOngoingEvent = upcomingCalendarEvents.contains { ev in
            guard ev.eventKind != "anniversary" else { return false }
            let end = ev.startsAt.addingTimeInterval(60 * 60)
            return now >= ev.startsAt && now <= end
        }
        if hasOngoingEvent {
            return AutoDetectedStatus(preset: .busy, customText: nil, reasonVi: "Đang trong giờ sự kiện lịch chung")
        }

        // 5. At School / At Work geofence -> Đang học / Đang làm
        if let fix = latestFix {
            if let school = resolvedSchoolAnchor, fix.distance(from: school.location) <= school.radius {
                return AutoDetectedStatus(preset: .studying, customText: nil, reasonVi: "Đang ở khu vực Chỗ học")
            }
            if let work = resolvedWorkAnchor, fix.distance(from: work.location) <= work.radius {
                return AutoDetectedStatus(preset: .custom, customText: "Đang làm", reasonVi: "Đang ở khu vực Chỗ làm")
            }
        }

        // 6. Using phone continuously for a long stretch -> Đang rảnh
        if let unlockedAt = screenUnlockedAt, screenLockedAt == nil {
            let activeSeconds = now.timeIntervalSince(unlockedAt)
            let freeThreshold = TimeInterval(activeUsageFreeMinutes * 60)
            if activeSeconds >= freeThreshold {
                return AutoDetectedStatus(preset: .free, customText: nil, reasonVi: "Đang dùng điện thoại liên tục")
            }
        }

        // 7. At Home during daytime (not sleeping) -> Đang rảnh
        if !isNightHours, let fix = latestFix, let home = resolvedHomeAnchor, fix.distance(from: home.location) <= home.radius {
            return AutoDetectedStatus(preset: .free, customText: nil, reasonVi: "Đang ở Nhà")
        }

        return nil
    }

    public func evaluateAndPublishIfNeeded(now: Date = Date(), bypassDebounce: Bool = false) {
        guard isEnabled else { return }
        if let until = manualOverrideUntil {
            if now < until {
                return
            } else {
                manualOverrideUntil = nil
                UserDefaults.standard.removeObject(forKey: Keys.manualOverrideUntil)
            }
        }

        guard let candidate = evaluateCandidate(now: now) else { return }
        lastDetectedStatus = candidate

        let sig = "\(candidate.preset.rawValue)|\(candidate.customText ?? "")"
        guard sig != lastPublishedSignature else {
            pendingCandidate = nil
            pendingCandidateSince = nil
            return
        }

        // Fast-path for phone calls or explicit bypass; otherwise debounce 45s to avoid flicker
        let requiredStability: TimeInterval = (bypassDebounce || isOnPhoneCall) ? 0 : 45
        if requiredStability > 0 {
            if pendingCandidate?.preset != candidate.preset || pendingCandidate?.customText != candidate.customText {
                pendingCandidate = candidate
                pendingCandidateSince = now
                return
            }
            if let since = pendingCandidateSince, now.timeIntervalSince(since) < requiredStability {
                return
            }
        }

        pendingCandidate = nil
        pendingCandidateSince = nil
        lastPublishedSignature = sig
        Task {
            await onPublishAutoStatus?(candidate)
        }
    }

    // MARK: - CoreMotion & Screen Lock/Unlock Observers

    private func registerScreenAndLifecycleObservers() {
        let nc = NotificationCenter.default

        let lockToken = nc.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.screenLockedAt = Date()
                self.screenUnlockedAt = nil
            }
        }

        let unlockToken = nc.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasSleeping = (self.lastDetectedStatus?.preset == .sleeping)
                self.screenLockedAt = nil
                self.screenUnlockedAt = Date()
                if wasSleeping {
                    // Immediate wake-up transition when unlocking phone after sleep
                    self.evaluateAndPublishIfNeeded(now: Date(), bypassDebounce: true)
                }
            }
        }

        let activeToken = nc.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.screenLockedAt = nil
                if self.screenUnlockedAt == nil {
                    self.screenUnlockedAt = Date()
                }
                self.evaluateAndPublishIfNeeded(now: Date())
            }
        }

        notificationTokens = [lockToken, unlockToken, activeToken]
    }

    private func startCoreMotionIfAvailable() {
        guard CMMotionActivityManager.isActivityAvailable() else {
            motionSummary = "Không hỗ trợ cảm biến"
            return
        }
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isStationaryMotion = activity.stationary
                self.isVehicleMotion = activity.automotive || activity.cycling
                self.isWalkingMotion = activity.walking || activity.running
                if activity.automotive {
                    self.motionSummary = "Đang đi xe"
                } else if activity.cycling {
                    self.motionSummary = "Đang đạp xe"
                } else if activity.walking || activity.running {
                    self.motionSummary = "Đang đi bộ"
                } else if activity.stationary {
                    self.motionSummary = "Đang đứng yên"
                }
                self.evaluateAndPublishIfNeeded(now: Date())
            }
        }
    }

    // MARK: - Helpers

    private static var vnCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return cal
    }

    private static func dayKey(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = vnCalendar
        fmt.timeZone = vnCalendar.timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    private static func matchesKeywords(_ text: String, _ keywords: [String]) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return keywords.contains { lower.contains($0) }
    }

    private static func encodeAnchor(_ anchor: LearnedPlaceAnchor, forKey key: String) {
        if let data = try? JSONEncoder().encode(anchor) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func decodeAnchor(forKey key: String) -> LearnedPlaceAnchor? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LearnedPlaceAnchor.self, from: data)
    }
}

extension AutoStatusService: CXCallObserverDelegate {
    nonisolated public func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        let active = callObserver.calls.contains(where: { !$0.hasEnded })
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isOnPhoneCall = active
            self.evaluateAndPublishIfNeeded(now: Date(), bypassDebounce: true)
        }
    }
}
