import SwiftUI
import UIKit

/// U42–U45 — Lịch chung, Danh sách, Quỹ chung & Tổng kết
/// - Lịch: upcoming events first, real RSVP actions (Đồng ý / Đề xuất giờ khác), add form in + sheet.
/// - Danh sách: category filter, quick-add bar at bottom, undo complete, convert item to calendar event.
/// - Quỹ chung: Vietnamese "120.000 đ" formatting, separate Thêm thu / Ghi chi buttons, inline validation for <= 0.
/// - Tổng kết: REAL date-range filtering (Tuần / Tháng / Năm), optional hide-location toggle, preview before share, never mixes fund/private notes.
public struct CalendarAndListsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var tab = 0
    @State private var events: [CalendarEventItem] = []
    @State private var listItems: [SharedListItem] = []
    @State private var fundEntries: [SharedFundEntryItem] = []

    // Calendar interactive month grid + important dates/notes
    @State private var displayedMonth = Date()
    @State private var selectedDate = Date()
    @State private var showAddEventSheet = false
    @State private var editingEvent: CalendarEventItem?
    @State private var newEventTitle = ""
    @State private var newEventNote = ""
    @State private var newEventPlace = ""
    @State private var newEventDate = Date()
    @State private var newEventIsImportant = true

    // Lists
    @State private var listCategoryFilter = "all"
    @State private var newListCategory = "eat"
    @State private var newListTitle = ""
    @State private var lastCompletedUndoItem: SharedListItem?
    @State private var editingListItem: SharedListItem?
    @State private var editListTitle = ""
    @State private var editListCategory = "eat"
    @State private var editListNote = ""

    // Fund
    @State private var fundSheetType: String? // "deposit" | "expense"
    @State private var newFundAmount = ""
    @State private var newFundNote = ""
    @State private var fundValidationError: String?

    // Recap
    @State private var recapRange: RecapRange = .month
    @State private var hideLocationInRecap = true
    @State private var exportedRecapImage: UIImage?
    @State private var bannerMessage: String?
    @State private var errorBanner: String?
    @State private var pendingDeleteEvent: CalendarEventItem?
    @State private var pendingDeleteListItem: SharedListItem?

    enum RecapRange: String, CaseIterable, Identifiable {
        case week = "Tuần này"
        case month = "Tháng này"
        case year = "Năm nay"
        var id: String { rawValue }
    }

    private var fundBalanceVnd: Int64 {
        fundEntries.reduce(0) { sum, e in
            sum + (e.entryType == "deposit" ? e.amountVnd : -e.amountVnd)
        }
    }

    private var filteredListItems: [SharedListItem] {
        listItems.filter { listCategoryFilter == "all" || $0.category == listCategoryFilter }
    }

    private var recapDateWindowStart: Date {
        let cal = Calendar.current
        switch recapRange {
        case .week: return cal.date(byAdding: .day, value: -7, to: env.clock.now) ?? env.clock.now
        case .month: return cal.date(byAdding: .month, value: -1, to: env.clock.now) ?? env.clock.now
        case .year: return cal.date(byAdding: .year, value: -1, to: env.clock.now) ?? env.clock.now
        }
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                Picker("Mục", selection: $tab) {
                    Text("Lịch & Ghi chú").tag(0)
                    Text("Danh sách").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if let errorBanner {
                    HStack {
                        Text(errorBanner)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                        Spacer()
                        Button("Đóng") { self.errorBanner = nil }
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                if let bannerMessage {
                    HStack {
                        Text(bannerMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
                        Spacer()
                        Button("Đóng") { self.bannerMessage = nil }
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                }

                if tab == 0 {
                    calendarSection
                } else {
                    listsSection
                }
            }
        }
        .navigationTitle("Lịch chung")
        .navigationBarTitleDisplayMode(.large)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .toolbar {
            if tab == 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        openNewEventEditor(defaultDate: selectedDate)
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .accessibilityLabel("Thêm ghi chú hoặc ngày quan trọng")
                }
            }
        }
        .sheet(isPresented: $showAddEventSheet) { addEventSheet }
        .sheet(item: $editingListItem) { item in editListItemSheet(item) }
        .confirmationDialog(
            "Xóa ghi chú lịch này?",
            isPresented: Binding(
                get: { pendingDeleteEvent != nil },
                set: { if !$0 { pendingDeleteEvent = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa", role: .destructive) {
                if let ev = pendingDeleteEvent {
                    pendingDeleteEvent = nil
                    Task { await deleteEvent(ev) }
                }
            }
            Button("Hủy", role: .cancel) { pendingDeleteEvent = nil }
        } message: {
            if let ev = pendingDeleteEvent {
                Text("\"\(ev.title)\" sẽ bị xóa khỏi lịch chung và hủy thông báo nhắc.")
            }
        }
        .confirmationDialog(
            "Xóa mục này khỏi danh sách?",
            isPresented: Binding(
                get: { pendingDeleteListItem != nil },
                set: { if !$0 { pendingDeleteListItem = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa", role: .destructive) {
                if let item = pendingDeleteListItem {
                    pendingDeleteListItem = nil
                    Task { await deleteListItem(item) }
                }
            }
            Button("Hủy", role: .cancel) { pendingDeleteListItem = nil }
        } message: {
            if let item = pendingDeleteListItem {
                Text("\"\(item.title)\" sẽ bị xóa khỏi danh sách chung.")
            }
        }
        .sheet(isPresented: Binding(
            get: { fundSheetType != nil },
            set: { if !$0 { fundSheetType = nil } }
        )) {
            if let type = fundSheetType {
                fundEntrySheet(type: type)
            }
        }
        .task { await loadAll() }
    }

    // MARK: - Interactive Month Calendar + Birthdays + Anniversary + Important Date Notes

    private struct SpecialCalendarMarker: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let tint: Color
    }

    private var gregorianCal: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday first (Vietnamese calendar)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        return cal
    }

    private func holidays(on day: Date) -> [VietnameseHoliday] {
        VietnameseCalendarHolidays.holidays(on: day, timeZone: gregorianCal.timeZone)
    }

    private func lunarLabel(for day: Date) -> String {
        VietnameseCalendarHolidays.lunarDate(for: day, timeZone: gregorianCal.timeZone).shortLabel
    }

    private func specialMarkers(on day: Date) -> [SpecialCalendarMarker] {
        let cal = gregorianCal
        let dComp = cal.dateComponents([.month, .day], from: day)
        var out: [SpecialCalendarMarker] = []

        if let start = env.couple?.startDate {
            let sComp = cal.dateComponents([.month, .day], from: start)
            if sComp.month == dComp.month && sComp.day == dComp.day {
                out.append(SpecialCalendarMarker(
                    id: "anniversary",
                    title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                    subtitle: "Ngày bắt đầu của hai bạn",
                    icon: "heart.fill",
                    tint: UsTwoTheme.accent
                ))
            }
        }
        if let selfBday = env.couple?.selfBirthday {
            let bComp = cal.dateComponents([.month, .day], from: selfBday)
            if bComp.month == dComp.month && bComp.day == dComp.day {
                out.append(SpecialCalendarMarker(
                    id: "self_bday",
                    title: "Sinh nhật \(env.selfDisplayLabel)",
                    subtitle: "Tự động từ Hồ sơ",
                    icon: "birthday.cake.fill",
                    tint: UsTwoTheme.sage
                ))
            }
        }
        if let partnerBday = env.couple?.partnerBirthday {
            let bComp = cal.dateComponents([.month, .day], from: partnerBday)
            if bComp.month == dComp.month && bComp.day == dComp.day {
                out.append(SpecialCalendarMarker(
                    id: "partner_bday",
                    title: "Sinh nhật \(env.partnerDisplayLabel)",
                    subtitle: "Tự động từ Hồ sơ",
                    icon: "birthday.cake.fill",
                    tint: UsTwoTheme.accent
                ))
            }
        }
        return out
    }

    private func events(on day: Date) -> [CalendarEventItem] {
        let cal = gregorianCal
        let targetMD = cal.dateComponents([.month, .day], from: day)
        return events.filter { ev in
            if ev.eventKind == "anniversary" {
                let evMD = cal.dateComponents([.month, .day], from: ev.startsAt)
                return evMD.month == targetMD.month && evMD.day == targetMD.day
            }
            return cal.isDate(ev.startsAt, inSameDayAs: day)
        }
        .sorted { lhs, rhs in
            if (lhs.eventKind == "anniversary") != (rhs.eventKind == "anniversary") {
                return lhs.eventKind == "anniversary"
            }
            return lhs.startsAt < rhs.startsAt
        }
    }

    private func daysUntilNextAnnual(of origin: Date) -> Int {
        let cal = gregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let md = cal.dateComponents([.month, .day], from: origin)
        let year = cal.component(.year, from: today)
        var comps = DateComponents(year: year, month: md.month, day: md.day)
        if let candidate = cal.date(from: comps), candidate >= today {
            return max(0, cal.dateComponents([.day], from: today, to: candidate).day ?? 0)
        }
        comps.year = year + 1
        if let nextYear = cal.date(from: comps) {
            return max(0, cal.dateComponents([.day], from: today, to: nextYear).day ?? 0)
        }
        return 0
    }

    private func annualSubtitle(for ev: CalendarEventItem) -> String {
        let cal = gregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let origin = cal.startOfDay(for: ev.startsAt)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "dd/MM/yyyy"
        var parts = [fmt.string(from: ev.startsAt)]
        if origin <= today {
            let days = (cal.dateComponents([.day], from: origin, to: today).day ?? 0) + 1
            parts.append("Đã qua \(days) ngày")
        }
        return parts.joined(separator: " · ")
    }

    private func annualCountdownLabel(for origin: Date) -> String {
        let left = daysUntilNextAnnual(of: origin)
        if left == 0 { return "Hôm nay" }
        if left == 1 { return "Ngày mai" }
        return "Còn \(left) ngày"
    }

    private func monthGridDays(for monthDate: Date) -> [Date?] {
        let cal = gregorianCal
        guard let monthInterval = cal.dateInterval(of: .month, for: monthDate),
              let dayRange = cal.range(of: .day, in: .month, for: monthDate) else { return [] }
        let firstDay = monthInterval.start
        let weekday = cal.component(.weekday, from: firstDay)
        // Monday = 2 -> offset 0; Sunday = 1 -> offset 6
        let leadingBlanks = (weekday + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for dayNum in dayRange {
            if let date = cal.date(byAdding: .day, value: dayNum - 1, to: firstDay) {
                cells.append(date)
            }
        }
        return cells
    }

    private func monthTitle(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "'Tháng' M, yyyy"
        return fmt.string(from: date)
    }

    private var calendarSection: some View {
        let cal = gregorianCal
        let cells = monthGridDays(for: displayedMonth)
        let weekdayLabels = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        let daySpecials = specialMarkers(on: selectedDate)
        let dayHolidays = holidays(on: selectedDate)
        let dayEvents = events(on: selectedDate)
        let holidayTint = Color(red: 0.72, green: 0.43, blue: 0.08)

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Month Calendar Card
                VStack(spacing: 12) {
                    HStack {
                        Button {
                            if let prev = cal.date(byAdding: .month, value: -1, to: displayedMonth) {
                                displayedMonth = prev
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(width: 36, height: 36)
                        }
                        Spacer()
                        Text(monthTitle(displayedMonth))
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        Button {
                            if let next = cal.date(byAdding: .month, value: 1, to: displayedMonth) {
                                displayedMonth = next
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(width: 36, height: 36)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                        ForEach(weekdayLabels, id: \.self) { wd in
                            Text(wd)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                        }

                        ForEach(Array(cells.enumerated()), id: \.offset) { _, optDate in
                            if let date = optDate {
                                let isSelected = cal.isDate(date, inSameDayAs: selectedDate)
                                let isToday = cal.isDate(date, inSameDayAs: env.clock.now)
                                let cellSpecials = specialMarkers(on: date)
                                let cellHolidays = holidays(on: date)
                                let cellEvents = events(on: date)
                                let hasImportantEvent = cellEvents.contains { $0.eventKind == "anniversary" }
                                let hasUpcomingEvent = cellEvents.contains { $0.eventKind != "anniversary" && $0.startsAt > env.clock.now }
                                let hasHoliday = !cellHolidays.isEmpty
                                let hasAnyMark = !cellSpecials.isEmpty || !cellEvents.isEmpty || hasHoliday

                                let cellBg: Color = {
                                    if isSelected { return UsTwoTheme.accent }
                                    if isToday { return UsTwoTheme.accentSoft }
                                    if !cellSpecials.isEmpty || hasImportantEvent { return UsTwoTheme.accentSoft.opacity(0.65) }
                                    if hasUpcomingEvent { return UsTwoTheme.sage.opacity(0.14) }
                                    if hasHoliday { return Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.18) }
                                    if !cellEvents.isEmpty { return UsTwoTheme.surfaceElevated }
                                    return Color.clear
                                }()

                                Button {
                                    UsTwoHaptics.light()
                                    selectedDate = date
                                } label: {
                                    VStack(spacing: 2) {
                                        HStack(spacing: 2) {
                                            Text("\(cal.component(.day, from: date))")
                                                .font(.system(size: 13.5, weight: (isSelected || isToday || hasAnyMark) ? .bold : .regular))
                                                .monospacedDigit()
                                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : (isToday ? UsTwoTheme.accent : (hasHoliday && cellSpecials.isEmpty && cellEvents.isEmpty ? holidayTint : UsTwoTheme.textPrimary)))

                                            if let firstSpecial = cellSpecials.first {
                                                Image(systemName: firstSpecial.icon)
                                                    .font(.system(size: 7.5, weight: .bold))
                                                    .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : firstSpecial.tint)
                                            } else if hasImportantEvent {
                                                Image(systemName: "heart.fill")
                                                    .font(.system(size: 7.5, weight: .bold))
                                                    .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : UsTwoTheme.accent)
                                            } else if let firstHol = cellHolidays.first {
                                                Image(systemName: firstHol.symbolName)
                                                    .font(.system(size: 7.0, weight: .bold))
                                                    .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : holidayTint)
                                            }
                                        }

                                        if let firstEv = cellEvents.first {
                                            let isAnniv = firstEv.eventKind == "anniversary"
                                            let isEvUpcoming = isAnniv || firstEv.startsAt > env.clock.now
                                            Text(shortCalendarTag(firstEv.title))
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundStyle(
                                                    isSelected ? UsTwoTheme.onAccent :
                                                    (isAnniv ? UsTwoTheme.accent :
                                                     (isEvUpcoming ? UsTwoTheme.sage : UsTwoTheme.textSecondary))
                                                )
                                                .lineLimit(1)
                                                .padding(.horizontal, 3)
                                                .padding(.vertical, 1)
                                                .background(
                                                    isSelected ? Color.white.opacity(0.18) :
                                                    (isEvUpcoming ? UsTwoTheme.surface.opacity(0.85) : UsTwoTheme.background.opacity(0.7))
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        } else if let firstSp = cellSpecials.first {
                                            Text(firstSp.id == "anniversary" ? "Kỷ niệm" : "Sinh nhật")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                                .lineLimit(1)
                                        } else if let firstHol = cellHolidays.first {
                                            Text(firstHol.shortTag)
                                                .font(.system(size: 8.0, weight: .semibold))
                                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : holidayTint)
                                                .lineLimit(1)
                                        } else {
                                            Color.clear.frame(height: 12)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50)
                                    .padding(.horizontal, 2)
                                    .background(cellBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(
                                                isToday && !isSelected ? UsTwoTheme.accent.opacity(0.6) :
                                                (hasAnyMark && !isSelected ? UsTwoTheme.divider : Color.clear),
                                                lineWidth: isToday && !isSelected ? 1.2 : 0.7
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            } else {
                                Color.clear.frame(height: 50)
                            }
                        }
                    }

                    // Compact calendar color legend
                    HStack(spacing: 10) {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(UsTwoTheme.accent)
                            Text("Đặc biệt")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(holidayTint).frame(width: 6, height: 6)
                            Text("Lễ VN")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(UsTwoTheme.sage).frame(width: 6, height: 6)
                            Text("Sắp tới")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(UsTwoTheme.textSecondary.opacity(0.45)).frame(width: 6, height: 6)
                            Text("Đã qua")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.top, 2)
                }
                .usTwoCard(cornerRadius: 16, padding: 14)

                // Selected Day Notes & Special Dates
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedDate.formatted(date: .complete, time: .omitted))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text(lunarLabel(for: selectedDate))
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            openNewEventEditor(defaultDate: selectedDate)
                        } label: {
                            Label("Ghi chú", systemImage: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(Capsule())
                        }
                    }

                    ForEach(daySpecials) { sp in
                        HStack(spacing: 12) {
                            Image(systemName: sp.icon)
                                .foregroundStyle(sp.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sp.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text(sp.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer()
                        }
                        .usTwoCard(cornerRadius: 12, padding: 12)
                    }

                    ForEach(dayHolidays) { hol in
                        HStack(spacing: 12) {
                            Image(systemName: hol.symbolName)
                                .foregroundStyle(holidayTint)
                                .frame(width: 28, height: 28)
                                .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.24))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hol.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text(hol.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer()
                            Button {
                                UsTwoHaptics.light()
                                openNewEventEditor(defaultDate: selectedDate)
                            } label: {
                                Text("Lên lịch")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(holidayTint)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.20))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(Color(red: 0.99, green: 0.96, blue: 0.89))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(holidayTint.opacity(0.22), lineWidth: 1)
                        )
                    }

                    if dayEvents.isEmpty && daySpecials.isEmpty && dayHolidays.isEmpty {
                        Text("Chưa có ghi chú hay ngày quan trọng nào vào ngày này.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(dayEvents) { ev in
                            let isAnniv = ev.eventKind == "anniversary"
                            let isPast = !isAnniv && ev.startsAt <= env.clock.now
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    if isAnniv {
                                        Image(systemName: "heart.fill")
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.accent)
                                    }
                                    Text(ev.title)
                                        .font(UsTwoTheme.editorialTitle(18))
                                        .foregroundStyle(isPast ? UsTwoTheme.textSecondary : UsTwoTheme.textPrimary)
                                    Spacer()
                                    if isAnniv {
                                        Text("Hằng năm")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(UsTwoTheme.accentSoft)
                                            .clipShape(Capsule())
                                    } else {
                                        Text(isPast ? "Đã qua" : "Sắp tới")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(isPast ? UsTwoTheme.textSecondary : UsTwoTheme.sage)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(isPast ? UsTwoTheme.surfaceElevated : UsTwoTheme.sage.opacity(0.14))
                                            .clipShape(Capsule())
                                        Text(ev.startsAt.formatted(date: .omitted, time: .shortened))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                    Button {
                                        UsTwoHaptics.light()
                                        openEditEventEditor(ev)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Sửa \(ev.title)")
                                    Button {
                                        UsTwoHaptics.light()
                                        pendingDeleteEvent = ev
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.statusDanger)
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Xóa \(ev.title)")
                                }
                                if isAnniv {
                                    Text("\(annualSubtitle(for: ev)) · \(annualCountdownLabel(for: ev.startsAt))")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                                if let notes = ev.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.subheadline)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                if let place = ev.placeName, !place.isEmpty {
                                    Label(place, systemImage: "mappin")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            .usTwoCard(cornerRadius: 12, padding: 12)
                        }
                    }
                }

                // Dedicated Annual Anniversaries Section
                let annualAnniversaries = events
                    .filter { $0.eventKind == "anniversary" }
                    .sorted { daysUntilNextAnnual(of: $0.startsAt) < daysUntilNextAnnual(of: $1.startsAt) }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Các ngày kỷ niệm")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .textCase(.uppercase)
                        Spacer()
                        Button {
                            openNewEventEditor(defaultDate: selectedDate, isAnniversary: true)
                        } label: {
                            Label("Thêm kỷ niệm", systemImage: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }

                    if annualAnniversaries.isEmpty {
                        Text("Thêm ngày tỏ tình, ngày chính thức yêu hoặc chuyến đi đầu tiên để tự lặp hằng năm và đếm ngày.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        ForEach(annualAnniversaries) { ev in
                            HStack(spacing: 10) {
                                Image(systemName: "heart.fill")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(width: 28, height: 28)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ev.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(annualSubtitle(for: ev))
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(annualCountdownLabel(for: ev.startsAt))
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                                Button {
                                    UsTwoHaptics.light()
                                    openEditEventEditor(ev)
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 26, height: 26)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    UsTwoHaptics.light()
                                    pendingDeleteEvent = ev
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 26, height: 26)
                                }
                                .buttonStyle(.plain)
                            }
                            .usTwoCard(cornerRadius: 12, padding: 11)
                        }
                    }
                }
                .padding(.top, 4)

                // Strictly future one-time events only (never shows past regular events)
                let upcomingEvents = events.filter { $0.eventKind != "anniversary" && $0.startsAt > env.clock.now }.sorted { $0.startsAt < $1.startsAt }
                if !upcomingEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sắp tới")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .textCase(.uppercase)

                        ForEach(upcomingEvents.prefix(5)) { ev in
                            HStack(spacing: 8) {
                                Image(systemName: ev.eventKind == "anniversary" ? "star.fill" : "calendar")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.accent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ev.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(relativeUpcomingLabel(for: ev.startsAt))
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.sage)
                                }
                                Spacer()
                                Text(ev.startsAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Button {
                                    UsTwoHaptics.light()
                                    openEditEventEditor(ev)
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Sửa \(ev.title)")
                                Button {
                                    UsTwoHaptics.light()
                                    pendingDeleteEvent = ev
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xóa \(ev.title)")
                            }
                            .padding(.vertical, 6)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func openNewEventEditor(defaultDate: Date, isAnniversary: Bool = false) {
        editingEvent = nil
        newEventTitle = ""
        newEventNote = ""
        newEventPlace = ""
        newEventDate = defaultDate
        newEventIsImportant = isAnniversary
        showAddEventSheet = true
    }

    private func openEditEventEditor(_ ev: CalendarEventItem) {
        editingEvent = ev
        newEventTitle = ev.title
        newEventNote = ev.notes ?? ""
        newEventPlace = ev.placeName ?? ""
        newEventDate = ev.startsAt
        newEventIsImportant = (ev.eventKind == "anniversary")
        showAddEventSheet = true
    }

    private func shortCalendarTag(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 8 { return trimmed }
        return String(trimmed.prefix(7))
    }

    private func relativeUpcomingLabel(for date: Date) -> String {
        let diff = date.timeIntervalSince(env.clock.now)
        if diff <= 3600 {
            let mins = max(1, Int(diff / 60))
            return "Còn \(mins) phút"
        }
        if diff < 86400 && gregorianCal.isDate(date, inSameDayAs: env.clock.now) {
            let hrs = max(1, Int(diff / 3600))
            return "Hôm nay · Còn \(hrs) giờ"
        }
        let todayStart = gregorianCal.startOfDay(for: env.clock.now)
        let targetStart = gregorianCal.startOfDay(for: date)
        let days = max(0, gregorianCal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 0)
        if days == 1 { return "Ngày mai" }
        return "Còn \(days) ngày"
    }

    private var addEventSheet: some View {
        let isEditing = editingEvent != nil
        let suggestions = [
            "Ngày chính thức yêu",
            "Lần đầu gặp nhau",
            "Ngày tỏ tình",
            "Chuyến đi đầu tiên",
            "Ngày cầu hôn"
        ]
        return NavigationStack {
            Form {
                Section("Loại sự kiện") {
                    Picker("Loại", selection: $newEventIsImportant) {
                        Text("Ghi chú lịch").tag(false)
                        Text("Ngày kỷ niệm").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                Section(
                    header: Text(newEventIsImportant ? "Thông tin ngày kỷ niệm" : "Ngày & Nội dung"),
                    footer: Text(newEventIsImportant
                        ? "Tự động lặp lại mỗi năm trên lịch, tự đếm số ngày đã qua và nhắc lúc 9:00 sáng hằng năm."
                        : "Hiển thị trên lịch chung và nhắc trước 15 phút.")
                ) {
                    TextField(newEventIsImportant ? "VD: Ngày chính thức yêu" : "Tên sự kiện hoặc ghi chú", text: $newEventTitle)

                    if newEventIsImportant {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(suggestions, id: \.self) { chip in
                                    Button(chip) {
                                        UsTwoHaptics.light()
                                        newEventTitle = chip
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(newEventTitle == chip ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(newEventTitle == chip ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        DatePicker("Ngày kỷ niệm", selection: $newEventDate, displayedComponents: .date)
                    } else {
                        DatePicker("Thời gian", selection: $newEventDate)
                    }

                    TextField("Địa điểm", text: $newEventPlace)
                    TextField("Ghi chú", text: $newEventNote, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? "Chỉnh sửa" : (newEventIsImportant ? "Thêm ngày kỷ niệm" : "Ghi chú ngày"))
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Xong")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        editingEvent = nil
                        showAddEventSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        guard let cid = env.couple?.id, !newEventTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        let trimmedNote = newEventNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedPlace = newEventPlace.trimmingCharacters(in: .whitespaces)
                        let existing = editingEvent
                        let ev = CalendarEventItem(
                            id: existing?.id ?? UUID(),
                            title: newEventTitle.trimmingCharacters(in: .whitespaces),
                            notes: trimmedNote.isEmpty ? nil : trimmedNote,
                            placeName: trimmedPlace.isEmpty ? nil : trimmedPlace,
                            startsAt: newEventDate,
                            endsAt: newEventDate.addingTimeInterval(3600),
                            eventKind: newEventIsImportant ? "anniversary" : "reminder",
                            rsvpStatus: existing?.rsvpStatus ?? "accepted"
                        )
                        let previousEvents = events
                        if let idx = events.firstIndex(where: { $0.id == ev.id }) {
                            events[idx] = ev
                        } else {
                            events.append(ev)
                        }
                        selectedDate = newEventDate
                        displayedMonth = newEventDate
                        editingEvent = nil
                        showAddEventSheet = false
                        errorBanner = nil
                        Task {
                            do {
                                try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
                                env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
                                let scheduled = await env.notificationService.scheduleCalendarEventReminder(event: ev)
                                if ev.eventKind == "anniversary" {
                                    bannerMessage = scheduled
                                        ? "Đã lưu ngày kỷ niệm và bật nhắc tự động mỗi năm."
                                        : "Đã lưu ngày kỷ niệm lặp hằng năm lên lịch."
                                } else if scheduled {
                                    bannerMessage = isEditing
                                        ? "Đã cập nhật và hẹn nhắc lúc \(ev.startsAt.formatted(date: .omitted, time: .shortened))."
                                        : "Đã lưu và hẹn thông báo nhắc lúc \(ev.startsAt.formatted(date: .omitted, time: .shortened))."
                                } else if ev.startsAt > env.clock.now {
                                    bannerMessage = "Đã lưu lên lịch. Hãy bật quyền Thông báo trong Cài đặt iPhone để nhận nhắc nhở."
                                } else {
                                    bannerMessage = isEditing ? "Đã cập nhật ghi chú lịch." : "Đã lưu ghi chú lên lịch chung."
                                }
                            } catch {
                                events = previousEvents
                                errorBanner = "Chưa lưu được sự kiện lên lịch: \(error.localizedDescription)"
                            }
                        }
                    }
                    .disabled(newEventTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func editListItemSheet(_ item: SharedListItem) -> some View {
        NavigationStack {
            Form {
                Section("Chỉnh sửa mục") {
                    TextField("Tên quán, phim hoặc món quà", text: $editListTitle)
                    Picker("Phân loại", selection: $editListCategory) {
                        Text("Ăn uống").tag("eat")
                        Text("Đi chơi").tag("play")
                        Text("Phim hay").tag("movie")
                        Text("Quà tặng").tag("gift")
                    }
                    TextField("Ghi chú thêm", text: $editListNote, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("Sửa danh sách")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { editingListItem = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let trimmed = editListTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let cid = env.couple?.id, !trimmed.isEmpty else { return }
                        let trimmedNote = editListNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        let updated = SharedListItem(
                            id: item.id,
                            category: editListCategory,
                            title: trimmed,
                            note: trimmedNote.isEmpty ? nil : trimmedNote,
                            isCompleted: item.isCompleted
                        )
                        let backup = listItems
                        if let idx = listItems.firstIndex(where: { $0.id == item.id }) {
                            listItems[idx] = updated
                        }
                        editingListItem = nil
                        errorBanner = nil
                        Task {
                            do {
                                try await env.gateway.upsertSharedListItem(coupleId: cid, item: updated)
                                bannerMessage = "Đã cập nhật \"\(updated.title)\"."
                                UsTwoHaptics.light()
                            } catch {
                                listItems = backup
                                errorBanner = "Chưa cập nhật được mục danh sách: \(error.localizedDescription)"
                            }
                        }
                    }
                    .disabled(editListTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - U43 Shared Lists (Filter + Undo + Convert to Event + Bottom Quick-Add)

    private var listsSection: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    listFilterChip(code: "all", label: "Tất cả")
                    listFilterChip(code: "eat", label: "Ăn uống")
                    listFilterChip(code: "play", label: "Đi chơi")
                    listFilterChip(code: "movie", label: "Phim hay")
                    listFilterChip(code: "gift", label: "Quà tặng")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            if let undoItem = lastCompletedUndoItem {
                HStack {
                    Text("Đã hoàn thành \"\(undoItem.title)\"")
                        .font(.caption)
                    Spacer()
                    Button("Hoàn tác") {
                        toggleListItem(undoItem)
                        lastCompletedUndoItem = nil
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(UsTwoTheme.surfaceElevated)
            }

            ScrollView(showsIndicators: false) {
                if filteredListItems.isEmpty {
                    UsTwoEmptyStateView(
                        icon: "checklist",
                        title: "Danh sách đang trống",
                        subtitle: "Thêm quán ăn, bộ phim hoặc nơi muốn đi cùng nhau ở ô bên dưới."
                    )
                    .padding(.top, 36)
                } else {
                    LazyVStack(spacing: 0) {
                        Divider().overlay(UsTwoTheme.divider)
                        ForEach(filteredListItems) { item in
                            HStack(spacing: 12) {
                                Button {
                                    toggleListItem(item)
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(item.isCompleted ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                                        .frame(width: 34, height: 34)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.body)
                                        .strikethrough(item.isCompleted)
                                        .foregroundStyle(item.isCompleted ? UsTwoTheme.textSecondary : UsTwoTheme.textPrimary)
                                    let sub = [categoryLabelVi(item.category), item.note]
                                        .compactMap { s -> String? in
                                            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                                            return t
                                        }
                                        .joined(separator: " · ")
                                    Text(sub)
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Button {
                                    UsTwoHaptics.light()
                                    editListTitle = item.title
                                    editListCategory = item.category
                                    editListNote = item.note ?? ""
                                    editingListItem = item
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 32, height: 36)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Sửa \(item.title)")

                                Button {
                                    editingEvent = nil
                                    newEventTitle = item.title
                                    newEventNote = item.note ?? ""
                                    newEventPlace = item.category == "eat" || item.category == "play" ? item.title : ""
                                    newEventDate = env.clock.now.addingTimeInterval(86400)
                                    showAddEventSheet = true
                                } label: {
                                    Image(systemName: "calendar.badge.plus")
                                        .font(.subheadline)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 34, height: 36)
                                }
                                .accessibilityLabel("Tạo lịch hẹn từ \(item.title)")

                                Button {
                                    UsTwoHaptics.light()
                                    pendingDeleteListItem = item
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 34, height: 36)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xóa \(item.title)")
                            }
                            .padding(.vertical, 6)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            // Bottom quick-add bar (U43)
            VStack(spacing: 8) {
                Divider().overlay(UsTwoTheme.divider)
                HStack(spacing: 8) {
                    Menu {
                        Button("Ăn uống") { newListCategory = "eat" }
                        Button("Đi chơi") { newListCategory = "play" }
                        Button("Phim hay") { newListCategory = "movie" }
                        Button("Quà tặng") { newListCategory = "gift" }
                    } label: {
                        Text(categoryLabelVi(newListCategory))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 38)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Capsule())
                    }

                    TextField("Thêm quán, phim hoặc món quà...", text: $newListTitle)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))

                    Button("Thêm") {
                        addListItem()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                    .disabled(newListTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }
            .background(UsTwoTheme.background)
        }
    }

    private func listFilterChip(code: String, label: String) -> some View {
        Button {
            listCategoryFilter = code
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(listCategoryFilter == code ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(listCategoryFilter == code ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - U44 Shared Fund (Separate Deposit / Expense + Formatted VND + Validation)

    private var fundSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Số dư quỹ chung")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Text(formatVND(fundBalanceVnd))
                        .font(UsTwoTheme.editorialDisplay(34))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text("Sổ ghi chép thủ công cho hai người, không liên kết tài khoản ngân hàng.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    HStack(spacing: 10) {
                        Button {
                            newFundAmount = ""
                            newFundNote = ""
                            fundValidationError = nil
                            fundSheetType = "deposit"
                        } label: {
                            Text("Thêm thu")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        Button {
                            newFundAmount = ""
                            newFundNote = ""
                            fundValidationError = nil
                            fundSheetType = "expense"
                        } label: {
                            Text("Ghi chi")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(.top, 6)
                }
                .usTwoCard(cornerRadius: 16)

                VStack(alignment: .leading, spacing: 0) {
                    Text("Ghi chép gần đây")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .textCase(.uppercase)
                        .padding(.bottom, 8)

                    if fundEntries.isEmpty {
                        Text("Chưa có khoản thu hoặc chi nào.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.vertical, 12)
                    } else {
                        Divider().overlay(UsTwoTheme.divider)
                        ForEach(fundEntries) { e in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(e.note ?? e.category)
                                        .font(.body)
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(e.entryDate.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                Text("\(e.entryType == "deposit" ? "+" : "-")\(formatVND(e.amountVnd))")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(e.entryType == "deposit" ? UsTwoTheme.sage : UsTwoTheme.textPrimary)
                            }
                            .padding(.vertical, 12)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func fundEntrySheet(type: String) -> some View {
        NavigationStack {
            Form {
                Section(type == "deposit" ? "Khoản đóng quỹ (+)" : "Khoản chi tiêu (-)") {
                    TextField("Số tiền (VND, VD: 120000)", text: $newFundAmount)
                        .keyboardType(.numberPad)
                    TextField("Ghi chú (VD: Cà phê Tây Hồ)", text: $newFundNote)
                    if let err = fundValidationError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            }
            .navigationTitle(type == "deposit" ? "Thêm thu" : "Ghi chi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { fundSheetType = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let digitsOnly = newFundAmount.filter(\.isNumber)
                        guard let amt = Int64(digitsOnly), amt > 0 else {
                            fundValidationError = "Vui lòng nhập số tiền lớn hơn 0."
                            return
                        }
                        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
                        let entry = SharedFundEntryItem(
                            id: UUID(),
                            recordedBy: uid,
                            entryType: type,
                            amountVnd: amt,
                            category: "Hẹn hò",
                            note: newFundNote.trimmingCharacters(in: .whitespaces).isEmpty ? nil : newFundNote.trimmingCharacters(in: .whitespaces),
                            entryDate: env.clock.now
                        )
                        fundEntries.insert(entry, at: 0)
                        fundSheetType = nil
                        Task { try? await env.gateway.addFundEntry(coupleId: cid, entry: entry) }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - U45 Recap (Real Date-Range Filter + Hide Location + Preview Before Share)

    private var recapSection: some View {
        let cutoff = recapDateWindowStart
        let scopedMoments = env.moments.filter { $0.createdAt >= cutoff }
        let scopedEvents = events.filter { $0.startsAt >= cutoff }
        let completedListCount = listItems.filter(\.isCompleted).count

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Khoảng thời gian", selection: $recapRange) {
                    ForEach(RecapRange.allCases) { r in Text(r.rawValue).tag(r) }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Tổng kết \(recapRange.rawValue.lowercased())")
                        .font(UsTwoTheme.editorialTitle(22))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text("Chỉ tổng hợp từ khoảnh khắc, lịch hẹn và danh sách chung trong khoảng thời gian đã chọn. Không bao giờ đưa quỹ chung hay ghi chú riêng vào ảnh xuất.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    HStack(spacing: 10) {
                        recapMetric(value: "\(scopedMoments.count)", label: "Khoảnh khắc")
                        recapMetric(value: "\(scopedEvents.count)", label: "Lịch hẹn")
                        recapMetric(value: "\(completedListCount)", label: "Đã hoàn thành")
                    }

                    Toggle("Ẩn tên địa điểm khi xuất ảnh", isOn: $hideLocationInRecap)
                        .font(.subheadline)
                        .tint(UsTwoTheme.accent)

                    UsTwoPrimaryButton("Tạo ảnh xem trước") {
                        exportedRecapImage = renderRecapCard(
                            momentsCount: scopedMoments.count,
                            events: scopedEvents,
                            completedCount: completedListCount
                        )
                    }
                }
                .usTwoCard(cornerRadius: 16)

                if let img = exportedRecapImage {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Xem trước trước khi chia sẻ")
                            .font(.subheadline.weight(.semibold))
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                        ShareLink(item: Image(uiImage: img), preview: SharePreview("Tổng kết UsTwo", image: Image(uiImage: img))) {
                            Text("Chia sẻ hoặc lưu ảnh")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .usTwoCard(cornerRadius: 16)
                }
            }
            .padding(16)
        }
    }

    private func recapMetric(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(UsTwoTheme.editorialTitle(24))
                .monospacedDigit()
                .foregroundStyle(UsTwoTheme.accent)
            Text(label)
                .font(.caption2)
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(UsTwoTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Helpers

    private func toggleListItem(_ target: SharedListItem) {
        guard let idx = listItems.firstIndex(where: { $0.id == target.id }) else { return }
        let previous = listItems[idx]
        listItems[idx].isCompleted.toggle()
        let updated = listItems[idx]
        if updated.isCompleted {
            lastCompletedUndoItem = updated
        }
        errorBanner = nil
        if let cid = env.couple?.id {
            Task {
                do {
                    try await env.gateway.upsertSharedListItem(coupleId: cid, item: updated)
                } catch {
                    if let curIdx = listItems.firstIndex(where: { $0.id == previous.id }) {
                        listItems[curIdx] = previous
                    }
                    errorBanner = "Chưa cập nhật được mục danh sách: \(error.localizedDescription)"
                }
            }
        }
    }

    private func addListItem() {
        let title = newListTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cid = env.couple?.id, !title.isEmpty else { return }
        let item = SharedListItem(id: UUID(), category: newListCategory, title: title, note: nil, isCompleted: false)
        listItems.insert(item, at: 0)
        newListTitle = ""
        errorBanner = nil
        Task {
            do {
                try await env.gateway.upsertSharedListItem(coupleId: cid, item: item)
            } catch {
                listItems.removeAll { $0.id == item.id }
                errorBanner = "Chưa thêm được vào danh sách: \(error.localizedDescription)"
            }
        }
    }

    private func updateRSVP(event: CalendarEventItem, status: String) async {
        do {
            try await env.gateway.updateCalendarRSVP(eventId: event.id, status: status)
            if let idx = events.firstIndex(where: { $0.id == event.id }) {
                events[idx].rsvpStatus = status
            }
            bannerMessage = status == "accepted" ? "Đã xác nhận lịch hẹn." : "Đã gửi đề xuất đổi giờ."
        } catch {
            bannerMessage = error.localizedDescription
        }
    }

    private func rsvpLabelVi(_ status: String) -> String {
        switch status {
        case "accepted": return "Đã đồng ý"
        case "reschedule_requested": return "Đề xuất giờ khác"
        default: return "Chờ xác nhận"
        }
    }

    private func categoryLabelVi(_ code: String) -> String {
        switch code {
        case "eat": return "Ăn uống"
        case "play": return "Đi chơi"
        case "movie": return "Phim hay"
        case "gift": return "Quà tặng"
        default: return "Khác"
        }
    }

    private func formatVND(_ amount: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        let str = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "\(str) đ"
    }

    private func renderRecapCard(momentsCount: Int, events: [CalendarEventItem], completedCount: Int) -> UIImage {
        let size = CGSize(width: 1080, height: 1350)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor(red: 0.988, green: 0.980, blue: 0.969, alpha: 1).setFill() // #FCFAF7
            ctx.fill(CGRect(origin: .zero, size: size))
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(descriptor: UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle).withDesign(.serif) ?? UIFontDescriptor(), size: 60),
                .foregroundColor: UIColor(red: 0.584, green: 0.216, blue: 0.278, alpha: 1) // #953747
            ]
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 38, weight: .regular),
                .foregroundColor: UIColor(red: 0.133, green: 0.129, blue: 0.122, alpha: 1) // #22211F
            ]
            "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)".draw(at: CGPoint(x: 90, y: 140), withAttributes: titleAttrs)
            "Tổng kết \(recapRange.rawValue.lowercased())".draw(at: CGPoint(x: 90, y: 240), withAttributes: bodyAttrs)
            "• \(momentsCount) khoảnh khắc đã lưu".draw(at: CGPoint(x: 90, y: 380), withAttributes: bodyAttrs)
            "• \(events.count) lịch hẹn chung".draw(at: CGPoint(x: 90, y: 460), withAttributes: bodyAttrs)
            "• \(completedCount) mục trong danh sách hoàn thành".draw(at: CGPoint(x: 90, y: 540), withAttributes: bodyAttrs)
            if !hideLocationInRecap, let place = events.compactMap(\.placeName).first {
                "• Điểm hẹn nổi bật: \(place)".draw(at: CGPoint(x: 90, y: 620), withAttributes: bodyAttrs)
            }
        }
    }

    private func deleteEvent(_ ev: CalendarEventItem) async {
        let backup = events
        events.removeAll { $0.id == ev.id }
        env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
        errorBanner = nil
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            bannerMessage = "Đã xóa \"\(ev.title)\"."
            UsTwoHaptics.light()
        } catch {
            events = backup
            errorBanner = "Chưa xóa được ghi chú lịch: \(error.localizedDescription)"
        }
    }

    private func deleteListItem(_ item: SharedListItem) async {
        let backup = listItems
        listItems.removeAll { $0.id == item.id }
        errorBanner = nil
        do {
            try await env.gateway.deleteSharedListItem(id: item.id)
            bannerMessage = "Đã xóa \"\(item.title)\"."
            UsTwoHaptics.light()
        } catch {
            listItems = backup
            errorBanner = "Chưa xóa được mục danh sách: \(error.localizedDescription)"
        }
    }

    private func loadAll() async {
        guard let cid = env.couple?.id else { return }
        events = (try? await env.gateway.fetchCalendarEvents(coupleId: cid)) ?? []
        listItems = (try? await env.gateway.fetchSharedLists(coupleId: cid)) ?? []
        fundEntries = (try? await env.gateway.fetchSharedFund(coupleId: cid)) ?? []
        await env.notificationService.syncCalendarEventReminders(events)
    }
}
