import Foundation

/// Authentic Vietnamese Lunar Calendar (UTC+7 / Ho Ngoc Duc astronomical algorithm)
/// plus curated Vietnamese Solar & Lunar Holidays for Tab Hôm nay & Lịch chung.
public struct VietnameseLunarDate: Equatable, Sendable {
    public let day: Int
    public let month: Int
    public let year: Int
    public let isLeapMonth: Bool

    public var shortLabel: String {
        let leapSuffix = isLeapMonth ? " nhuận" : ""
        return "\(day)/\(month)\(leapSuffix) ÂL"
    }
}

public struct VietnameseHoliday: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let shortTag: String
    public let subtitle: String
    public let symbolName: String
    public let isLunar: Bool
    public let isCoupleHighlight: Bool
}

public enum VietnameseCalendarHolidays {
    // MARK: - Ho Ngoc Duc Astronomical Solar -> Vietnamese Lunar (UTC+7)

    public static func lunarDate(for date: Date, timeZone: TimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current) -> VietnameseLunarDate {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let dd = comps.day ?? 1
        let mm = comps.month ?? 1
        let yy = comps.year ?? 2026
        return convertSolarToLunar(dd: dd, mm: mm, yy: yy, timeZoneHours: 7.0)
    }

    public static func holidays(on date: Date, timeZone: TimeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current) -> [VietnameseHoliday] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        guard let dd = comps.day, let mm = comps.month, let yy = comps.year else { return [] }

        var result: [VietnameseHoliday] = []

