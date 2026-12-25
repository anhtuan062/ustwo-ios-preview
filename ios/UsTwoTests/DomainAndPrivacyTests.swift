import CoreLocation
import XCTest
@testable import UsTwo

final class DomainAndPrivacyTests: XCTestCase {

    // AC16: Love day counter (start date = Day 1), timezone transitions, and Feb 29 leap-year rule
    func testCoupleCalendarDayCountAndLeapYearAnniversary() throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let start = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 9)))
        let sameDayEvening = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 23)))
        let nextDay = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2024, month: 3, day: 1, hour: 1)))

        XCTAssertEqual(CoupleCalendarMath.loveDayCount(startDate: start, now: sameDayEvening, timeZoneIdentifier: "Asia/Ho_Chi_Minh"), 1)
        XCTAssertEqual(CoupleCalendarMath.loveDayCount(startDate: start, now: nextDay, timeZoneIdentifier: "Asia/Ho_Chi_Minh"), 2)

        // Non-leap year 2025: Feb 29 anniversary observed on Feb 28, 2025
        let jan2025 = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2025, month: 1, day: 10)))
        let anniv2025 = try XCTUnwrap(CoupleCalendarMath.nextAnniversary(from: start, now: jan2025, timeZoneIdentifier: "Asia/Ho_Chi_Minh"))
        let comps = utcCal.dateComponents([.year, .month, .day], from: anniv2025)
        XCTAssertEqual(comps.year, 2025)
        XCTAssertEqual(comps.month, 2)
        XCTAssertEqual(comps.day, 28)
    }

    // AC05 / AC06: Two-gate widget privacy rule (chat-only photos NEVER enter widget)
    func testWidgetPrivacyGateBlocksChatOnlyAndRecalledAndDisabled() {
        XCTAssertTrue(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: true, receiverEnabledWidget: true, isRecalled: false, isOneTime: false
        ))
        // AC06: chat-only photo even when receiver enabled widget
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: false, senderAllowedWidget: true, receiverEnabledWidget: true, isRecalled: false, isOneTime: false
        ))
        // Sender did not allow widget
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: false, receiverEnabledWidget: true, isRecalled: false, isOneTime: false
        ))
        // Receiver disabled widget
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: true, receiverEnabledWidget: false, isRecalled: false, isOneTime: false
        ))
        // Recalled moment (AC08)
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: true, receiverEnabledWidget: true, isRecalled: true, isOneTime: false
        ))
    }

    // AC08: Widget snapshot expiry and wipe on logout/recall
    func testWidgetSnapshotStoreExpiryAndWipe() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ustwo-test-\(UUID().uuidString)")
        let store = WidgetSnapshotStore(appGroupIdentifier: nil, fallbackDirectory: tempDir)
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let snap = WidgetSnapshot(
            pairVersion: 1,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(3600),
            momentId: UUID(),
            momentCaption: "Chiều nay",
            isDiscreetMode: false
        )
        try store.save(snapshot: snap)
        XCTAssertNotNil(store.load(now: now.addingTimeInterval(60)))
        XCTAssertNil(store.load(now: now.addingTimeInterval(3601)))

        store.wipeAll()
        XCTAssertNil(store.load(now: now))
    }

    // AC08: Strict deep link parsing rejects malformed or unknown routes
    func testDeepLinkParserValidation() {
        let id = UUID()
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://moment/\(id.uuidString)")!), .moment(id: id))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://moment/not-a-uuid")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "https://evil.example/moment/\(id.uuidString)")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://unknown-route")!))
    }

    // AC09 / AC11: Adaptive GPS cadence, battery thresholds (<20%, <10%), approximate fuzzing & staleness distance guard
    @MainActor
    func testLocationAdaptiveCadenceFuzzingAndStalenessGuard() {
        // Battery < 10% throttles live mode aggressively
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .live, speedMps: 10, batteryPercent: 8, isLowPowerMode: false), 60)
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .live, speedMps: 10, batteryPercent: 80, isLowPowerMode: false), 5)
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .private, speedMps: 10, batteryPercent: 80, isLowPowerMode: false), .infinity)

        // Approximate fuzzing snaps coordinates onto ~500m grid
        let fuzzed = LocationPrivacyService.fuzzCoordinate(lat: 10.776912, lng: 106.700981)
        XCTAssertEqual(fuzzed.lat, 10.775, accuracy: 0.0001)
        XCTAssertEqual(fuzzed.lng, 106.700, accuracy: 0.0001)

        // Stale partner fix (>30 min old) MUST return nil distance (no fake distance, AC11)
        let now = Date()
        let own = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009), altitude: 0, horizontalAccuracy: 15, verticalAccuracy: 15, timestamp: now)
        let stalePartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .smart, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-3600), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: nil
        )
        XCTAssertNil(LocationPrivacyService.safeDistanceMeters(ownLocation: own, partner: stalePartner, now: now))

        // Fresh accurate fixes produce valid distance
        let freshPartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .smart, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-120), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: nil
        )
        let dist = LocationPrivacyService.safeDistanceMeters(ownLocation: own, partner: freshPartner, now: now)
        XCTAssertNotNil(dist)
        XCTAssertGreaterThan(dist ?? 0, 100)
    }

    // AC08: AppLock defers deep link until unlock completes
    @MainActor
    func testAppLockDefersDeepLinkUntilUnlocked() {
        let store = InMemorySecureStore()
        try? store.setString("true", forKey: KeychainStore.Key.appLockEnabled)
        let lockManager = AppLockManager(store: store)
        XCTAssertFalse(lockManager.isUnlocked)

        let link = UsTwoDeepLink.moment(id: UUID())
        lockManager.enqueueDeepLink(link)
        XCTAssertNil(lockManager.consumePendingDeepLinkIfUnlocked())

        lockManager.setLockEnabled(false)
        XCTAssertEqual(lockManager.consumePendingDeepLinkIfUnlocked(), link)
    }
}
