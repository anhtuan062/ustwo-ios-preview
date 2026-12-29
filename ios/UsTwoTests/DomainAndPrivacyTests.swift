import AVFoundation
import CoreLocation
import XCTest
@testable import UsTwo

final class DomainAndPrivacyTests: XCTestCase {

    func testSavedPlaceMatcherUsesFreshPreciseHighConfidenceFix() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let place = SavedPlaceItem(
            id: UUID(), name: "Nhà", latitude: 21.0, longitude: 105.0,
            radiusMeters: 150, notifyOnArrive: false, notifyOnDepart: false,
            arriveNote: nil, departNote: nil
        )

        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 20,
            measuredAt: now, precisionLevel: .precise, now: now, places: [place]
        ), "Nhà")

        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 20,
            measuredAt: now, precisionLevel: .approximate, now: now, places: [place]
        ))
        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: nil,
            measuredAt: now, precisionLevel: .precise, now: now, places: [place]
        ))
        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 301,
            measuredAt: now, precisionLevel: .precise, now: now, places: [place]
        ))
        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 20,
            measuredAt: now.addingTimeInterval(-30 * 60 - 1), precisionLevel: .precise,
            now: now, places: [place]
        ))
    }

    func testSavedPlaceMatcherRequiresEntireAccuracyCircleInsideRadius() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let place = SavedPlaceItem(
            id: UUID(), name: "Thư viện", latitude: 21.0, longitude: 105.0,
            radiusMeters: 100, notifyOnArrive: false, notifyOnDepart: false,
            arriveNote: nil, departNote: nil
        )
        let latitudeAbout65MetersAway = 21.0 + 65.0 / 111_000.0
        let latitudeAbout75MetersAway = 21.0 + 75.0 / 111_000.0

        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: latitudeAbout65MetersAway, longitude: 105.0, accuracyMeters: 30,
            measuredAt: now, precisionLevel: .precise, now: now, places: [place]
        ), "Thư viện")
        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: latitudeAbout75MetersAway, longitude: 105.0, accuracyMeters: 30,
            measuredAt: now, precisionLevel: .precise, now: now, places: [place]
        ))
    }

    func testSavedPlaceMatcherChoosesNearestThenNarrowerOverlappingPlace() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func place(_ name: String, latitudeOffsetMeters: Double, radius: Double, id: String) -> SavedPlaceItem {
            SavedPlaceItem(
                id: UUID(uuidString: id)!, name: name,
                latitude: 21.0 + latitudeOffsetMeters / 111_000.0, longitude: 105.0,
                radiusMeters: radius, notifyOnArrive: false, notifyOnDepart: false,
                arriveNote: nil, departNote: nil
            )
        }

        let fartherButWide = place("Nhà", latitudeOffsetMeters: 35, radius: 200, id: "00000000-0000-0000-0000-000000000003")
        let nearer = place("Quán cà phê", latitudeOffsetMeters: 10, radius: 120, id: "00000000-0000-0000-0000-000000000002")
        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 5,
            measuredAt: now, precisionLevel: .precise, now: now, places: [fartherButWide, nearer]
        ), "Quán cà phê")

        let widerTie = place("Nhà", latitudeOffsetMeters: 0, radius: 150, id: "00000000-0000-0000-0000-000000000001")
        let narrowerTie = place("Công ty", latitudeOffsetMeters: 0, radius: 100, id: "00000000-0000-0000-0000-000000000002")
        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 5,
            measuredAt: now, precisionLevel: .precise, now: now, places: [widerTie, narrowerTie]
        ), "Công ty")

        let tiedFirst = place("Nhà An", latitudeOffsetMeters: 0, radius: 100, id: "00000000-0000-0000-0000-000000000001")
        let tiedSecond = place("Nhà Bình", latitudeOffsetMeters: 0, radius: 100, id: "00000000-0000-0000-0000-000000000002")
        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 5,
            measuredAt: now, precisionLevel: .precise, now: now, places: [tiedSecond, tiedFirst]
        ), "Nhà An")
    }

    func testSavedPlaceMatcherDoesNotMatchAgainstAnotherOwnerList() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let anHome = SavedPlaceItem(
            id: UUID(), name: "Nhà", latitude: 21.0, longitude: 105.0,
            radiusMeters: 150, notifyOnArrive: false, notifyOnDepart: false,
            arriveNote: nil, departNote: nil
        )
        let binhHome = SavedPlaceItem(
            id: UUID(), name: "Nhà", latitude: 22.0, longitude: 106.0,
            radiusMeters: 150, notifyOnArrive: false, notifyOnDepart: false,
            arriveNote: nil, departNote: nil
        )

        XCTAssertEqual(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 10,
            measuredAt: now, precisionLevel: .precise, now: now, places: [anHome]
        ), "Nhà")
        XCTAssertNil(SavedPlaceMatcher.match(
            latitude: 21.0, longitude: 105.0, accuracyMeters: 10,
            measuredAt: now, precisionLevel: .precise, now: now, places: [binhHome]
        ))
    }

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

        let futureStart = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2027, month: 4, day: 1, hour: 9)))
        let beforeFutureStart = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 1, day: 10)))
        let firstAnniversary = try XCTUnwrap(CoupleCalendarMath.nextAnniversary(
            from: futureStart,
            now: beforeFutureStart,
            timeZoneIdentifier: "Asia/Ho_Chi_Minh"
        ))
        XCTAssertTrue(utcCal.isDate(firstAnniversary, inSameDayAs: futureStart))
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
            placeLabel: nil, measuredAt: now.addingTimeInterval(-3600), receivedAt: now, expiresAt: now.addingTimeInterval(-600), liveExpiresAt: nil
        )
        XCTAssertTrue(LocationPrivacyService.isPartnerFixAuthorized(stalePartner, now: now))
        XCTAssertFalse(LocationPrivacyService.isPartnerFixFresh(stalePartner, now: now))
        XCTAssertNil(LocationPrivacyService.safeDistanceMeters(ownLocation: own, partner: stalePartner, now: now))
        XCTAssertFalse(LocationPrivacyService.canOpenDirectDirections(partner: stalePartner, now: now))

        let privatePartner = PartnerLocationDTO(
            shared: true, hasFix: true, mode: .private, precisionLevel: .precise,
            latitude: 10.7800, longitude: 106.7050, accuracyMeters: 20, speedMps: nil, headingDeg: nil,
            placeLabel: nil, measuredAt: now.addingTimeInterval(-60), receivedAt: now, expiresAt: now.addingTimeInterval(600), liveExpiresAt: nil
        )
        XCTAssertFalse(LocationPrivacyService.isPartnerFixAuthorized(privatePartner, now: now))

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

    @MainActor
    func testLocationPublishTimestampRequiresCurrentServerAcknowledgementAndScope() {
        func shouldRecord(
            accepted: Bool = true,
            cancelled: Bool = false,
            coupleMatches: Bool = true,
            ownerMatches: Bool = true,
            versionMatches: Bool = true,
            sharingActive: Bool = true
        ) -> Bool {
            LocationPrivacyService.shouldRecordSuccessfulPublish(
                accepted: accepted,
                isCancelled: cancelled,
                activeCoupleMatches: coupleMatches,
                activeOwnerMatches: ownerMatches,
                grantVersionMatches: versionMatches,
                sharingIsActive: sharingActive
            )
        }

        XCTAssertTrue(shouldRecord())
        XCTAssertFalse(shouldRecord(accepted: false), "A rejected publish must not advance the successful timestamp")
        XCTAssertFalse(shouldRecord(cancelled: true), "An old cancelled task must not update the current session")
        XCTAssertFalse(shouldRecord(coupleMatches: false), "A different couple scope must not accept the old acknowledgement")
        XCTAssertFalse(shouldRecord(ownerMatches: false), "A different account scope must not accept the old acknowledgement")
        XCTAssertFalse(shouldRecord(versionMatches: false), "A revoked grant version must not accept the old acknowledgement")
        XCTAssertFalse(shouldRecord(sharingActive: false), "A private sharing mode must not record a publish success")
    }

    @MainActor
    func testMapAlwaysPermissionBannerOnlyAppearsForWhenInUseWithoutPendingRevocation() {
        XCTAssertTrue(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .authorizedWhenInUse, pendingStopSync: false))
        XCTAssertFalse(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .authorizedAlways, pendingStopSync: false))
        XCTAssertFalse(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .notDetermined, pendingStopSync: false))
        XCTAssertFalse(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .denied, pendingStopSync: false))
        XCTAssertFalse(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .restricted, pendingStopSync: false))
        XCTAssertFalse(MapTabView.shouldDisplayAlwaysPermissionBanner(for: .authorizedWhenInUse, pendingStopSync: true))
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

    // V6-02 / V6-04: Continuous 1.0s >=60% visibility gate (cancels at 0.9s on sheet/lock/background/switch/low-visibility)
    func testV6MomentVisibilityGateQualificationAndCancellation() {
        var gate = MomentVisibilityGate(requiredSeconds: 1.0)
        let momA = UUID()
        let momB = UUID()
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        // Thumbnail / non-primary never qualifies
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: false, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 1.0, now: t0))
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: false, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 1.0, now: t0.addingTimeInterval(2.0)))

        // A thumbnail is not proof the full hero image is rendered. The timer must restart when it fails to load.
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: false, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 1.0, now: t0))
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(0.9)))
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(1.8)))
        XCTAssertEqual(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(1.9)), momA)
        gate.reset()

        // Start primary display at t0 -> at +0.9s NOT yet seen
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0))
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(0.9)))

        // Sheet opens at 0.95s -> resets timer!
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: true, visibleFraction: 0.85, now: t0.addingTimeInterval(0.95)))
        // Sheet closes at 1.0s -> must re-measure full 1.0s from 1.0s, NOT qualify at 1.5s!
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(1.0)))
        XCTAssertNil(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.85, now: t0.addingTimeInterval(1.9)))
        // Reaches full 1.0s continuous at t = 2.0s -> QUALIFIES!
        XCTAssertEqual(gate.evaluate(momentId: momA, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.60, now: t0.addingTimeInterval(2.0)), momA)

        // Switching to momB resets immediately; <60% visible never qualifies
        XCTAssertNil(gate.evaluate(momentId: momB, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.59, now: t0.addingTimeInterval(3.0)))
        XCTAssertNil(gate.evaluate(momentId: momB, imageLoaded: true, isPrimaryOrFullScreen: true, appActive: true, isUnlocked: true, isObscuredBySheet: false, visibleFraction: 0.59, now: t0.addingTimeInterval(5.0)))
    }

    func testC21VisibilityGateRequiresDecodedFrameThresholdAndQualifiesOnlyOnce() {
        var gate = MomentVisibilityGate(requiredSeconds: 1.0)
        let momentId = UUID()
        let start = Date(timeIntervalSince1970: 1_800_000_000)

        XCTAssertNil(gate.evaluate(
            momentId: momentId, imageLoaded: false, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 1, now: start
        ))
        XCTAssertNil(gate.evaluate(
            momentId: momentId, imageLoaded: true, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 0.59, now: start.addingTimeInterval(1)
        ))
        XCTAssertNil(gate.evaluate(
            momentId: momentId, imageLoaded: true, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 0.60, now: start.addingTimeInterval(2)
        ))
        XCTAssertNil(gate.evaluate(
            momentId: momentId, imageLoaded: true, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 0.60, now: start.addingTimeInterval(2.99)
        ))
        XCTAssertEqual(gate.evaluate(
            momentId: momentId, imageLoaded: true, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 0.60, now: start.addingTimeInterval(3)
        ), momentId)
        XCTAssertNil(gate.evaluate(
            momentId: momentId, imageLoaded: true, isPrimaryOrFullScreen: true,
            appActive: true, isUnlocked: true, isObscuredBySheet: false,
            visibleFraction: 0.60, now: start.addingTimeInterval(4)
        ), "A continuously visible moment must qualify only once per gate run.")
    }

    func testC14BTrimSelectionMovesAndClampsAgainstOriginalDuration() {
        var selection = CameraMediaProcessor.VideoTrimSelection(
            sourceDuration: 120,
            startTime: 45,
            endTime: 60
        )
        XCTAssertEqual(selection.startTime, 45, accuracy: 0.001)
        XCTAssertEqual(selection.endTime, 60, accuracy: 0.001)
        XCTAssertEqual(selection.selectedDuration, 15, accuracy: 0.001)

        selection.move(by: 30)
        XCTAssertEqual(selection.startTime, 75, accuracy: 0.001)
        XCTAssertEqual(selection.endTime, 90, accuracy: 0.001)

        selection.move(by: 100)
        XCTAssertEqual(selection.startTime, 105, accuracy: 0.001)
        XCTAssertEqual(selection.endTime, 120, accuracy: 0.001)

        selection.setEnd(180)
        XCTAssertLessThanOrEqual(selection.endTime, 120)
        XCTAssertLessThanOrEqual(selection.selectedDuration, 15.001)
    }

    func testC14BTrimSelectionSupportsShortRangesWithinShortSource() {
        var selection = CameraMediaProcessor.VideoTrimSelection(sourceDuration: 12)
        XCTAssertEqual(selection.endTime, 12, accuracy: 0.001)

        selection.setStart(3)
        selection.setEnd(8)
        XCTAssertEqual(selection.startTime, 3, accuracy: 0.001)
        XCTAssertEqual(selection.endTime, 8, accuracy: 0.001)
        XCTAssertEqual(selection.selectedDuration, 5, accuracy: 0.001)
    }

    func testChatTrimExportsExact28To40RangeFromTimestamped45SecondFixture() async throws {
        let fixture = try XCTUnwrap(Bundle(for: DomainAndPrivacyTests.self).url(
            forResource: "T10Trim45s",
            withExtension: "mp4"
        ))
        let sourceAsset = AVURLAsset(url: fixture)
        let sourceDurationTime = try await sourceAsset.load(.duration)
        XCTAssertEqual(sourceDurationTime.seconds, 45, accuracy: 0.05)

        var selection = CameraMediaProcessor.VideoTrimSelection(sourceDuration: sourceDurationTime.seconds)
        selection.move(by: 28)
        selection.setEnd(40)
        XCTAssertEqual(selection.startTime, 28, accuracy: 0.001)
        XCTAssertEqual(selection.endTime, 40, accuracy: 0.001)
        XCTAssertEqual(selection.selectedDuration, 12, accuracy: 0.001)

        let range = CMTimeRange(
            start: CMTime(seconds: selection.startTime, preferredTimescale: 600),
            duration: CMTime(seconds: selection.selectedDuration, preferredTimescale: 600)
        )
        let maybeProcessed = await CameraMediaProcessor.processVideo(
            inputURL: fixture,
            selectedTimeRange: range,
            maxDurationSeconds: 15,
            preserveAspectRatio: true
        )
        let processed = try XCTUnwrap(maybeProcessed)
        XCTAssertTrue(CameraMediaProcessor.isMP4VideoData(processed.mp4Data))
        XCTAssertGreaterThan(processed.thumbnailJpegData.count, 0)
        XCTAssertEqual(processed.durationSeconds, 12, accuracy: 0.25)
    }

    // V6-03 / V6-20: MomentSeenStore isolates seen & saved state strictly by (viewerId, coupleId, pairVersion)
    func testV6MomentSeenStoreViewerIsolationAndDurableBookmarks() throws {
        let suiteName = "ustwo.v6.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = MomentSeenStore(defaults: defaults)
        let viewerA = UUID()
        let viewerB = UUID()
        let couple = UUID()
        let m1 = UUID()
        let m2 = UUID()

        XCTAssertTrue(store.markSeen(momentId: m1, viewerId: viewerA, coupleId: couple, pairVersion: 1))
        XCTAssertFalse(store.markSeen(momentId: m1, viewerId: viewerA, coupleId: couple, pairVersion: 1), "Idempotent duplicate seen")

        // Viewer B & new pairVersion 2 must NEVER see Viewer A's seen state!
        XCTAssertEqual(store.seenIds(viewerId: viewerA, coupleId: couple, pairVersion: 1), [m1])
        XCTAssertTrue(store.seenIds(viewerId: viewerB, coupleId: couple, pairVersion: 1).isEmpty)
        XCTAssertTrue(store.seenIds(viewerId: viewerA, coupleId: couple, pairVersion: 2).isEmpty)

        // Bookmarks persist across re-instantiation & stay independent of seen set
        store.setSaved(true, momentId: m2, viewerId: viewerA, coupleId: couple, pairVersion: 1)
        let reloadedStore = MomentSeenStore(defaults: defaults)
        XCTAssertEqual(reloadedStore.savedIds(viewerId: viewerA, coupleId: couple, pairVersion: 1), [m2])
        XCTAssertFalse(reloadedStore.seenIds(viewerId: viewerA, coupleId: couple, pairVersion: 1).contains(m2))
    }

    // V6-15: Deep link parser preserves chat messageId & touch kind
    func testV6DeepLinkChatMessageIdAndTouchKind() {
        let msgId = UUID()
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://chat?messageId=\(msgId.uuidString)")!), .chat(messageId: msgId))
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://chat")!), .chat(messageId: nil))
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://touch/miss")!), .touch(kind: "miss"))
        XCTAssertEqual(UsTwoDeepLink.parse(URL(string: "ustwo://touch/note")!), .touch(kind: "note"))
    }

    // SideStore runtime server configuration: HTTPS validation, service_role rejection & Keychain override
    func testRuntimeServerConfigOverrideAndValidation() throws {
        let store = InMemorySecureStore()
        let base = AppConfig(
            supabaseURL: URL(string: "https://127.0.0.1:54321"),
            supabasePublishableKey: "",
            buildFlavor: .core,
            appGroupIdentifier: nil,
            apnsEnvironment: "development",
            widgetsEnabled: false,
            apnsEnabled: false
        )
        XCTAssertFalse(base.isConfigured)

        // Reject http for remote hosts
        XCTAssertThrowsError(try AppConfig.validateRuntimeInput(urlString: "http://example.supabase.co", publishableKey: "sb_publishable_demo123")) { err in
            XCTAssertEqual(err as? ServerConfigValidationError, .insecureScheme)
        }
        // Reject sb_secret_ keys
        XCTAssertThrowsError(try AppConfig.validateRuntimeInput(urlString: "https://demo.supabase.co", publishableKey: "sb_secret_should_fail")) { err in
            XCTAssertEqual(err as? ServerConfigValidationError, .secretKeyRejected)
        }

        // Valid Keychain override activates AppConfig cleanly
        try store.setString("https://demo123.supabase.co/", forKey: KeychainStore.Key.customSupabaseURL)
        try store.setString("sb_publishable_valid_key_123", forKey: KeychainStore.Key.customSupabasePublishableKey)
        let overridden = base.applyingRuntimeOverride(from: store)
        XCTAssertTrue(overridden.isConfigured)
        XCTAssertEqual(overridden.supabaseURL?.absoluteString, "https://demo123.supabase.co")
        XCTAssertEqual(overridden.supabasePublishableKey, "sb_publishable_valid_key_123")
        XCTAssertTrue(AppConfig.hasRuntimeOverride(in: store))
    }

    func testChatStickerCatalogKeepsTheSixStableServerKeysAndAssets() {
        XCTAssertEqual(ChatStickerCatalog.keys, [
            "hug_bear", "miss_cloud", "coffee_date", "sleep_moon", "cheer_star", "sorry_flower"
        ])
        XCTAssertEqual(ChatStickerCatalog.all.map(\.title), [
            "Ôm một cái", "Nhớ nhiều", "Đi cà phê nha", "Ngủ ngon nhé", "Cố lên", "Làm hòa nhé"
        ])
        for sticker in ChatStickerCatalog.all {
            XCTAssertEqual(sticker.assetName, sticker.key)
            XCTAssertEqual(ChatStickerCatalog.sticker(forKey: sticker.key), sticker)
        }
        XCTAssertNil(ChatStickerCatalog.sticker(forKey: "unknown_server_value"))
    }

    func testVoiceDurationPolicyRejectsEmptyNonFiniteAndOverLimitFiles() {
        XCTAssertFalse(VoiceRecordingPolicy.isValidDuration(0))
        XCTAssertFalse(VoiceRecordingPolicy.isValidDuration(-1))
        XCTAssertFalse(VoiceRecordingPolicy.isValidDuration(.infinity))
        XCTAssertFalse(VoiceRecordingPolicy.isValidDuration(180.001))
        XCTAssertTrue(VoiceRecordingPolicy.isValidDuration(0.08))
        XCTAssertTrue(VoiceRecordingPolicy.isValidDuration(180))
    }

    func testWaveformResamplingKeepsTheWholeEnvelopeAndHasAQuietFloor() {
        XCTAssertEqual(VoiceWaveformAnalyzer.resample([0.1, 0.2, 0.9, 0.3], count: 2), [0.2, 0.9])
        XCTAssertEqual(VoiceWaveformAnalyzer.resample([], count: 3), [0.1, 0.1, 0.1])
        XCTAssertEqual(VoiceWaveformAnalyzer.resample([0.4], count: 3), [0.4, 0.4, 0.4])
    }

    func testVoiceFixtureDurationAndWaveformCoverBeginningSilenceAndEnd() throws {
        let url = try XCTUnwrap(Bundle(for: DomainAndPrivacyTests.self).url(
            forResource: "T08PreviewAudio",
            withExtension: "wav"
        ))
        let data = try Data(contentsOf: url)
        let duration = try XCTUnwrap(VoiceAndHapticService.audioDuration(for: data))
        XCTAssertEqual(duration, 12, accuracy: 0.2)

        let waveform = try VoiceWaveformAnalyzer.envelope(url: url, barCount: 24)
        XCTAssertEqual(waveform.count, 24)
        XCTAssertGreaterThan(waveform[0], 0.25)
        XCTAssertEqual(waveform[6], 0.1, accuracy: 0.02)
        XCTAssertGreaterThan(waveform[23], 0.25)
    }

    func testTargetedOutboxRetrySelectsOnlyTheRequestedClientMessage() {
        let coupleId = UUID()
        let senderId = UUID()
        let other = OutboxItem(clientId: "msg-other", coupleId: coupleId, senderId: senderId, itemKind: "message", messageKind: "text")
        let requested = OutboxItem(clientId: "msg-requested", coupleId: coupleId, senderId: senderId, itemKind: "message", messageKind: "voice")
        let third = OutboxItem(clientId: "msg-third", coupleId: coupleId, senderId: senderId, itemKind: "message", messageKind: "sticker")

        XCTAssertEqual(OutboxQueueSelection.select([other, requested, third], clientId: "msg-requested").map(\.clientId), ["msg-requested"])
        XCTAssertEqual(OutboxQueueSelection.select([other, requested, third], clientId: nil).map(\.clientId), ["msg-other", "msg-requested", "msg-third"])
    }

    func testChatMediaOutboxPolicyKeepsOneTimeOnlyOnPhotoAndRequiresRealFiles() {
        XCTAssertTrue(OutboxMessagePayloadPolicy.isValid(kind: "photo", hasLocalMedia: true, stickerKey: nil, isOneTime: true))
        XCTAssertTrue(OutboxMessagePayloadPolicy.isValid(kind: "photo", hasLocalMedia: true, stickerKey: nil, isOneTime: false))
        XCTAssertTrue(OutboxMessagePayloadPolicy.isValid(kind: "video", hasLocalMedia: true, stickerKey: nil, isOneTime: false))
        XCTAssertTrue(OutboxMessagePayloadPolicy.isValid(kind: "voice", hasLocalMedia: true, stickerKey: nil, isOneTime: false))
        XCTAssertTrue(OutboxMessagePayloadPolicy.isValid(kind: "sticker", hasLocalMedia: false, stickerKey: "hug_bear", isOneTime: false))
        XCTAssertFalse(OutboxMessagePayloadPolicy.isValid(kind: "video", hasLocalMedia: true, stickerKey: nil, isOneTime: true))
        XCTAssertFalse(OutboxMessagePayloadPolicy.isValid(kind: "voice", hasLocalMedia: false, stickerKey: nil, isOneTime: false))
        XCTAssertFalse(OutboxMessagePayloadPolicy.isValid(kind: "sticker", hasLocalMedia: true, stickerKey: "hug_bear", isOneTime: false))
        XCTAssertFalse(OutboxMessagePayloadPolicy.isValid(kind: "sticker", hasLocalMedia: false, stickerKey: "unknown", isOneTime: false))
    }

    func testChatMediaDraftKeepsCaptionPrivacyAndCancelsStaleSelection() {
        XCTAssertTrue(ChatMediaDraftPolicy.keepsOneTimePrivacy(isVideo: false, replacingExistingMedia: true, previousValue: true))
        XCTAssertFalse(ChatMediaDraftPolicy.keepsOneTimePrivacy(isVideo: true, replacingExistingMedia: true, previousValue: true))
        XCTAssertFalse(ChatMediaDraftPolicy.keepsOneTimePrivacy(isVideo: false, replacingExistingMedia: false, previousValue: true))
        XCTAssertFalse(ChatMediaDraftPolicy.isDirty(caption: "  ", oneTime: false, videoRangeChanged: false))
        XCTAssertTrue(ChatMediaDraftPolicy.isDirty(caption: "Lời nhắn", oneTime: false, videoRangeChanged: false))
        XCTAssertTrue(ChatMediaDraftPolicy.isDirty(caption: "", oneTime: true, videoRangeChanged: false))
        XCTAssertTrue(ChatMediaDraftPolicy.isCaptionWithinLimit(String(repeating: "á", count: 4_000)))
        XCTAssertFalse(ChatMediaDraftPolicy.isCaptionWithinLimit(String(repeating: "á", count: 4_001)))

        let request = UUID()
        let couple = UUID()
        let sender = UUID()
        XCTAssertTrue(ChatMediaDraftPolicy.mayCommit(
            requestId: request, currentRequestId: request, coupleId: couple,
            currentCoupleId: couple, senderId: sender, currentSenderId: sender
        ))
        XCTAssertFalse(ChatMediaDraftPolicy.mayCommit(
            requestId: request, currentRequestId: UUID(), coupleId: couple,
            currentCoupleId: couple, senderId: sender, currentSenderId: sender
        ))
    }

    func testProtectedMediaReadDistinguishesMissingFileFromEmptyData() throws {
        let store = ProtectedMediaStore(userNamespace: "test-\(UUID().uuidString.lowercased())")
        XCTAssertThrowsError(try store.readProtectedData(filename: "missing.m4a")) { error in
            XCTAssertEqual(error as? ProtectedMediaReadError, .missing)
        }
        store.purgeAll()
    }

    // B02-01: AlbumFilterState 3D AND matrix (videoOnly x sender x widgetOnly = 12 combinations) + nil activeUserId safety
    func testAlbumFilterStateAllTwelveCombinationsAndNilUserSafety() {
        let selfId = UUID()
        let partnerId = UUID()
        let coupleId = UUID()
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        func makeMoment(senderId: UUID, isVideo: Bool, allowWidget: Bool, recalled: Bool = false, useMimeOnly: Bool = false) -> MomentItem {
            MomentItem(
                id: UUID(),
                coupleId: coupleId,
                senderId: senderId,
                mediaId: UUID(),
                caption: nil,
                allowWidget: allowWidget,
                recalledAt: recalled ? now : nil,
                createdAt: now,
                mediaKind: useMimeOnly ? nil : (isVideo ? "video" : "photo"),
                mimeType: useMimeOnly ? (isVideo ? "video/mp4" : "image/jpeg") : nil
            )
        }

        let catalog: [(item: MomentItem, isSelf: Bool, isVideo: Bool, widget: Bool)] = [
            (makeMoment(senderId: selfId, isVideo: false, allowWidget: false), true, false, false),
            (makeMoment(senderId: selfId, isVideo: false, allowWidget: true), true, false, true),
            (makeMoment(senderId: selfId, isVideo: true, allowWidget: false), true, true, false),
            (makeMoment(senderId: selfId, isVideo: true, allowWidget: true, useMimeOnly: true), true, true, true),
            (makeMoment(senderId: partnerId, isVideo: false, allowWidget: false), false, false, false),
            (makeMoment(senderId: partnerId, isVideo: false, allowWidget: true), false, false, true),
            (makeMoment(senderId: partnerId, isVideo: true, allowWidget: false), false, true, false),
            (makeMoment(senderId: partnerId, isVideo: true, allowWidget: true), false, true, true)
        ]

        let senders: [AlbumFilterState.SenderFilter] = [.any, .fromSelf, .fromPartner]
        for videoOnly in [false, true] {
            for sender in senders {
                for widgetOnly in [false, true] {
                    let filter = AlbumFilterState(videoOnly: videoOnly, sender: sender, widgetOnly: widgetOnly)
                    for entry in catalog {
                        let expectedSender: Bool = {
                            switch sender {
                            case .any: return true
                            case .fromSelf: return entry.isSelf
                            case .fromPartner: return !entry.isSelf
                            }
                        }()
                        let expected = (!videoOnly || entry.isVideo) && expectedSender && (!widgetOnly || entry.widget)
                        XCTAssertEqual(
                            filter.matches(entry.item, activeUserId: selfId),
                            expected,
                            "Failed for videoOnly=\(videoOnly), sender=\(sender), widgetOnly=\(widgetOnly)"
                        )
                    }
                }
            }
        }

        // Recalled items are never matched
        let recalled = makeMoment(senderId: selfId, isVideo: false, allowWidget: true, recalled: true)
        XCTAssertFalse(AlbumFilterState.default.matches(recalled, activeUserId: selfId))

        // Nil activeUserId must not leak partner items into fromSelf or vice versa
        let fromSelfFilter = AlbumFilterState(sender: .fromSelf)
        let fromPartnerFilter = AlbumFilterState(sender: .fromPartner)
        XCTAssertFalse(fromSelfFilter.matches(catalog[0].item, activeUserId: nil))
        XCTAssertFalse(fromPartnerFilter.matches(catalog[4].item, activeUserId: nil))
        XCTAssertEqual(AlbumFilterState(videoOnly: true, sender: .fromPartner, widgetOnly: true).secondaryActiveCount, 2)
        XCTAssertEqual(AlbumFilterState(videoOnly: true, sender: .any, widgetOnly: false).secondaryActiveCount, 0)
    }

    // B01-02: AlbumSearchMatcher diacritics, đ/Đ, date formats, invalid date hint, exact month/year, and couple timezone
    func testAlbumSearchMatcherVietnameseDatesAndTimezone() throws {
        let selfId = UUID()
        let partnerId = UUID()
        let coupleId = UUID()
        let vnTz = try XCTUnwrap(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        var vnCal = Calendar(identifier: .gregorian)
        vnCal.timeZone = vnTz

        // 2024-02-29 00:30 in Vietnam (+07) = 2024-02-28 17:30 UTC
        let leapMorningVN = try XCTUnwrap(vnCal.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 0, minute: 30)))
        let decMomentDate = try XCTUnwrap(vnCal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10, minute: 0)))

        let m1 = MomentItem(
            id: UUID(), coupleId: coupleId, senderId: selfId, mediaId: UUID(),
            caption: "Đà Lạt chiều mưa cà phê sữa đá", allowWidget: true, recalledAt: nil, createdAt: leapMorningVN
        )
        let m2 = MomentItem(
            id: UUID(), coupleId: coupleId, senderId: partnerId, mediaId: UUID(),
            caption: "Hoàng hôn Hồ Tây", allowWidget: false, recalledAt: nil, createdAt: decMomentDate
        )

        // Diacritics & đ/Đ normalization
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m1, rawQuery: "da lat ca phe sua da", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m2, rawQuery: "duc", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))

        // Leap day date query in Vietnam timezone (00:30 VN is still Feb 29, NOT Feb 28!)
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m1, rawQuery: "29/02/2024", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m1, rawQuery: "29/2", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))
        XCTAssertFalse(AlbumSearchMatcher.matches(moment: m1, rawQuery: "28/02/2024", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))

        // Exact month/year: "2/2026" must NOT accidentally match "12/2026"
        XCTAssertFalse(AlbumSearchMatcher.matches(moment: m2, rawQuery: "2/2026", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m2, rawQuery: "12/2026", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))
        XCTAssertTrue(AlbumSearchMatcher.matches(moment: m2, rawQuery: "tháng 12 2026", activeUserId: selfId, selfDisplayName: "An", partnerDisplayName: "Đức", timeZone: vnTz))

        // Invalid date produces explicit .invalid hint instead of silent false match
        if case .invalid = AlbumSearchMatcher.parseDateQuery("31/02") {
            // expected
        } else {
            XCTFail("Expected .invalid date query for 31/02")
        }
        if case .invalid = AlbumSearchMatcher.parseDateQuery("29/02/2025") {
            // expected (2025 is not a leap year)
        } else {
            XCTFail("Expected .invalid date query for 29/02/2025")
        }
    }

    func testMomentReplyPayloadEncodeParseAndDisplayText() throws {
        let momentId = UUID()
        let mediaId = UUID()
        let senderId = UUID()

        let encodedPhoto = MomentReplyPayload.encode(
            momentId: momentId,
            mediaId: mediaId,
            isVideo: false,
            momentSenderId: senderId,
            replyText: "Ảnh này đẹp quá [nhớ Đà Lạt]!\nHôm nào đi lại nhé ❤️"
        )
        let parsedPhoto = try XCTUnwrap(MomentReplyPayload.parse(encodedPhoto))
        XCTAssertEqual(parsedPhoto.momentId, momentId)
        XCTAssertEqual(parsedPhoto.mediaId, mediaId)
        XCTAssertFalse(parsedPhoto.isVideo)
        XCTAssertEqual(parsedPhoto.momentSenderId, senderId)
        XCTAssertEqual(parsedPhoto.replyText, "Ảnh này đẹp quá [nhớ Đà Lạt]!\nHôm nào đi lại nhé ❤️")
        XCTAssertEqual(MomentReplyPayload.displayText(from: encodedPhoto), parsedPhoto.replyText)

        let encodedVideo = MomentReplyPayload.encode(
            momentId: momentId,
            mediaId: mediaId,
            isVideo: true,
            momentSenderId: nil,
            replyText: "Video cưng xỉu"
        )
        let parsedVideo = try XCTUnwrap(MomentReplyPayload.parse(encodedVideo))
        XCTAssertTrue(parsedVideo.isVideo)
        XCTAssertNil(parsedVideo.momentSenderId)
        XCTAssertEqual(parsedVideo.replyText, "Video cưng xỉu")

        // Plain text and malformed tags must safely pass through without crashing or stripping
        XCTAssertNil(MomentReplyPayload.parse("Tin nhắn bình thường"))
        XCTAssertEqual(MomentReplyPayload.displayText(from: "Tin nhắn bình thường"), "Tin nhắn bình thường")
        XCTAssertNil(MomentReplyPayload.parse("[moment_reply:v1:not-a-uuid:also-bad:photo]hello"))
        XCTAssertEqual(
            MomentReplyPayload.displayText(from: "[moment_reply:v1:not-a-uuid:also-bad:photo]hello"),
            "[moment_reply:v1:not-a-uuid:also-bad:photo]hello"
        )
    }

    func testMiniGamesNormalizerScoreAndContentIntegrity() {
        // Vietnamese diacritic & whitespace normalization
        XCTAssertTrue(GameTextNormalizer.isMatch("  Cà   Phê   Sữa Đá ", "ca phe sua da"))
        XCTAssertTrue(GameTextNormalizer.isMatch("Đà Lạt", "da lat"))
        XCTAssertFalse(GameTextNormalizer.isMatch("Phở bò", "Bún chả"))
        XCTAssertTrue(GameTextNormalizer.isNearMatch(guess: "ca phe", target: "Cà phê sữa đá"))
        XCTAssertEqual(GameTextNormalizer.wordHint(for: "Cà phê", revealFirstLetters: false), "__  ___ (2 từ)")
        XCTAssertEqual(GameTextNormalizer.wordHint(for: "Cà phê", revealFirstLetters: true), "C_  p__ (2 từ)")

        // Per-user score isolation (prevents Caro score swap on reset)
        let userA = UUID()
        let userB = UUID()
        let state: [String: String] = [
            GameScoreHelper.userScoreKey(prefix: "caro_score", userId: userA): "4",
            GameScoreHelper.userScoreKey(prefix: "caro_score", userId: userB): "2",
            "score_x": "99"
        ]
        XCTAssertEqual(GameScoreHelper.score(for: userA, in: state, prefix: "caro_score", legacyKey: "score_x"), 4)
        XCTAssertEqual(GameScoreHelper.score(for: userB, in: state, prefix: "caro_score", legacyKey: "score_o"), 2)

        // Challenge nextIncompleteDay skips already-completed day 2 and picks day 1 first
        XCTAssertEqual(GameScoreHelper.nextIncompleteDay(total: 7, completed: [2, 3]), 1)
        XCTAssertEqual(GameScoreHelper.nextIncompleteDay(total: 7, completed: [1, 2, 3, 4, 5, 6, 7]), nil)

        // Non-repeating prompt picker never returns current when >1 items exist
        let sample = ["A", "B"]
        for _ in 0..<20 {
            XCTAssertEqual(GameScoreHelper.nextNonRepeating(from: sample, excluding: "A"), "B")
        }

        // Rich Vietnamese content bank sanity checks (zero repeats in 30-day challenge)
        XCTAssertEqual(GamePromptBank.challengeTasks30.count, 30)
        XCTAssertEqual(Set(GamePromptBank.challengeTasks30).count, 30)
        XCTAssertGreaterThanOrEqual(GamePromptBank.allDrawWords.count, 40)
        XCTAssertGreaterThanOrEqual(GamePromptBank.knowEachOtherPrompts.count, 30)
        XCTAssertGreaterThanOrEqual(GamePromptBank.thisOrThatPairs.count, 30)
        XCTAssertEqual(GamePromptBank.wheelPresets.count, 4)
    }
}
