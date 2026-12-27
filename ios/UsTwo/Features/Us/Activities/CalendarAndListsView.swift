import SwiftUI
import UIKit

/// U42–U45 — Lịch chung, Danh sách, Quỹ chung & Tổng kết
/// - Lịch: upcoming events first, real RSVP actions (Đồng ý / Đề xuất giờ khác), add form in + sheet.
/// - Danh sách: category filter, quick-add bar at bottom, undo complete, convert item to calendar event.
/// - Quỹ chung: Vietnamese "120.000 đ" formatting, separate Thêm thu / Ghi chi buttons, inline validation for <= 0.
/// - Tổng kết: REAL date-range filtering (Tuần / Tháng / Năm), optional hide-location toggle, preview before share, never mixes fund/private notes.
public struct CalendarAndListsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var monthTitleSize = 19
    @State private var tab = 0
    @State private var events: [CalendarEventItem] = []
    @State private var isLoadingCalendar = false
    @State private var hasLoadedCalendar = false
    @State private var calendarLoadError: String?
    @State private var listItems: [SharedListItem] = []
    @State private var fundEntries: [SharedFundEntryItem] = []

    // Calendar interactive month grid + important dates/notes
    @State private var displayedMonth = Date()
    @State private var selectedDate = Date()
    @State private var hasInitializedCalendarDate = false
    @State private var showMonthPicker = false
    @State private var showAddEventSheet = false
    @State private var editingEvent: CalendarEventItem?
    @State private var newEventDraftID = UUID()
    @State private var isSavingLegacyEvent = false
    @State private var legacyEventSaveError: String?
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
            CalendarDesignTokens.background.ignoresSafeArea()

            VStack(spacing: 0) {
                CalendarSegmentedControl(selection: $tab, options: ["Lịch", "Danh sách"], reduceMotion: reduceMotion)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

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
        .toolbarBackground(CalendarDesignTokens.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .tint(CalendarDesignTokens.primary)
        .toolbar {
            if tab == 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        openNewEventEditor(defaultDate: selectedDate)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 21, weight: .regular))
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Thêm sự kiện")
                }
            }
        }
        .sheet(isPresented: $showAddEventSheet) {
            if editingEvent == nil {
                CalendarEventEditorSheet(
                    eventID: newEventDraftID,
                    defaultDate: newEventDate,
                    timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    now: env.clock.now,
                    initialTitle: newEventTitle,
                    initialPlaceName: newEventPlace,
                    initialNotes: newEventNote,
                    isAnniversary: newEventIsImportant,
                    onSave: { event in try await saveCalendarEvent(event) },
                    onSaved: handleCreatedCalendarEvent
                )
            } else {
                legacyEventEditorSheet
            }
        }
        .sheet(isPresented: $showMonthPicker) {
            let currentYear = gregorianCal.component(.year, from: env.clock.now)
            CalendarMonthYearPickerSheet(
                date: displayedMonth,
                timeZone: gregorianCal.timeZone,
                yearRange: (currentYear - 20)...(currentYear + 20)
            ) { month, year in
                selectMonth(month, year: year)
            }
        }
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
        .task {
            if !hasInitializedCalendarDate {
                hasInitializedCalendarDate = true
                displayedMonth = env.clock.now
                selectedDate = env.clock.now
            }
            await loadAll()
        }
        .preferredColorScheme(.light)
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
        let isLeapDay = md.month == 2 && md.day == 29
        let currentDay = isLeapDay && !CalendarDateMath.isLeapYear(year) ? 28 : (md.day ?? 1)
        var comps = DateComponents(year: year, month: md.month, day: currentDay)
        if let candidate = cal.date(from: comps), candidate >= today {
            return max(0, cal.dateComponents([.day], from: today, to: candidate).day ?? 0)
        }
        comps.year = year + 1
        if isLeapDay && !CalendarDateMath.isLeapYear(year + 1) { comps.day = 28 }
        if let nextYear = cal.date(from: comps) {
            return max(0, cal.dateComponents([.day], from: today, to: nextYear).day ?? 0)
        }
        return 0
    }

    private func annualSubtitle(for ev: CalendarEventItem) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = gregorianCal.timeZone
        fmt.dateFormat = "dd/MM/yyyy"
        return fmt.string(from: ev.startsAt)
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
        let trailingBlanks = (7 - cells.count % 7) % 7
        cells.append(contentsOf: Array(repeating: nil, count: trailingBlanks))
        return cells
    }

    private func monthTitle(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "'Tháng' M, yyyy"
        return fmt.string(from: date)
    }

    private var calendarSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                if !env.syncEngine.isOnline {
                    calendarStatusMessage(
                        symbol: "wifi.slash",
                        text: hasLoadedCalendar ? "Ngoại tuyến · đang giữ lịch đã tải." : "Đang ngoại tuyến · lịch chưa tải được.",
                        canRetry: calendarLoadError != nil
                    )
                } else if calendarLoadError != nil && hasLoadedCalendar {
                    calendarStatusMessage(
                        symbol: "arrow.clockwise.circle",
                        text: "Chưa đồng bộ lại lịch. Dữ liệu đã tải vẫn được giữ.",
                        canRetry: true
                    )
                }

                calendarMonthHeader

                if isLoadingCalendar && !hasLoadedCalendar {
                    calendarLoadingPlaceholder
                } else if let calendarLoadError, !hasLoadedCalendar {
                    calendarLoadFailure(calendarLoadError)
                } else {
                    calendarMonthGrid
                    selectedDayAgenda
                    annualAnniversarySection
                    upcomingEventsSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .refreshable { await refreshCalendarEvents() }
        .background(CalendarDesignTokens.background)
    }

    private var calendarMonthHeader: some View {
        let cal = gregorianCal
        let isCurrentMonth = cal.isDate(displayedMonth, equalTo: env.clock.now, toGranularity: .month)

        return VStack(spacing: 2) {
            HStack(spacing: 0) {
                Button { navigateMonth(by: -1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tháng trước")

                Spacer(minLength: 8)

                Button { showMonthPicker = true } label: {
                    Text(monthTitle(displayedMonth))
                        .font(.system(size: monthTitleSize, weight: .semibold))
                        .foregroundStyle(CalendarDesignTokens.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chọn tháng, \(monthTitle(displayedMonth))")

                Spacer(minLength: 8)

                Button { navigateMonth(by: 1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tháng sau")
            }

            if !isCurrentMonth {
                HStack {
                    Spacer()
                    Button("Hôm nay", action: selectToday)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(minHeight: 40)
                }
            }
        }
        .padding(.top, 8)
    }

    private var calendarMonthGrid: some View {
        let cal = gregorianCal
        let labels = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let cells = monthGridDays(for: displayedMonth)

        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(labels, id: \.self) { label in
                    Text(label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
            }

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, optionalDate in
                    if let date = optionalDate {
                        CalendarDayCell(
                            day: cal.component(.day, from: date),
                            isSelected: cal.isDate(date, inSameDayAs: selectedDate),
                            isToday: cal.isDate(date, inSameDayAs: env.clock.now),
                            markerColors: calendarMarkerColors(on: date),
                            accessibilityLabel: calendarDayAccessibilityLabel(date)
                        ) {
                            UsTwoHaptics.light()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.82)) {
                                selectedDate = date
                            }
                        }
                    } else {
                        Color.clear.frame(minHeight: 48).accessibilityHidden(true)
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 4) {
                calendarMarkerLegend(color: CalendarDesignTokens.primary, title: "Kỷ niệm")
                calendarMarkerLegend(color: Color(red: 0.70, green: 0.49, blue: 0.32), title: "Sinh nhật")
                calendarMarkerLegend(color: CalendarDesignTokens.success, title: "Lịch hẹn")
                calendarMarkerLegend(color: Color(red: 0.72, green: 0.43, blue: 0.08), title: "Ngày lễ")
            }
            .padding(.top, 2)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    guard abs(value.translation.width) > 64,
                          abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                    navigateMonth(by: value.translation.width < 0 ? 1 : -1)
                }
        )
    }

    private var selectedDayAgenda: some View {
        let daySpecials = specialMarkers(on: selectedDate)
        let dayHolidays = holidays(on: selectedDate)
        let dayEvents = events(on: selectedDate)

        return VStack(alignment: .leading, spacing: 0) {
            CalendarDesignTokens.divider.frame(height: 1).padding(.bottom, 18)
            Text(selectedDayTitle(selectedDate))
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(CalendarDesignTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Âm lịch · \(lunarLabel(for: selectedDate))")
                .font(.subheadline)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
                .padding(.top, 5)
                .padding(.bottom, 12)

            ForEach(daySpecials) { special in
                HStack(spacing: 12) {
                    Image(systemName: special.icon)
                        .font(.system(size: 20))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(special.title).font(.body.weight(.medium)).foregroundStyle(CalendarDesignTokens.textPrimary)
                        Text(special.subtitle).font(.subheadline).foregroundStyle(CalendarDesignTokens.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
            }

            ForEach(dayHolidays) { holiday in
                HStack(spacing: 12) {
                    Image(systemName: holiday.symbolName)
                        .font(.system(size: 20))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(holiday.title).font(.body.weight(.medium)).foregroundStyle(CalendarDesignTokens.textPrimary)
                        Text(holiday.subtitle).font(.subheadline).foregroundStyle(CalendarDesignTokens.textSecondary)
                    }
                    Spacer(minLength: 8)
                    Button("Lên lịch") { openNewEventEditor(defaultDate: selectedDate) }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CalendarDesignTokens.primary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityElement(children: .contain)
            }

            if dayEvents.isEmpty && daySpecials.isEmpty && dayHolidays.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "calendar")
                        .font(.system(size: 22))
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                    Text(gregorianCal.isDate(selectedDate, inSameDayAs: env.clock.now)
                         ? "Hôm nay hai đứa chưa có kế hoạch."
                         : "Chưa có sự kiện trong ngày này.")
                        .font(.body)
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                }
                .padding(.vertical, 14)
            } else {
                ForEach(dayEvents) { event in
                    CalendarEventAgendaRow(
                        event: event,
                        timeZone: TimeZone(identifier: event.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? gregorianCal.timeZone,
                        onOpen: { openEditEventEditor(event) },
                        onEdit: { openEditEventEditor(event) },
                        onDelete: { pendingDeleteEvent = event },
                        supportingText: event.eventKind == "anniversary"
                            ? "\(annualSubtitle(for: event)) · \(annualCountdownLabel(for: event.startsAt))"
                            : nil,
                        onRSVP: { status in Task { await updateRSVP(event: event, status: status) } }
                    )
                    Divider().overlay(CalendarDesignTokens.divider)
                }
            }

            Button { openNewEventEditor(defaultDate: selectedDate) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.system(size: 20))
                    Text("Thêm sự kiện").font(.body.weight(.medium))
                    Spacer()
                }
                .foregroundStyle(CalendarDesignTokens.primary)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    private var annualAnniversarySection: some View {
        let anniversaries = events
            .filter { $0.eventKind == "anniversary" }
            .sorted { daysUntilNextAnnual(of: $0.startsAt) < daysUntilNextAnnual(of: $1.startsAt) }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Kỷ niệm hằng năm")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                Spacer()
                Button {
                    openNewEventEditor(defaultDate: selectedDate, isAnniversary: true)
                } label: {
                    Label("Thêm kỷ niệm", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CalendarDesignTokens.primary)
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }

            if anniversaries.isEmpty {
                Text("Lưu ngày yêu, lần đầu gặp nhau hoặc chuyến đi đầu tiên để theo dõi mỗi năm.")
                    .font(.subheadline)
                    .foregroundStyle(CalendarDesignTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                ForEach(anniversaries) { event in
                    CalendarEventAgendaRow(
                        event: event,
                        timeZone: TimeZone(identifier: event.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? gregorianCal.timeZone,
                        onOpen: { openEditEventEditor(event) },
                        onEdit: { openEditEventEditor(event) },
                        onDelete: { pendingDeleteEvent = event },
                        supportingText: "\(annualSubtitle(for: event)) · \(annualCountdownLabel(for: event.startsAt))"
                    )
                    Divider().overlay(CalendarDesignTokens.divider)
                }
            }
        }
        .padding(.top, 2)
    }

    private var upcomingEventsSection: some View {
        let upcoming = events
            .filter { $0.eventKind != "anniversary" && $0.startsAt > env.clock.now }
            .sorted { $0.startsAt < $1.startsAt }

        return Group {
            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sắp tới")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(CalendarDesignTokens.textPrimary)
                    ForEach(upcoming) { event in
                        CalendarEventAgendaRow(
                            event: event,
                            timeZone: TimeZone(identifier: event.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? gregorianCal.timeZone,
                            onOpen: { openEditEventEditor(event) },
                            onEdit: { openEditEventEditor(event) },
                            onDelete: { pendingDeleteEvent = event },
                            onRSVP: { status in Task { await updateRSVP(event: event, status: status) } }
                        )
                        Divider().overlay(CalendarDesignTokens.divider)
                    }
                }
            }
        }
    }

    private var calendarLoadingPlaceholder: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(CalendarDesignTokens.segmentedBackground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
                ForEach(0..<monthGridDays(for: displayedMonth).count, id: \.self) { index in
                    Circle()
                        .fill(CalendarDesignTokens.segmentedBackground.opacity(index.isMultiple(of: 4) ? 0.85 : 0.50))
                        .frame(width: 38, height: 38)
                        .frame(maxWidth: .infinity)
                }
            }
            CalendarDesignTokens.divider.frame(height: 1).padding(.top, 12)
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(CalendarDesignTokens.segmentedBackground)
                        .frame(width: 54, height: 14)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(CalendarDesignTokens.segmentedBackground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                }
                .frame(height: 44)
            }
        }
        .padding(.vertical, 10)
        .accessibilityLabel("Đang tải lịch")
    }

    private func calendarLoadFailure(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "exclamationmark.arrow.circlepath")
                .font(.title3)
                .foregroundStyle(CalendarDesignTokens.primary)
            Text("Chưa tải được lịch")
                .font(.body.weight(.semibold))
                .foregroundStyle(CalendarDesignTokens.textPrimary)
            Text(error)
                .font(.subheadline)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Thử lại") { Task { await refreshCalendarEvents() } }
                .font(.body.weight(.semibold))
                .foregroundStyle(CalendarDesignTokens.primary)
                .frame(minHeight: 44)
        }
        .padding(.vertical, 12)
    }

    private func calendarStatusMessage(symbol: String, text: String, canRetry: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.caption.weight(.semibold))
            Text(text).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if canRetry {
                Button("Thử lại") { Task { await refreshCalendarEvents() } }
                    .font(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(CalendarDesignTokens.textSecondary)
    }

    private func calendarMarkerColors(on day: Date) -> [Color] {
        let specials = specialMarkers(on: day)
        let dayEvents = events(on: day)
        let dayHolidays = holidays(on: day)
        var colors: [Color] = []
        if specials.contains(where: { $0.id == "anniversary" }) || dayEvents.contains(where: { $0.eventKind == "anniversary" }) {
            colors.append(CalendarDesignTokens.primary)
        }
        if specials.contains(where: { $0.id != "anniversary" }) {
            colors.append(Color(red: 0.70, green: 0.49, blue: 0.32))
        }
        if dayEvents.contains(where: { $0.eventKind != "anniversary" }) {
            colors.append(CalendarDesignTokens.success)
        }
        if !dayHolidays.isEmpty {
            colors.append(Color(red: 0.72, green: 0.43, blue: 0.08))
        }
        return Array(colors.prefix(3))
    }

    private func calendarDayAccessibilityLabel(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = gregorianCal.timeZone
        formatter.dateFormat = "EEEE, d 'tháng' M, yyyy"
        var parts = [formatter.string(from: day)]
        if gregorianCal.isDate(day, inSameDayAs: env.clock.now) { parts.append("hôm nay") }
        if gregorianCal.isDate(day, inSameDayAs: selectedDate) { parts.append("đang chọn") }
        let specials = specialMarkers(on: day)
        let dayHolidays = holidays(on: day)
        let dayEvents = events(on: day)
        let names = specials.map { marker in
            "\(marker.id == "anniversary" ? "Kỷ niệm" : "Sinh nhật"): \(marker.title)"
        } + dayHolidays.map { "Ngày lễ: \($0.title)" } + dayEvents.map {
            "\($0.eventKind == "anniversary" ? "Kỷ niệm" : "Sự kiện"): \($0.title)"
        }
        if !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        if !dayEvents.isEmpty { parts.append("\(dayEvents.count) mục trong lịch") }
        return parts.joined(separator: ", ")
    }

    private func calendarMarkerLegend(color: Color, title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(title)
                .font(.caption)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func selectedDayTitle(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = gregorianCal.timeZone
        formatter.dateFormat = "EEEE, d 'tháng' M"
        return formatter.string(from: day)
    }

    private func navigateMonth(by offset: Int) {
        let cal = gregorianCal
        let components = cal.dateComponents([.year, .month], from: displayedMonth)
        guard let currentMonth = cal.date(from: DateComponents(year: components.year, month: components.month, day: 1)),
              let targetMonth = cal.date(byAdding: .month, value: offset, to: currentMonth),
              let dayRange = cal.range(of: .day, in: .month, for: targetMonth) else { return }
        let targetDay = min(cal.component(.day, from: selectedDate), dayRange.count)
        let targetDate = cal.date(byAdding: .day, value: targetDay - 1, to: targetMonth) ?? targetMonth
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
            displayedMonth = targetMonth
            selectedDate = targetDate
        }
    }

    private func selectMonth(_ month: Int, year: Int) {
        let cal = gregorianCal
        guard let targetMonth = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let dayRange = cal.range(of: .day, in: .month, for: targetMonth) else { return }
        let targetDay = min(cal.component(.day, from: selectedDate), dayRange.count)
        let targetDate = cal.date(byAdding: .day, value: targetDay - 1, to: targetMonth) ?? targetMonth
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            displayedMonth = targetMonth
            selectedDate = targetDate
        }
    }

    private func selectToday() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.84)) {
            displayedMonth = env.clock.now
            selectedDate = env.clock.now
        }
        UsTwoHaptics.light()
    }

    private func openNewEventEditor(defaultDate: Date, isAnniversary: Bool = false) {
        editingEvent = nil
        newEventDraftID = UUID()
        newEventTitle = ""
        newEventNote = ""
        newEventPlace = ""
        newEventDate = defaultDate
        newEventIsImportant = isAnniversary
        legacyEventSaveError = nil
        showAddEventSheet = true
    }

    private func openEditEventEditor(_ ev: CalendarEventItem) {
        editingEvent = ev
        newEventTitle = ev.title
        newEventNote = ev.notes ?? ""
        newEventPlace = ev.placeName ?? ""
        newEventDate = ev.startsAt
        newEventIsImportant = (ev.eventKind == "anniversary")
        legacyEventSaveError = nil
        showAddEventSheet = true
    }

    private func saveCalendarEvent(_ event: CalendarEventItem, isEditing: Bool = false) async throws -> Bool {
        guard let coupleId = env.couple?.id else { throw BackendError.forbidden("Không tìm thấy cặp đôi hiện tại.") }
        if isEditing {
            try await env.gateway.updateCalendarEvent(coupleId: coupleId, event: event)
        } else {
            try await env.gateway.addCalendarEvent(coupleId: coupleId, event: event)
        }
        let reminderScheduled = await env.notificationService.scheduleCalendarEventReminder(event: event)
        events.removeAll { $0.id == event.id }
        events.append(event)
        events.sort { $0.startsAt < $1.startsAt }
        selectedDate = event.startsAt
        displayedMonth = event.startsAt
        calendarLoadError = nil
        hasLoadedCalendar = true
        return reminderScheduled
    }

    private func handleCreatedCalendarEvent(_ event: CalendarEventItem, reminderScheduled: Bool) {
        errorBanner = nil
        if event.eventKind == "anniversary" {
            bannerMessage = reminderScheduled
                ? "Đã lưu kỷ niệm và bật nhắc hằng năm lúc 9:00."
                : "Đã lưu kỷ niệm lặp hằng năm. Chưa bật được thông báo nhắc."
        } else if reminderScheduled {
            bannerMessage = "Đã lưu và hẹn thông báo lúc \(event.startsAt.formatted(date: .omitted, time: .shortened))."
        } else if event.startsAt > env.clock.now {
            bannerMessage = "Đã lưu sự kiện. Chưa bật được thông báo nhắc; bạn có thể bật quyền trong Cài đặt iPhone."
        } else {
            bannerMessage = "Đã lưu sự kiện vào lịch chung."
        }
    }

    private func saveLegacyCalendarEvent() async {
        guard !isSavingLegacyEvent else { return }
        guard let coupleId = env.couple?.id else {
            legacyEventSaveError = "Không tìm thấy cặp đôi hiện tại. Hãy tải lại lịch rồi thử lại."
            return
        }
        let trimmedTitle = newEventTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, trimmedTitle.count <= 120 else {
            legacyEventSaveError = trimmedTitle.isEmpty ? "Bạn chưa nhập tên sự kiện." : "Tên sự kiện không được dài quá 120 ký tự."
            return
        }

        isSavingLegacyEvent = true
        legacyEventSaveError = nil
        defer { isSavingLegacyEvent = false }

        let existing = editingEvent
        let duration = existing.map { $0.endsAt.timeIntervalSince($0.startsAt) } ?? 3600
        let safeDuration = duration > 0 ? duration : 3600
        let trimmedNote = newEventNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPlace = newEventPlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let event = CalendarEventItem(
            id: existing?.id ?? newEventDraftID,
            title: trimmedTitle,
            notes: trimmedNote.isEmpty ? nil : trimmedNote,
            placeName: trimmedPlace.isEmpty ? nil : trimmedPlace,
            startsAt: newEventDate,
            endsAt: newEventDate.addingTimeInterval(safeDuration),
            eventKind: newEventIsImportant
                ? "anniversary"
                : (existing?.eventKind == "anniversary" ? "date" : (existing?.eventKind ?? "date")),
            rsvpStatus: existing?.rsvpStatus ?? "accepted",
            timeZoneIdentifier: existing?.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        )

        do {
            let reminderScheduled = try await saveCalendarEvent(event, isEditing: existing != nil)
            handleCreatedCalendarEvent(event, reminderScheduled: reminderScheduled)
            UsTwoHaptics.success()
            editingEvent = nil
            showAddEventSheet = false
        } catch {
            legacyEventSaveError = "Chưa lưu được sự kiện. Nội dung vẫn được giữ lại. \(error.localizedDescription)"
        }
    }

    private var legacyEventEditorSheet: some View {
        let isEditing = true
        let suggestions = [
            "Ngày chính thức yêu",
            "Lần đầu gặp nhau",
            "Ngày tỏ tình",
            "Chuyến đi đầu tiên",
            "Ngày cầu hôn"
        ]
        return NavigationStack {
            Form {
                if let legacyEventSaveError {
                    Section {
                        Text(legacyEventSaveError)
                            .font(.subheadline)
                            .foregroundStyle(CalendarDesignTokens.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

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
            .environment(\.calendar, gregorianCal)
            .environment(\.timeZone, gregorianCal.timeZone)
            .navigationTitle(isEditing ? "Chỉnh sửa" : (newEventIsImportant ? "Thêm ngày kỷ niệm" : "Ghi chú ngày"))
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Xong")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        guard !isSavingLegacyEvent else { return }
                        editingEvent = nil
                        showAddEventSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveLegacyCalendarEvent() }
                    } label: {
                        HStack(spacing: 6) {
                            if isSavingLegacyEvent { ProgressView() }
                            Text(isSavingLegacyEvent ? "Đang lưu…" : "Lưu")
                        }
                    }
                    .disabled(isSavingLegacyEvent || newEventTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.light)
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
                                    newEventDraftID = UUID()
                                    newEventTitle = item.title
                                    newEventNote = item.note ?? ""
                                    newEventPlace = item.category == "eat" || item.category == "play" ? item.title : ""
                                    newEventDate = env.clock.now.addingTimeInterval(86400)
                                    newEventIsImportant = false
                                    legacyEventSaveError = nil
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
        errorBanner = nil
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            events.removeAll { $0.id == ev.id }
            env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
            bannerMessage = "Đã xóa \"\(ev.title)\"."
            UsTwoHaptics.light()
        } catch {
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
        await refreshCalendarEvents()
        listItems = (try? await env.gateway.fetchSharedLists(coupleId: cid)) ?? []
        fundEntries = (try? await env.gateway.fetchSharedFund(coupleId: cid)) ?? []
    }

    private func refreshCalendarEvents() async {
        guard !isLoadingCalendar else { return }
        guard let coupleId = env.couple?.id else {
            calendarLoadError = "Không tìm thấy cặp đôi hiện tại. Hãy tải lại rồi thử lại."
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            let fetched = try await env.gateway.fetchCalendarEvents(coupleId: coupleId)
            events = fetched.sorted { $0.startsAt < $1.startsAt }
            hasLoadedCalendar = true
            calendarLoadError = nil
            await env.notificationService.syncCalendarEventReminders(events)
        } catch {
            calendarLoadError = error.localizedDescription
        }
    }
}
