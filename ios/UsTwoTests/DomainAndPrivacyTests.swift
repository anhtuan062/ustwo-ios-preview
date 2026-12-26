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
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: false, senderAllowedWidget: true, receiverEnabledWidget: true, isRecalled: false, isOneTime: false
        ))
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: false, receiverEnabledWidget: true, isRecalled: false, isOneTime: false
        ))
        XCTAssertFalse(WidgetSnapshot.canDisplayMomentOnWidget(
            isMomentNotChatOnly: true, senderAllowedWidget: true, receiverEnabledWidget: false, isRecalled: false, isOneTime: false
        ))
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

    // AC08 / B06: Strict deep link parsing covers letter, daily-question, pet, moment & rejects invalid
    func testDeepLinkParserValidation() {
        let id = UUID()
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://moment/\(id.uuidString)")!), .moment(id: id))
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://letter/\(id.uuidString)")!), .letter(id: id))
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://daily-question")!), .dailyQuestion)
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://pet")!), .pet)
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://moment/not-a-uuid")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "https://evil.example/moment/\(id.uuidString)")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://unknown-route")!))
    }

    // B02: DuoSessionItem.isReadyToCompose strictly requires TWO distinct authors and TWO media IDs
    func testDuoSessionRejectsSameAuthorAndIncompleteSeats() {
        let userA = UUID()
        let userB = UUID()
        let exp = Date().addingTimeInterval(1800)

        let sameAuthor = DuoSessionItem(
            id: UUID(), initiatorId: userA, promptText: "Test", status: "completed",
            seat1AuthorId: userA, seat1MediaId: UUID(),
            seat2AuthorId: userA, seat2MediaId: UUID(),
            expiresAt: exp
        )
        XCTAssertFalse(sameAuthor.isReadyToCompose, "B02: same author must NEVER be allowed to compose both halves")

        let waitingPartner = DuoSessionItem(
            id: UUID(), initiatorId: userA, promptText: "Test", status: "waiting_partner",
            seat1AuthorId: userA, seat1MediaId: UUID(),
            seat2AuthorId: nil, seat2MediaId: nil,
            expiresAt: exp
        )
        XCTAssertFalse(waitingPartner.isReadyToCompose)

        let validTwoRoles = DuoSessionItem(
            id: UUID(), initiatorId: userA, promptText: "Test", status: "completed",
            seat1AuthorId: userA, seat1MediaId: UUID(),
            seat2AuthorId: userB, seat2MediaId: UUID(),
            expiresAt: exp
        )
        XCTAssertTrue(validTwoRoles.isReadyToCompose)
    }

    // AC09 / AC11 / B03: Adaptive GPS cadence, fuzzing, canonical staleness & direct-directions guard
    @MainActor
    func testLocationAdaptiveCadenceFuzzingAndCanonicalFreshnessGuard() {
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .live, speedMps: 10, batteryPercent: 8, isLowPowerMode: false), 60)
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .live, speedMps: 10, batteryPercent: 80, isLowPowerMode: false), 5)
        XCTAssertEqual(LocationPrivacyService.recommendedIntervalSeconds(mode: .private, speedMps: 10, batteryPercent: 80, isLowPowerMode: false), .infinity)

        let fuzzed = LocationPrivacyService.fuzzCoordinate(lat: 10.776912, lng: 106.700981)
        XCTAssertEqual(fuzzed.lat, 10.775, accuracy: 0.0001)
        XCTAssertEqual(fuzzed.lng, 106.700, accuracy: 0.0001)

        let now = Date()
        let own = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009), altitude: 0, horizontalAccuracy: 15, verticalAccuracy: 15, timestamp: now)

        let stalePartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .smart, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-3600), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: nil
        )
        XCTAssertNil(LocationPrivacyService.safeDistanceMeters(ownLocation: own, partner: stalePartner, now: now))
        XCTAssertFalse(LocationPrivacyService.canOpenDirectDirections(partner: stalePartner, now: now))

        let expiredLivePartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .live, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-60), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: now.addingTimeInterval(-10)
        )
        XCTAssertFalse(LocationPrivacyService.isPartnerFixAuthorized(expiredLivePartner, now: now))
        XCTAssertFalse(LocationPrivacyService.canOpenDirectDirections(partner: expiredLivePartner, now: now))

        let freshPartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .smart, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-120), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: nil
        )
        let dist = LocationPrivacyService.safeDistanceMeters(ownLocation: own, partner: freshPartner, now: now)
        XCTAssertNotNil(dist)
        XCTAssertGreaterThan(dist ?? 0, 100)
        XCTAssertTrue(LocationPrivacyService.canOpenDirectDirections(partner: freshPartner, now: now))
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
