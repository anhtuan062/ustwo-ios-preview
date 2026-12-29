import SwiftUI
import UIKit

/// U42–U45 — Lịch chung, quỹ chung và tổng kết.
/// Lịch dùng lịch tháng, mục cố định, chi tiết sự kiện và trình chỉnh sửa.
/// - Quỹ chung: Vietnamese "120.000 đ" formatting, separate Thêm thu / Ghi chi buttons, inline validation for <= 0.
/// - Tổng kết: REAL date-range filtering (Tuần / Tháng / Năm), optional hide-location toggle, preview before share, never mixes fund/private notes.
public struct CalendarAndListsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var monthTitleSize = 19
    @State private var events: [CalendarEventItem] = []
    @State private var isLoadingCalendar = false
    @State private var hasLoadedCalendar = false
    @State private var calendarLoadError: String?

    // Calendar interactive month grid + important dates/notes
    @State private var displayedMonth = Date()
    @State private var selectedDate = Date()
    @State private var hasInitializedCalendarDate = false
    @State private var showMonthPicker = false
    @State private var showAddEventSheet = false
    @State private var editingEvent: CalendarEventItem?
    @State private var newEventDraftID = UUID()
    @State private var newEventTitle = ""
    @State private var newEventNote = ""
    @State private var newEventPlace = ""
    @State private var newEventDate = Date()
    @State private var newEventIsImportant = true
    @State private var upcomingFilter: UpcomingFilter = .all

    @State private var bannerMessage: String?
    @State private var errorBanner: String?
    @State private var pendingDeleteEvent: CalendarEventItem?
    @State private var selectedCalendarEvent: CalendarEventItem?
    @State private var selectedCalendarSpecial: SpecialCalendarMarker?
    @State private var pendingCalendarEventEdit: CalendarEventItem?
    @State private var pendingCalendarEventDelete: CalendarEventItem?
    @State private var deletingEventIDs: Set<UUID> = []

    private enum UpcomingFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case events = "Sự kiện"
        case anniversaries = "Kỷ niệm"
        var id: String { rawValue }
    }

    public var body: some View {
        ZStack {
            CalendarDesignTokens.background.ignoresSafeArea()

            VStack(spacing: 0) {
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

                calendarSection
            }
        }
        .navigationTitle("Lịch chung")
        .navigationBarTitleDisplayMode(.large)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .toolbarBackground(CalendarDesignTokens.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .tint(CalendarDesignTokens.primary)
        .toolbar {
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
        .sheet(isPresented: $showAddEventSheet) {
            CalendarEventEditorSheet(
                eventID: editingEvent?.id ?? newEventDraftID,
                defaultDate: editingEvent?.startsAt ?? newEventDate,
                timeZoneIdentifier: editingEvent?.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                now: env.clock.now,
                initialTitle: editingEvent?.title ?? newEventTitle,
                initialPlaceName: editingEvent?.placeName ?? newEventPlace,
                initialNotes: editingEvent?.notes ?? newEventNote,
                isAnniversary: editingEvent.map { $0.eventKind == "anniversary" } ?? newEventIsImportant,
                initialEvent: editingEvent,
                onSave: { event in try await saveCalendarEvent(event, isEditing: editingEvent != nil) },
                onSaved: { event, reminderScheduled in
                    handleCreatedCalendarEvent(event, reminderScheduled: reminderScheduled)
                }
            )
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
        .sheet(item: $selectedCalendarEvent, onDismiss: handleCalendarDetailDismissal) { event in
            HomeCalendarEventDetailSheet(
                event: event,
                timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                occurrenceDate: event.eventKind == "anniversary" ? selectedDate : nil,
                onEdit: {
                    pendingCalendarEventEdit = event
                    selectedCalendarEvent = nil
                },
                onDelete: {
                    pendingCalendarEventDelete = event
                    selectedCalendarEvent = nil
                }
            )
        }
        .sheet(item: $selectedCalendarSpecial) { special in
            HomeCalendarEventDetailSheet(
                title: special.title,
                subtitle: special.subtitle,
                date: special.date,
                timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                counterDay: special.id == "anniversary" ? 1 : nil
            )
        }
        .confirmationDialog(
            pendingDeleteEvent?.eventKind == "anniversary" ? "Xóa ngày kỷ niệm?" : "Xóa sự kiện?",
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
                Text(ev.eventKind == "anniversary"
                    ? "\"\(ev.title)\" sẽ bị xóa khỏi lịch chung. Thông báo nhắc cho ngày kỷ niệm này cũng sẽ bị hủy."
                    : "\"\(ev.title)\" sẽ bị xóa khỏi lịch chung. Thông báo nhắc cho sự kiện này cũng sẽ bị hủy.")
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
        .onChange(of: env.calendarEventsSnapshot) { _, snapshot in
            guard let snapshot, !showAddEventSheet else { return }
            events = snapshot.filter { !deletingEventIDs.contains($0.id) }
            hasLoadedCalendar = true
            calendarLoadError = nil
        }
        .task(id: env.focusedCalendarEventId) {
            guard let eventId = env.focusedCalendarEventId, let coupleId = env.couple?.id else { return }
            do {
                let authorized = try await env.gateway.fetchCalendarEvents(coupleId: coupleId)
                guard !Task.isCancelled, env.focusedCalendarEventId == eventId, env.couple?.id == coupleId,
                      env.authRoute == .ready, env.appLock.isUnlocked else { return }
                if let event = authorized.first(where: { $0.id == eventId }) {
                    selectedDate = event.startsAt
                    displayedMonth = event.startsAt
                    selectedCalendarEvent = event
                } else {
                    env.selectedTab = .home
                    env.globalBannerMessage = "Lịch hẹn không còn khả dụng."
                }
                env.focusedCalendarEventId = nil
            } catch {
                guard !Task.isCancelled, env.focusedCalendarEventId == eventId else { return }
                env.focusedCalendarEventId = nil
                env.globalBannerMessage = "Chưa tải được lịch hẹn. Hãy thử lại khi có mạng."
            }
        }
        .onChange(of: showAddEventSheet) { wasPresented, isPresented in
            if wasPresented && !isPresented {
                Task { await refreshCalendarEvents() }
            }
        }
        .preferredColorScheme(.light)
    }

    // MARK: - Interactive Month Calendar + Birthdays + Anniversary + Important Date Notes

    private struct SpecialCalendarMarker: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let date: Date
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

    private func matchesAnnualDate(_ origin: Date, on day: Date) -> Bool {
        let cal = gregorianCal
        let target = cal.dateComponents([.year, .month, .day], from: day)
        let source = cal.dateComponents([.month, .day], from: origin)
        if source.month == target.month && source.day == target.day {
            return true
        }
        if source.month == 2 && source.day == 29,
           let targetYear = target.year,
           !CalendarDateMath.isLeapYear(targetYear) {
            return target.month == 2 && target.day == 28
        }
        return false
    }

    private func specialMarkers(on day: Date) -> [SpecialCalendarMarker] {
        var out: [SpecialCalendarMarker] = []

        if let start = env.couple?.startDate, matchesAnnualDate(start, on: day) {
            out.append(SpecialCalendarMarker(
                id: "anniversary",
                title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                subtitle: "Ngày bắt đầu · Chạm để xem chi tiết & kỷ niệm",
                date: start
            ))
        }
        if let selfBday = env.couple?.selfBirthday, matchesAnnualDate(selfBday, on: day) {
            out.append(SpecialCalendarMarker(
                id: "self_bday",
                title: "Sinh nhật \(env.selfDisplayLabel)",
                subtitle: "Tự động từ thông tin hai đứa",
                date: selfBday
            ))
        }
        if let partnerBday = env.couple?.partnerBirthday, matchesAnnualDate(partnerBday, on: day) {
            out.append(SpecialCalendarMarker(
                id: "partner_bday",
                title: "Sinh nhật \(env.partnerDisplayLabel)",
                subtitle: "Tự động từ thông tin hai đứa",
                date: partnerBday
            ))
        }
        return out
    }

    private func events(on day: Date) -> [CalendarEventItem] {
        let cal = gregorianCal
        return events.filter { ev in
            if ev.eventKind == "anniversary" {
                return matchesAnnualDate(ev.startsAt, on: day)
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

    private func nextAnnualOccurrenceDate(of origin: Date) -> Date {
        let cal = gregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let md = cal.dateComponents([.month, .day], from: origin)
        let year = cal.component(.year, from: today)
        let isLeapDay = md.month == 2 && md.day == 29
        let currentDay = isLeapDay && !CalendarDateMath.isLeapYear(year) ? 28 : (md.day ?? 1)
        var comps = DateComponents(year: year, month: md.month, day: currentDay)
        if let candidate = cal.date(from: comps), candidate >= today {
            return candidate
        }
        comps.year = year + 1
        if isLeapDay && !CalendarDateMath.isLeapYear(year + 1) { comps.day = 28 }
        return cal.date(from: comps) ?? today
    }

    private func daysUntilNextAnnual(of origin: Date) -> Int {
        let cal = gregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let next = nextAnnualOccurrenceDate(of: origin)
        return max(0, cal.dateComponents([.day], from: today, to: next).day ?? 0)
    }

    private func shortDayMonth(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = gregorianCal.timeZone
        fmt.dateFormat = "d 'thg' M"
        return fmt.string(from: date)
    }

    private func countdownLabel(to targetDate: Date) -> String {
        let cal = gregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let target = cal.startOfDay(for: targetDate)
        let left = max(0, cal.dateComponents([.day], from: today, to: target).day ?? 0)
        if left == 0 { return "Hôm nay" }
        if left == 1 { return "Ngày mai" }
        return "Còn \(left) ngày"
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
        fmt.timeZone = gregorianCal.timeZone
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
                            markers: calendarMarkers(on: date),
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    calendarMarkerLegend(symbol: "heart.fill", color: CalendarDesignTokens.primary, title: "Kỷ niệm")
                    calendarMarkerLegend(symbol: "calendar", color: CalendarDesignTokens.success, title: "Sự kiện")
                    calendarMarkerLegend(symbol: "sparkles", color: Color(red: 0.72, green: 0.43, blue: 0.08), title: "Lễ")
                }
            }
            .padding(.top, 1)
            .accessibilityLabel("Ký hiệu lịch: kỷ niệm, sự kiện và ngày lễ")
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
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)
            Text("Âm lịch · \(lunarLabel(for: selectedDate))")
                .font(.subheadline)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
                .padding(.top, 5)
                .padding(.bottom, 12)

            ForEach(daySpecials) { special in
                Button {
                    UsTwoHaptics.light()
                    selectedCalendarSpecial = special
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(special.title).font(.body.weight(.medium)).foregroundStyle(CalendarDesignTokens.textPrimary)
                            Text(special.subtitle).font(.subheadline).foregroundStyle(CalendarDesignTokens.textSecondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CalendarDesignTokens.textSecondary)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Kỷ niệm: \(special.title), \(special.subtitle). Chạm để xem chi tiết.")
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
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .accessibilityElement(children: .combine)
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
                    Button {
                        openNewEventEditor(defaultDate: selectedDate)
                    } label: {
                        Label("Thêm sự kiện cho ngày này", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .frame(minHeight: 40)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 14)
            } else {
                ForEach(dayEvents) { event in
                    CalendarEventAgendaRow(
                        event: event,
                        timeZone: TimeZone(identifier: event.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? gregorianCal.timeZone,
                        onOpen: { selectedCalendarEvent = event },
                        supportingText: event.eventKind == "anniversary"
                            ? "\(annualSubtitle(for: event)) · \(annualCountdownLabel(for: event.startsAt))"
                            : nil
                    )
                    Divider().overlay(CalendarDesignTokens.divider)
                }
            }

        }
        .padding(.top, 8)
    }

    private struct UpcomingCalendarEntry: Identifiable {
        let id: String
        let sortDate: Date
        let isAnniversary: Bool
        let event: CalendarEventItem?
        let special: SpecialCalendarMarker?
    }

    private var allUpcomingEntries: [UpcomingCalendarEntry] {
        var entries: [UpcomingCalendarEntry] = []

        for event in events {
            if event.eventKind == "anniversary" {
                let nextDate = nextAnnualOccurrenceDate(of: event.startsAt)
                entries.append(UpcomingCalendarEntry(
                    id: "ev-\(event.id.uuidString)",
                    sortDate: nextDate,
                    isAnniversary: true,
                    event: event,
                    special: nil
                ))
            } else if event.startsAt > env.clock.now {
                entries.append(UpcomingCalendarEntry(
                    id: "ev-\(event.id.uuidString)",
                    sortDate: event.startsAt,
                    isAnniversary: false,
                    event: event,
                    special: nil
                ))
            }
        }

        if let start = env.couple?.startDate {
            let nextDate = nextAnnualOccurrenceDate(of: start)
            entries.append(UpcomingCalendarEntry(
                id: "special-anniversary",
                sortDate: nextDate,
                isAnniversary: true,
                event: nil,
                special: SpecialCalendarMarker(
                    id: "anniversary",
                    title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                    subtitle: "Ngày bắt đầu · Chạm để xem chi tiết & kỷ niệm",
                    date: start
                )
            ))
        }
        if let selfBday = env.couple?.selfBirthday {
            let nextDate = nextAnnualOccurrenceDate(of: selfBday)
            entries.append(UpcomingCalendarEntry(
                id: "special-self-bday",
                sortDate: nextDate,
                isAnniversary: true,
                event: nil,
                special: SpecialCalendarMarker(
                    id: "self_bday",
                    title: "Sinh nhật \(env.selfDisplayLabel)",
                    subtitle: "Tự động từ thông tin hai đứa",
                    date: selfBday
                )
            ))
        }
        if let partnerBday = env.couple?.partnerBirthday {
            let nextDate = nextAnnualOccurrenceDate(of: partnerBday)
            entries.append(UpcomingCalendarEntry(
                id: "special-partner-bday",
                sortDate: nextDate,
                isAnniversary: true,
                event: nil,
                special: SpecialCalendarMarker(
                    id: "partner_bday",
                    title: "Sinh nhật \(env.partnerDisplayLabel)",
                    subtitle: "Tự động từ thông tin hai đứa",
                    date: partnerBday
                )
            ))
        }

        return entries.sorted { $0.sortDate < $1.sortDate }
    }

    private var upcomingEventsSection: some View {
        let allItems = allUpcomingEntries
        let filtered: [UpcomingCalendarEntry] = allItems.filter { entry in
            switch upcomingFilter {
            case .all: return true
            case .events: return !entry.isAnniversary
            case .anniversaries: return entry.isAnniversary
            }
        }

        return Group {
            if !allItems.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Sắp tới")
                            .font(.system(.title2, design: .serif, weight: .semibold))
                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(UpcomingFilter.allCases) { tab in
                                let active = upcomingFilter == tab
                                Button {
                                    UsTwoHaptics.light()
                                    upcomingFilter = tab
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.caption.weight(active ? .semibold : .medium))
                                        .foregroundStyle(active ? .white : CalendarDesignTokens.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(active ? CalendarDesignTokens.primary : CalendarDesignTokens.segmentedBackground, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if filtered.isEmpty {
                        Text(upcomingFilter == .events ? "Chưa có sự kiện hẹn hò sắp tới." : "Chưa có ngày kỷ niệm nào.")
                            .font(.subheadline)
                            .foregroundStyle(CalendarDesignTokens.textSecondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(filtered) { entry in
                            if let event = entry.event {
                                CalendarEventAgendaRow(
                                    event: event,
                                    timeZone: TimeZone(identifier: event.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? gregorianCal.timeZone,
                                    onOpen: {
                                        selectedDate = entry.sortDate
                                        displayedMonth = entry.sortDate
                                        selectedCalendarEvent = event
                                    },
                                    supportingText: event.eventKind == "anniversary" ? annualSubtitle(for: event) : nil,
                                    dateBadgeText: shortDayMonth(entry.sortDate),
                                    countdownBadgeText: countdownLabel(to: entry.sortDate)
                                )
                            } else if let special = entry.special {
                                Button {
                                    UsTwoHaptics.light()
                                    selectedDate = entry.sortDate
                                    displayedMonth = entry.sortDate
                                    selectedCalendarSpecial = special
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(shortDayMonth(entry.sortDate))
                                                .font(.caption.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(CalendarDesignTokens.primary)
                                            Text("Hằng năm")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(CalendarDesignTokens.textSecondary)
                                        }
                                        .frame(width: 66, alignment: .leading)

                                        Rectangle()
                                            .fill(CalendarDesignTokens.divider)
                                            .frame(width: 1, height: 42)

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "heart.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(CalendarDesignTokens.primary)
                                                Text(special.title)
                                                    .font(.body.weight(.medium))
                                                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                                                    .lineLimit(1)
                                                Spacer(minLength: 4)
                                                Text(countdownLabel(to: entry.sortDate))
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(CalendarDesignTokens.primary)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(CalendarDesignTokens.primarySoft, in: Capsule())
                                            }
                                            Text(special.subtitle)
                                                .font(.subheadline)
                                                .foregroundStyle(CalendarDesignTokens.textSecondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .center)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            Divider().overlay(CalendarDesignTokens.divider)
                        }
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

    private func calendarMarkers(on day: Date) -> [CalendarDayMarker] {
        let specials = specialMarkers(on: day)
        let dayEvents = events(on: day)
        let dayHolidays = holidays(on: day)
        var markers: [CalendarDayMarker] = []
        if !specials.isEmpty || dayEvents.contains(where: { $0.eventKind == "anniversary" }) {
            markers.append(CalendarDayMarker(id: "anniversary", symbol: "heart.fill", color: CalendarDesignTokens.primary))
        }
        if dayEvents.contains(where: { $0.eventKind != "anniversary" }) {
            markers.append(CalendarDayMarker(id: "event", symbol: "calendar", color: CalendarDesignTokens.success))
        }
        if !dayHolidays.isEmpty {
            markers.append(CalendarDayMarker(id: "holiday", symbol: "sparkles", color: Color(red: 0.72, green: 0.43, blue: 0.08)))
        }
        return markers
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
            "Kỷ niệm: \(marker.title)"
        } + dayHolidays.map { "Ngày lễ: \($0.title)" } + dayEvents.map {
            "\($0.eventKind == "anniversary" ? "Kỷ niệm" : "Sự kiện"): \($0.title)"
        }
        if !names.isEmpty { parts.append(names.joined(separator: ", ")) }
        if !dayEvents.isEmpty { parts.append("\(dayEvents.count) mục trong lịch") }
        return parts.joined(separator: ", ")
    }

    private func calendarMarkerLegend(symbol: String, color: Color, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
        }
        .frame(minHeight: 22, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func selectedDayTitle(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = gregorianCal.timeZone
        formatter.dateFormat = "EEEE, d 'tháng' M, yyyy"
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

    private func handleCalendarDetailDismissal() {
        if let event = pendingCalendarEventEdit {
            pendingCalendarEventEdit = nil
            openEditEventEditor(event)
        }
        if let event = pendingCalendarEventDelete {
            pendingCalendarEventDelete = nil
            pendingDeleteEvent = event
        }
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
        env.calendarEventsSnapshot = events
        let focusDate = event.eventKind == "anniversary" ? nextAnnualOccurrenceDate(of: event.startsAt) : event.startsAt
        selectedDate = focusDate
        displayedMonth = focusDate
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

    private func deleteEvent(_ ev: CalendarEventItem) async {
        guard !deletingEventIDs.contains(ev.id) else { return }
        deletingEventIDs.insert(ev.id)
        defer { deletingEventIDs.remove(ev.id) }
        errorBanner = nil
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            events.removeAll { $0.id == ev.id }
            env.calendarEventsSnapshot = events
            env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
            bannerMessage = ev.eventKind == "anniversary"
                ? "Đã xóa ngày kỷ niệm \"\(ev.title)\"."
                : "Đã xóa sự kiện \"\(ev.title)\"."
            UsTwoHaptics.light()
        } catch {
            errorBanner = "Chưa xóa được lịch. Thông báo nhắc vẫn được giữ: \(error.localizedDescription)"
            await refreshCalendarEvents()
        }
    }

    private func loadAll() async {
        await refreshCalendarEvents()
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
            env.calendarEventsSnapshot = events
            hasLoadedCalendar = true
            calendarLoadError = nil
            await env.notificationService.syncCalendarEventReminders(env.calendarEventsForLocalReminders(events))
        } catch {
            calendarLoadError = error.localizedDescription
        }
    }
}