        // 1. Fixed Solar Holidays (Dương lịch Việt Nam & dịp cặp đôi)
        switch (mm, dd) {
        case (1, 1):
            result.append(VietnameseHoliday(
                id: "solar-01-01",
                title: "Tết Dương lịch",
                shortTag: "Tết DL",
                subtitle: "Ngày lễ Dương lịch · 01/01",
                symbolName: "sparkles",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (2, 14):
            result.append(VietnameseHoliday(
                id: "solar-02-14",
                title: "Lễ Tình nhân Valentine",
                shortTag: "Valentine",
                subtitle: "Ngày lễ tình nhân · 14/02",
                symbolName: "heart.circle.fill",
                isLunar: false,
                isCoupleHighlight: true
            ))
        case (3, 8):
            result.append(VietnameseHoliday(
                id: "solar-03-08",
                title: "Quốc tế Phụ nữ",
                shortTag: "8/3",
                subtitle: "Ngày Quốc tế Phụ nữ · 08/03",
                symbolName: "camera.macro",
                isLunar: false,
                isCoupleHighlight: true
            ))
        case (4, 30):
            result.append(VietnameseHoliday(
                id: "solar-04-30",
                title: "Giải phóng miền Nam",
                shortTag: "30/4",
                subtitle: "Ngày Giải phóng miền Nam · 30/04",
                symbolName: "flag.fill",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (5, 1):
            result.append(VietnameseHoliday(
                id: "solar-05-01",
                title: "Quốc tế Lao động",
                shortTag: "1/5",
                subtitle: "Ngày Quốc tế Lao động · 01/05",
                symbolName: "sun.max.fill",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (6, 1):
            result.append(VietnameseHoliday(
                id: "solar-06-01",
                title: "Quốc tế Thiếu nhi",
                shortTag: "1/6",
                subtitle: "Ngày Quốc tế Thiếu nhi · 01/06",
                symbolName: "balloon.fill",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (9, 2):
            result.append(VietnameseHoliday(
                id: "solar-09-02",
                title: "Quốc khánh Việt Nam",
                shortTag: "2/9",
                subtitle: "Ngày Quốc khánh · 02/09",
                symbolName: "star.fill",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (10, 20):
            result.append(VietnameseHoliday(
                id: "solar-10-20",
                title: "Phụ nữ Việt Nam",
                shortTag: "20/10",
                subtitle: "Ngày Phụ nữ Việt Nam · 20/10",
                symbolName: "camera.macro",
                isLunar: false,
                isCoupleHighlight: true
            ))
        case (11, 20):
            result.append(VietnameseHoliday(
                id: "solar-11-20",
                title: "Ngày Nhà giáo Việt Nam",
                shortTag: "20/11",
                subtitle: "Ngày Nhà giáo Việt Nam · 20/11",
                symbolName: "book.closed.fill",
                isLunar: false,
                isCoupleHighlight: false
            ))
        case (12, 24):
            result.append(VietnameseHoliday(
                id: "solar-12-24",
                title: "Đêm Giáng sinh",
                shortTag: "Noel",
                subtitle: "Đêm Giáng sinh · 24/12",
                symbolName: "snowflake",
                isLunar: false,
                isCoupleHighlight: true
            ))
        case (12, 25):
            result.append(VietnameseHoliday(
                id: "solar-12-25",
                title: "Lễ Giáng sinh",
                shortTag: "Giáng sinh",
                subtitle: "Lễ Giáng sinh · 25/12",
                symbolName: "gift.fill",
                isLunar: false,
                isCoupleHighlight: true
            ))
        default:
            break
        }

        // 2. Vietnamese Lunar Holidays (Âm lịch UTC+7)
        let lunar = convertSolarToLunar(dd: dd, mm: mm, yy: yy, timeZoneHours: 7.0)
        if !lunar.isLeapMonth {
            switch (lunar.month, lunar.day) {
            case (1, 1):
                result.append(VietnameseHoliday(
                    id: "lunar-01-01",
                    title: "Mùng 1 Tết Nguyên Đán",
                    shortTag: "Mùng 1",
                    subtitle: "Tết cổ truyền · 1/1 ÂL",
                    symbolName: "sparkles",
                    isLunar: true,
                    isCoupleHighlight: true
                ))
            case (1, 2):
                result.append(VietnameseHoliday(
                    id: "lunar-01-02",
                    title: "Mùng 2 Tết Nguyên Đán",
                    shortTag: "Mùng 2",
                    subtitle: "Tết cổ truyền · 2/1 ÂL",
                    symbolName: "sparkles",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (1, 3):
                result.append(VietnameseHoliday(
                    id: "lunar-01-03",
                    title: "Mùng 3 Tết Nguyên Đán",
                    shortTag: "Mùng 3",
                    subtitle: "Tết cổ truyền · 3/1 ÂL",
                    symbolName: "sparkles",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (1, 15):
                result.append(VietnameseHoliday(
                    id: "lunar-01-15",
                    title: "Tết Nguyên tiêu",
                    shortTag: "Rằm T1",
                    subtitle: "Rằm tháng Giêng · 15/1 ÂL",
                    symbolName: "moon.stars.fill",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (3, 10):
                result.append(VietnameseHoliday(
                    id: "lunar-03-10",
                    title: "Giỗ Tổ Hùng Vương",
                    shortTag: "Giỗ Tổ",
                    subtitle: "Ngày lễ quốc gia · 10/3 ÂL",
                    symbolName: "flag.fill",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (5, 5):
                result.append(VietnameseHoliday(
                    id: "lunar-05-05",
                    title: "Tết Đoan Ngọ",
                    shortTag: "Đoan Ngọ",
                    subtitle: "Tết Đoan Ngọ · 5/5 ÂL",
                    symbolName: "leaf.fill",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (7, 7):
                result.append(VietnameseHoliday(
                    id: "lunar-07-07",
                    title: "Lễ Thất Tịch",
                    shortTag: "Thất Tịch",
                    subtitle: "Ngày lễ đôi lứa · 7/7 ÂL",
                    symbolName: "heart.fill",
                    isLunar: true,
                    isCoupleHighlight: true
                ))
            case (7, 15):
                result.append(VietnameseHoliday(
                    id: "lunar-07-15",
                    title: "Lễ Vu Lan",
                    shortTag: "Vu Lan",
                    subtitle: "Lễ báo hiếu · 15/7 ÂL",
                    symbolName: "sun.haze.fill",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            case (8, 15):
                result.append(VietnameseHoliday(
                    id: "lunar-08-15",
                    title: "Tết Trung Thu",
                    shortTag: "Trung Thu",
                    subtitle: "Rằm tháng Tám · 15/8 ÂL",
                    symbolName: "moon.fill",
                    isLunar: true,
                    isCoupleHighlight: true
                ))
            case (12, 23):
                result.append(VietnameseHoliday(
                    id: "lunar-12-23",
                    title: "Ông Công Ông Táo",
                    shortTag: "Ông Táo",
                    subtitle: "Tiễn Táo Quân · 23/12 ÂL",
                    symbolName: "flame.fill",
                    isLunar: true,
                    isCoupleHighlight: false
                ))
            default:
                break
            }
        }

        // Check Đêm Giao thừa accurately (handles both 29 Tết and 30 Tết)
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: date) {
            let tComps = cal.dateComponents([.year, .month, .day], from: tomorrow)
            if let tdd = tComps.day, let tmm = tComps.month, let tyy = tComps.year {
                let tomorrowLunar = convertSolarToLunar(dd: tdd, mm: tmm, yy: tyy, timeZoneHours: 7.0)
                if tomorrowLunar.day == 1 && tomorrowLunar.month == 1 && !tomorrowLunar.isLeapMonth {
                    result.append(VietnameseHoliday(
                        id: "lunar-eve",
                        title: "Đêm Giao thừa",
                        shortTag: "Giao thừa",
                        subtitle: "Đêm cuối năm · \(lunar.day)/12 ÂL",
                        symbolName: "sparkles",
                        isLunar: true,
                        isCoupleHighlight: true
                    ))
                }
            }
        }

        return result
    }

    // MARK: - Internal Astronomical Math (Jean Meeus / Ho Ngoc Duc)

    private static func jdFromDate(dd: Int, mm: Int, yy: Int) -> Int {
        let a = (14 - mm) / 12
        let y = yy + 4800 - a
        let m = mm + 12 * a - 3
        var jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        if jd < 2299161 {
            jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - 32083
        }
        return jd
    }

    private static func newMoon(k: Int) -> Double {
        let kd = Double(k)
        let t = kd / 1236.85
        let t2 = t * t
        let t3 = t2 * t
        let dr = Double.pi / 180.0
        var jd1 = 2415020.75933 + 29.53058868 * kd + 0.0001178 * t2 - 0.000000155 * t3
        jd1 += 0.00033 * sin((166.56 + 132.87 * t - 0.009173 * t2) * dr)
        let m = 359.2242 + 29.10535608 * kd - 0.0000333 * t2 - 0.00000347 * t3
        let mpr = 306.0253 + 385.81691806 * kd + 0.0107306 * t2 + 0.00001236 * t3
        let f = 21.2964 + 390.67050646 * kd - 0.0016528 * t2 - 0.00000239 * t3
        var c1 = (0.1734 - 0.000393 * t) * sin(m * dr) + 0.0021 * sin(2 * dr * m)
        c1 = c1 - 0.4068 * sin(mpr * dr) + 0.0161 * sin(dr * 2 * mpr)
        c1 -= 0.0004 * sin(dr * 3 * mpr)
        c1 = c1 + 0.0104 * sin(dr * 2 * f) - 0.0051 * sin(dr * (m + mpr))
        c1 = c1 - 0.0074 * sin(dr * (m - mpr)) + 0.0004 * sin(dr * (2 * f + m))
        c1 = c1 - 0.0004 * sin(dr * (2 * f - m)) - 0.0006 * sin(dr * (2 * f + mpr))
        c1 = c1 + 0.0010 * sin(dr * (2 * f - mpr)) + 0.0005 * sin(dr * (2 * mpr + m))
        let deltat: Double
        if t < -11 {
            deltat = 0.001 + 0.000839 * t + 0.0002261 * t2 - 0.00000845 * t3 - 0.000000081 * t * t3
        } else {
            deltat = -0.000278 + 0.000265 * t + 0.000262 * t2
        }
        return jd1 + c1 - deltat
    }

    private static func getNewMoonDay(k: Int, timeZoneHours: Double) -> Int {
        Int(floor(newMoon(k: k) + 0.5 + timeZoneHours / 24.0))
    }

    private static func sunLongitude(jdn: Double) -> Double {
        let t = (jdn - 2451545.0) / 36525.0
        let t2 = t * t
        let dr = Double.pi / 180.0
        let m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2
        let l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2
        var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * sin(dr * m)
        dl += (0.019993 - 0.000101 * t) * sin(dr * 2 * m) + 0.000290 * sin(dr * 3 * m)
        var l = (l0 + dl) * dr
        l -= Double.pi * 2 * floor(l / (Double.pi * 2))
        return l
    }

    private static func getSunLongitudeSector(dayNumber: Int, timeZoneHours: Double) -> Int {
        Int(floor(sunLongitude(jdn: Double(dayNumber) - 0.5 - timeZoneHours / 24.0) / Double.pi * 6.0))
    }

    private static func getLunarMonth11(yy: Int, timeZoneHours: Double) -> Int {
        let off = jdFromDate(dd: 31, mm: 12, yy: yy) - 2415021
        let k = Int(floor(Double(off) / 29.530588853))
        var nm = getNewMoonDay(k: k, timeZoneHours: timeZoneHours)
        let sunLong = getSunLongitudeSector(dayNumber: nm, timeZoneHours: timeZoneHours)
        if sunLong >= 9 {
            nm = getNewMoonDay(k: k - 1, timeZoneHours: timeZoneHours)
        }
        return nm
    }

    private static func getLeapMonthOffset(a11: Int, timeZoneHours: Double) -> Int {
        let k = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5))
        var last = 0
        var i = 1
        var arc = getSunLongitudeSector(dayNumber: getNewMoonDay(k: k + i, timeZoneHours: timeZoneHours), timeZoneHours: timeZoneHours)
        repeat {
            last = arc
            i += 1
            arc = getSunLongitudeSector(dayNumber: getNewMoonDay(k: k + i, timeZoneHours: timeZoneHours), timeZoneHours: timeZoneHours)
        } while arc != last && i < 14
        return i - 1
    }

    private static func convertSolarToLunar(dd: Int, mm: Int, yy: Int, timeZoneHours: Double) -> VietnameseLunarDate {
        let dayNumber = jdFromDate(dd: dd, mm: mm, yy: yy)
        let k = Int(floor((Double(dayNumber) - 2415021.076998695) / 29.530588853))
        var monthStart = getNewMoonDay(k: k + 1, timeZoneHours: timeZoneHours)
        if monthStart > dayNumber {
            monthStart = getNewMoonDay(k: k, timeZoneHours: timeZoneHours)
        }
        var a11 = getLunarMonth11(yy: yy, timeZoneHours: timeZoneHours)
        var b11 = a11
        var lunarYear: Int
        if a11 >= monthStart {
            lunarYear = yy
            a11 = getLunarMonth11(yy: yy - 1, timeZoneHours: timeZoneHours)
        } else {
            lunarYear = yy + 1
            b11 = getLunarMonth11(yy: yy + 1, timeZoneHours: timeZoneHours)
        }
        let lunarDay = dayNumber - monthStart + 1
        let diff = Int(floor(Double(monthStart - a11) / 29.0))
        var lunarLeap = false
        var lunarMonth = diff + 11
        if b11 - a11 > 365 {
            let leapMonthDiff = getLeapMonthOffset(a11: a11, timeZoneHours: timeZoneHours)
            if diff >= leapMonthDiff {
                lunarMonth = diff + 10
                if diff == leapMonthDiff {
                    lunarLeap = true
                }
            }
        }
        if lunarMonth > 12 {
            lunarMonth -= 12
        }
        if lunarMonth >= 11 && diff < 4 {
            lunarYear -= 1
        }
        return VietnameseLunarDate(day: lunarDay, month: lunarMonth, year: lunarYear, isLeapMonth: lunarLeap)
    }
}
