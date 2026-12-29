import Foundation
import XCTest
@testable import UsTwo

final class WidgetContractTests: XCTestCase {
    func testWidgetEndpointOnlyAcceptsCanonicalHTTPSOrigins() {
        let canonical = "https://widget.example.test/functions/v1/widget-api"
        XCTAssertEqual(WidgetContract.endpoint(" HTTPS://Widget.Example.Test:443/ ")?.absoluteString, canonical)
        XCTAssertEqual(WidgetContract.endpoint(canonical + "/")?.absoluteString, canonical)
        XCTAssertEqual(WidgetContract.endpoint(canonical)?.appendingPathComponent("pair/start").absoluteString, canonical + "/pair/start")
        for value in ["", "http://widget.example.test", "https://localhost", "https://127.0.0.1:54321",
                      "https://widget.example.test/wrong", "https://login:password@widget.example.test", canonical + "?session=1",
                      canonical + "#fragment", "https://widget.example.test:65536"] {
            XCTAssertNil(WidgetContract.endpoint(value), value)
        }
    }

    func testWidgetTimelineFieldsExpireIndependentlyAndFinallyRemovePersonalContent() throws {
        let fixture = try loadFixture()
        let initial = try XCTUnwrap(fixture.photo.presentation(at: fixture.now, visibility: WidgetVisibility()))
        XCTAssertEqual(initial.location, "Trường học")
        XCTAssertEqual(initial.locationDetail, "Cách bạn 2,4 km")
        XCTAssertEqual(initial.counter, "46 ngày đồng hành")
        XCTAssertEqual(initial.badge, "+3")

        let midnight = try XCTUnwrap(fixture.photo.day_counter_rollover_at)
        XCTAssertEqual(fixture.photo.presentation(at: midnight, visibility: WidgetVisibility())?.counter, "47 ngày đồng hành")
        let distanceExpiry = try XCTUnwrap(fixture.photo.distance_expires_at)
        XCTAssertNil(fixture.photo.presentation(at: distanceExpiry, visibility: WidgetVisibility())?.locationDetail)
        let stale = try XCTUnwrap(fixture.photo.location_stale_at)
        XCTAssertEqual(fixture.photo.presentation(at: stale, visibility: WidgetVisibility())?.locationDetail, "Cập nhật 23:44")
        let locationExpiry = try XCTUnwrap(fixture.photo.location_expires_at)
        let afterLocation = fixture.photo.presentation(at: locationExpiry, visibility: WidgetVisibility())
        XCTAssertNil(afterLocation?.location)
        XCTAssertFalse(afterLocation?.hasMapLink ?? true)
        XCTAssertNotNil(afterLocation?.momentID)
        let privacyDeadline = try XCTUnwrap(fixture.photo.privacyDeadline)
        XCTAssertNil(fixture.photo.presentation(at: privacyDeadline, visibility: WidgetVisibility()))
        XCTAssertNil(fixture.empty.presentation(at: privacyDeadline, visibility: WidgetVisibility()))
    }

    func testWidgetLocalVisibilityCanOnlyRemoveFieldsAndPosterDoesNotControlRouting() throws {
        let fixture = try loadFixture()
        let hidden = WidgetVisibility(caption: false, location: false, distance: true)
        let video = try XCTUnwrap(fixture.video.presentation(at: fixture.now, visibility: hidden))
        XCTAssertTrue(video.isVideo)
        XCTAssertEqual(video.badge, "99+")
        XCTAssertNil(video.caption)
        XCTAssertNil(video.location)
        XCTAssertNil(video.locationDetail)
        XCTAssertFalse(video.hasMapLink)
        let id = try XCTUnwrap(video.momentID)
        XCTAssertEqual(fixture.video.safeThumbnailRoute, "thumb/\(id.uuidString.lowercased())")
        XCTAssertEqual(UsTwoDeepLink.parse(UsTwoDeepLink.moment(id: id).url), .moment(id: id))
        XCTAssertEqual(UsTwoDeepLink.parse(UsTwoDeepLink.notificationMoment(id: id).url), .notificationMoment(id: id))
        XCTAssertNil(fixture.empty.presentation(at: fixture.now, visibility: WidgetVisibility())?.momentID)
        let noPoster = try WidgetContract.decoder().decode(WidgetLatestResponse.self, from: Data("""
            {"moment_id":"\(id.uuidString)","media_kind":"video", "expires_at":"2026-12-29T17:20:00Z",
            "thumbnail_path":"https://other.example.test/thumb/\(id.uuidString)"}
            """.utf8))
        XCTAssertNil(noPoster.safeThumbnailRoute)
        XCTAssertEqual(noPoster.presentation(at: fixture.now, visibility: WidgetVisibility())?.momentID, id)
    }

    func testWidgetPairingLinksAcceptExactlyOnePurposeAndCode() {
        for purpose in ["widgetkit", "scriptable", "notify"] {
            let link = UsTwoDeepLink.pair(purpose: purpose, code: "AQ23WE")
            XCTAssertEqual(UsTwoDeepLink.parse(link.url), link)
        }
        for raw in ["ustwo://pair?code=AQ23WE", "ustwo://pair?purpose=widgetkit&code=AQ23WE&code=DE45RT",
                    "ustwo://pair?purpose=scriptable&code=%E1%BA%A0Q23WE", "ustwo://pair?purpose=widgetkit&code=AQ23WE&client_secret=test",
                    "ustwo://pair?purpose=chat&code=AQ23WE", "ustwo://moment/12345678-1234-4234-8234-123456789abc/extra"] {
            XCTAssertNil(UsTwoDeepLink.parse(URL(string: raw)!))
        }
    }

    func testNotificationLinksRejectExtraChatAndLetterParameters() {
        let messageID = UUID()
        let letterID = UUID()
        XCTAssertEqual(
            UsTwoDeepLink.parse(UsTwoDeepLink.chat(messageId: messageID).url),
            .chat(messageId: messageID)
        )
        XCTAssertEqual(
            UsTwoDeepLink.parse(UsTwoDeepLink.letter(id: letterID).url),
            .letter(id: letterID)
        )
        XCTAssertEqual(
            UsTwoDeepLink.parse(UsTwoDeepLink.calendar(eventId: messageID).url),
            .calendar(eventId: messageID)
        )
        XCTAssertEqual(UsTwoDeepLink.parse(UsTwoDeepLink.calendar(eventId: nil).url), .calendar(eventId: nil))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://chat?messageId=\(messageID)&extra=1")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://letter/\(letterID)?consume=true")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://letter/\(letterID)/other")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://map?anything=1")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://home/other")!))
        XCTAssertNil(UsTwoDeepLink.parse(URL(string: "ustwo://touch/heart/extra")!))
    }

    private struct Fixture: Decodable {
        let now: Date
        let photo: WidgetLatestResponse
        let video: WidgetLatestResponse
        let empty: WidgetLatestResponse
    }

    private func loadFixture() throws -> Fixture {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "widget", withExtension: "json"))
        return try WidgetContract.decoder().decode(Fixture.self, from: Data(contentsOf: url))
    }
}
