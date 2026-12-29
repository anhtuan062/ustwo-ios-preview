import Foundation

enum CalendarReminderDates {
    struct Occurrence: Equatable {
        let date: Date
        let kind: String
    }

    static func upcoming(start: Date, kind: String, timezone: String?, now: Date) -> [Occurrence] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        if kind == "anniversary" || kind == "birthday" {
            let original = calendar.dateComponents([.month, .day, .hour, .minute], from: start)
            guard let month = original.month, let day = original.day else { return [] }
            let year = calendar.component(.year, from: now)
            return (year...year + 2).compactMap { candidate in
                let leap = candidate.isMultiple(of: 400) || (candidate.isMultiple(of: 4) && !candidate.isMultiple(of: 100))
                let components = DateComponents(year: candidate, month: month, day: month == 2 && day == 29 && !leap ? 28 : day,
                    hour: kind == "anniversary" ? 9 : original.hour, minute: kind == "anniversary" ? 0 : original.minute)
                guard let date = calendar.date(from: components), date > now else { return nil }
                return Occurrence(date: date, kind: "yearly")
            }.prefix(2).map { $0 }
        }
        guard start > now else { return [] }
        let early = start.addingTimeInterval(-15 * 60)
        return (early > now ? [Occurrence(date: early, kind: "pre15")] : []) + [Occurrence(date: start, kind: "at")]
    }
}
