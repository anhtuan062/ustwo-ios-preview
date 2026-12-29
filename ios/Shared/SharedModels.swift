import Foundation

/// Shared domain models used by both the main UsTwo app and UsTwoWidgets extension.
public enum BuildFlavor: String, Codable, Sendable {
    case core
    case full
}

public enum StatusPreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case studying
    case busy
    case headingHome = "heading_home"
    case free
    case sleeping
    case custom

    public var id: String { rawValue }

    public var labelVi: String {
        switch self {
        case .studying: return "Đang học"
        case .busy: return "Đang bận"
        case .headingHome: return "Đang về"
        case .free: return "Đang rảnh"
        case .sleeping: return "Đang ngủ"
        case .custom: return "Tự viết"
        }
    }

    public var symbolName: String {
        switch self {
        case .studying: return "book.closed"
        case .busy: return "briefcase"
        case .headingHome: return "figure.walk"
        case .free: return "sun.max"
        case .sleeping: return "moon.zzz"
        case .custom: return "text.bubble"
        }
    }
}

public enum LocationSharingMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case `private` = "private"
    case smart = "smart"
    case batterySaver = "battery_saver"
    case live = "live"

    public var id: String { rawValue }

    public var titleVi: String {
        switch self {
        case .private: return "Riêng tư"
        case .smart: return "Thông minh"
        case .batterySaver: return "Tiết kiệm"
        case .live: return "Trực tiếp"
        }
    }

    public var subtitleVi: String {
        switch self {
        case .private: return "Không chia sẻ vị trí và xóa điểm hiện tại"
        case .smart: return "Tự điều chỉnh theo di chuyển, pin và nguồn điện"
        case .batterySaver: return "Chỉ cập nhật khi di chuyển đáng kể"
        case .live: return "Cập nhật nhanh 15, 30 hoặc 60 phút rồi tự tắt"
        }
    }
}

public enum LocationPrecision: String, Codable, CaseIterable, Sendable {
    case approximate
    case precise

    public var titleVi: String {
        switch self {
        case .approximate: return "Gần đúng (~500m)"
        case .precise: return "Chính xác"
        }
    }
}

/// Deterministic calendar math for relationship days, anniversaries, milestones and Feb 29 leap year handling (AC16).
public enum CoupleCalendarMath {
    public static let milestones: [Int] = [100, 200, 365, 500, 1000]

    public static let defaultCounterLabel: String = "ngày quen nhau"

    public static let suggestedCounterLabels: [String] = [
        "ngày quen nhau",
        "ngày bên nhau",
        "ngày yêu nhau",
        "ngày thương nhau",
        "ngày chung nhà",
        "ngày đồng hành"
    ]

    public static func normalizedCounterLabel(_ raw: String?) -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? defaultCounterLabel : String(trimmed.prefix(40))
    }

    public static func anniversaryTitle(for counterLabel: String?) -> String {
        let label = normalizedCounterLabel(counterLabel)
        if label.lowercased().hasPrefix("kỷ niệm") {
            return label
        }
        return "Kỷ niệm \(label)"
    }

    /// Start date counts as Day 1 in the couple's chosen timezone (default Asia/Ho_Chi_Minh).
    public static func loveDayCount(startDate: Date, now: Date, timeZoneIdentifier: String) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let startDay = calendar.startOfDay(for: startDate)
        let currentDay = calendar.startOfDay(for: now)
        let comps = calendar.dateComponents([.day], from: startDay, to: currentDay)
        guard let days = comps.day, days >= 0 else { return nil }
        return days + 1
    }

    /// Computes next anniversary date in the couple's timezone.
    /// Leap-day rule (documented in DECISIONS & PRIVACY): Feb 29 anniversaries are observed on Feb 28 in non-leap years.
    public static func nextAnniversary(from startDate: Date, now: Date, timeZoneIdentifier: String) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let startComps = calendar.dateComponents([.month, .day], from: startDate)
        let firstOccurrence = calendar.startOfDay(for: startDate)
        let today = calendar.startOfDay(for: now)
        let currentYear = calendar.component(.year, from: today)

        guard let month = startComps.month, let day = startComps.day else { return nil }
        if firstOccurrence >= today { return firstOccurrence }

        for offset in 0...1 {
            let year = currentYear + offset
            let resolvedDay: Int
            if month == 2 && day == 29 && !isLeapYear(year) {
                resolvedDay = 28
            } else {
                resolvedDay = day
            }
            if let candidate = calendar.date(from: DateComponents(year: year, month: month, day: resolvedDay)),
               candidate >= today, candidate >= firstOccurrence {
                return candidate
            }
        }
        return nil
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    public static func nextMilestone(currentDays: Int) -> (targetDays: Int, daysRemaining: Int)? {
        for m in milestones where m > currentDays {
            return (m, m - currentDays)
        }
        let nextThousand = ((currentDays / 1000) + 1) * 1000
        return (nextThousand, nextThousand - currentDays)
    }
}
