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
}
