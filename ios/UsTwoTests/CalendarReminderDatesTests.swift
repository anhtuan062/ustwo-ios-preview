import Foundation
import XCTest
@testable import UsTwo

final class CalendarReminderDatesTests: XCTestCase {
    func testAnniversaryAndBirthdayOccurrencesUsePairTimezoneAndRollLeapDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let leapBirthday = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2000, month: 2, day: 29, hour: 8, minute: 30
        )))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2029, month: 2, day: 27, hour: 9
        )))

        let birthdays = CalendarReminderDates.upcoming(
            start: leapBirthday, kind: "birthday", timezone: "Asia/Ho_Chi_Minh", now: now
        )
        XCTAssertEqual(birthdays.count, 2)
        XCTAssertEqual(calendar.component(.month, from: birthdays[0].date), 2)
        XCTAssertEqual(calendar.component(.day, from: birthdays[0].date), 28)
        XCTAssertEqual(calendar.component(.hour, from: birthdays[0].date), 8)
        XCTAssertEqual(calendar.component(.minute, from: birthdays[0].date), 30)

        let anniversary = CalendarReminderDates.upcoming(
            start: leapBirthday, kind: "anniversary", timezone: "Asia/Ho_Chi_Minh", now: now
        )
        XCTAssertEqual(calendar.component(.hour, from: try XCTUnwrap(anniversary.first).date), 9)
        XCTAssertEqual(calendar.component(.minute, from: try XCTUnwrap(anniversary.first).date), 0)
    }

    func testEventRemindersKeepExactAndFifteenMinuteSchedulesSeparate() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let start = now.addingTimeInterval(20 * 60)
        let occurrences = CalendarReminderDates.upcoming(start: start, kind: "date", timezone: "UTC", now: now)
        XCTAssertEqual(occurrences.map(\.kind), ["pre15", "at"])
        XCTAssertEqual(occurrences[0].date, start.addingTimeInterval(-15 * 60))

        let started = CalendarReminderDates.upcoming(
            start: now.addingTimeInterval(10 * 60), kind: "date", timezone: "UTC", now: now
        )
        XCTAssertEqual(started.map(\.kind), ["at"])
    }
}
