import SwiftUI
import UIKit

private struct SharedListToast: Identifiable {
    enum Action {
        case undo(SharedListItem)
        case revealCategory(String)
        case revealItem(category: String, id: UUID)
        case retryDelete(SharedListItem)
        case openCalendar(Date)
    }

    let id = UUID()
    let message: String
    let actionTitle: String?
    let action: Action?
    var isError = false
}

/// U42–U45 — Lịch chung, quỹ chung và tổng kết.
/// Lịch dùng lịch tháng, mục cố định, chi tiết sự kiện và trình chỉnh sửa.
/// - Quỹ chung: Vietnamese "120.000 đ" formatting, separate Thêm thu / Ghi chi buttons, inline validation for <= 0.
/// - Tổng kết: REAL date-range filtering (Tuần / Tháng / Năm), optional hide-location toggle, preview before share, never mixes fund/private notes.
public struct CalendarAndListsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var monthTitleSize = 19
    @State private var activeSegment = 0 // 0 = Lịch chung, 1 = Danh sách chung
    @State private var events: [CalendarEventItem] = []
    @State private var isLoadingCalendar = false
    @State private var hasLoadedCalendar = false
    @State private var calendarLoadError: String?
    @State private var listItems: [SharedListItem] = []
    @State private var isLoadingLists = false
    @State private var hasLoadedLists = false
    @State private var listLoadError: String?
    @State private var pendingRemoteSharedListsSnapshot: [SharedListItem]?
    @State private var localSharedListMutationRevision = 0
    @State private var fundEntries: [SharedFundEntryItem] = []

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

    // Lists
    @State private var listCategoryFilter = "all"
    @State private var newListCategory = "eat"
    @State private var newListTitle = ""
    @State private var listDraftID = UUID()
    @State private var isAddingListItem = false
    @State private var listAddError: String?
    @State private var listWriteRevisions: [UUID: Int] = [:]
    @State private var listWriteTasks: [UUID: Task<Void, Never>] = [:]
    @State private var listWriteBaselines: [UUID: SharedListItem] = [:]
    @State private var listDeleteIDs: Set<UUID> = []
    @State private var listConfirmedDeleteIDs: Set<UUID> = []
    @State private var listToast: SharedListToast?
    @State private var dismissListToastTask: Task<Void, Never>?
    @State private var pendingListItemRevealID: UUID?
    @State private var highlightedListItemID: UUID?
    @FocusState private var isListComposerFocused: Bool
    @State private var editingListItem: SharedListItem?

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
    @State private var selectedCalendarEvent: CalendarEventItem?
    @State private var selectedCalendarSpecial: SpecialCalendarMarker?
    @State private var pendingCalendarEventEdit: CalendarEventItem?
    @State private var pendingCalendarEventDelete: CalendarEventItem?
    @State private var pendingDeleteListItem: SharedListItem?
    @State private var deletingEventIDs: Set<UUID> = []
    @State private var creatingFromListItem: SharedListItem?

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
                CalendarSegmentedControl(
                    selection: $activeSegment,
                    options: ["Lịch", "Danh sách chung"],
                    reduceMotion: reduceMotion
                )
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)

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

                if activeSegment == 0 {
                    calendarSection
                } else {
                    listsSection
                }
            }
        }
        .navigationTitle(activeSegment == 0 ? "Lịch chung" : "Danh sách chung")
        .navigationBarTitleDisplayMode(.large)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .toolbarBackground(CalendarDesignTokens.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .tint(CalendarDesignTokens.primary)
        .toolbar {
            if activeSegment == 0 {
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
                sourceListItemTitle: creatingFromListItem?.title,
                onSave: { event in try await saveCalendarEvent(event, isEditing: editingEvent != nil) },
                onSaved: { event, reminderScheduled in
                    if creatingFromListItem != nil {
                        selectedDate = event.startsAt
                        displayedMonth = event.startsAt
                        showListToast(
                            message: reminderScheduled
                                ? "Đã thêm vào lịch chung."
                                : "Đã thêm lịch hẹn; thông báo nhắc chưa bật.",
                            actionTitle: "Xem lịch",
                            action: .openCalendar(event.startsAt)
                        )
                        creatingFromListItem = nil
                    } else {
                        handleCreatedCalendarEvent(event, reminderScheduled: reminderScheduled)
                    }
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
                timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
            )
        }
        .sheet(item: $editingListItem) { item in
            SharedListItemEditorSheet(
                item: item,
                onSave: { expected, draft in
                    guard env.authRoute == .ready, env.activeUserId != nil else {
                        throw BackendError.unauthenticated
                    }
                    guard let coupleId = env.couple?.id else {
                        throw BackendError.forbidden("Không tìm thấy cặp đôi hiện tại.")
                    }
                    if let pendingWrite = listWriteTasks[item.id] {
                        await pendingWrite.value
                    }
                    guard env.authRoute == .ready, env.activeUserId != nil, env.couple?.id == coupleId else {
                        throw BackendError.unauthenticated
                    }
                    return try await env.gateway.updateSharedListItem(
                        coupleId: coupleId,
                        itemId: item.id,
                        expected: expected,
                        title: draft.trimmedTitle,
                        category: draft.category,
                        note: draft.normalizedNote
                    )
                },
                onConflict: { current in
                    localSharedListMutationRevision += 1
                    if let index = listItems.firstIndex(where: { $0.id == current.id }) {
                        listItems[index] = current
                    } else {
                        listItems.append(current)
                    }
                    env.recordSharedListsSnapshot(listItems)
                },
                onSaved: { updated in
                    localSharedListMutationRevision += 1
                    if let index = listItems.firstIndex(where: { $0.id == updated.id }) {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            listItems[index] = updated
                        }
                    } else {
                        listItems.append(updated)
                    }
                    env.recordSharedListsSnapshot(listItems)
                    editingListItem = nil
                    errorBanner = nil
                    let hiddenByFilter = listCategoryFilter != "all" && listCategoryFilter != updated.category
                    if hiddenByFilter {
                        let categoryName = SharedListCategory(rawValue: updated.category)?.title ?? "Không xác định"
                        showListToast(
                            message: "Đã chuyển sang \(categoryName)",
                            actionTitle: "Xem",
                            action: .revealItem(category: updated.category, id: updated.id)
                        )
                    } else {
                        showListToast(message: "Đã lưu thay đổi.")
                    }
                },
                onClose: { editingListItem = nil }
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
        .modifier(SharedListDeleteConfirmationModifier(item: $pendingDeleteListItem) { item in
            Task { await deleteListItem(item) }
        })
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
        .onChange(of: env.sharedListsSnapshot) { _, snapshot in
            guard let snapshot else { return }
            if isLoadingLists {
                pendingRemoteSharedListsSnapshot = snapshot
                return
            }
            applyRemoteSharedLists(snapshot)
        }
        .onChange(of: env.calendarEventsSnapshot) { _, snapshot in
            guard let snapshot, !showAddEventSheet else { return }
            events = snapshot.filter { !deletingEventIDs.contains($0.id) }
            hasLoadedCalendar = true
            calendarLoadError = nil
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
                subtitle: "Ngày bắt đầu · Chỉnh trong Hồ sơ",
                date: start
            ))
        }
        if let selfBday = env.couple?.selfBirthday, matchesAnnualDate(selfBday, on: day) {
            out.append(SpecialCalendarMarker(
                id: "self_bday",
                title: "Sinh nhật \(env.selfDisplayLabel)",
                subtitle: "Tự động từ Hồ sơ · Chạm để sửa",
                date: selfBday
            ))
        }
        if let partnerBday = env.couple?.partnerBirthday, matchesAnnualDate(partnerBday, on: day) {
            out.append(SpecialCalendarMarker(
                id: "partner_bday",
                title: "Sinh nhật \(env.partnerDisplayLabel)",
                subtitle: "Tự động từ Hồ sơ · Chạm để sửa",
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
                    env.usPath.append(.profileHub)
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
                .accessibilityLabel("Kỷ niệm: \(special.title), \(special.subtitle). Mở Hồ sơ hai đứa.")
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
                            onOpen: { selectedCalendarEvent = event }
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
        creatingFromListItem = nil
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
        creatingFromListItem = nil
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

    // MARK: - U43 Shared Lists (Filter + Undo + Convert to Event + Bottom Quick-Add)

    private var listsSection: some View {
        VStack(spacing: 0) {
            SharedListFilterBar(selection: $listCategoryFilter)

            if let listToast {
                SharedListSnackbar(
                    message: listToast.message,
                    actionTitle: listToast.actionTitle,
                    action: listToast.action == nil ? nil : { performListToastAction(listToast) },
                    dismiss: { clearListToast() },
                    isError: listToast.isError
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                if isLoadingLists && !hasLoadedLists {
                    ProgressView("Đang tải danh sách…")
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else if let listLoadError, !hasLoadedLists {
                    VStack(spacing: 12) {
                        UsTwoEmptyStateView(
                            icon: "wifi.exclamationmark",
                            title: "Chưa tải được danh sách",
                            subtitle: listLoadError
                        )
                        Button("Thử tải lại") { Task { await loadSharedLists() } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(minHeight: 44)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                } else if filteredListItems.isEmpty {
                    UsTwoEmptyStateView(
                        icon: listItems.isEmpty ? "checklist" : "line.3.horizontal.decrease.circle",
                        title: listItems.isEmpty ? "Hai đứa muốn làm gì cùng nhau?" : "Chưa có mục trong nhóm này",
                        subtitle: listItems.isEmpty
                            ? "Lưu một quán ăn, bộ phim hoặc nơi hai đứa muốn đến."
                            : "Thử chọn nhóm khác hoặc xem tất cả mục đã lưu."
                    )
                    .padding(.top, 36)
                    if listItems.isEmpty {
                        Button("Thêm mục đầu tiên") {
                            isListComposerFocused = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: 44)
                        .accessibilityHint("Chuyển đến ô nhập và mở bàn phím")
                    }
                    if !listItems.isEmpty && listCategoryFilter != "all" {
                        Button("Xem tất cả") { listCategoryFilter = "all" }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(minHeight: 44)
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        Divider().overlay(UsTwoTheme.divider)
                        ForEach(filteredListItems) { item in
                            SharedListRow(
                                item: item,
                                onToggle: { toggleListItem(item) },
                                onCreateEvent: { createCalendarEvent(from: item) },
                                onEdit: { openListItemEditor(item) },
                                onDelete: { pendingDeleteListItem = item },
                                isDeleting: listDeleteIDs.contains(item.id),
                                isHighlighted: highlightedListItemID == item.id,
                                reduceMotion: reduceMotion
                            )
                            .id(item.id)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                if hasLoadedLists, let listLoadError {
                    HStack(spacing: 8) {
                        Text("Chưa làm mới được danh sách: \(listLoadError)")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                        Spacer(minLength: 0)
                        Button("Thử lại") { Task { await loadSharedLists() } }
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: pendingListItemRevealID) { _, itemID in
                guard let itemID else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(itemID, anchor: .center)
                    highlightedListItemID = itemID
                }
                pendingListItemRevealID = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(1400))
                    if highlightedListItemID == itemID { highlightedListItemID = nil }
                }
            }
            }

            // Bottom quick-add bar (U43)
            VStack(spacing: 8) {
                Divider().overlay(UsTwoTheme.divider)
                HStack(spacing: 8) {
                    SharedListCategoryMenu(selection: $newListCategory)

                    TextField("Thêm quán, phim hoặc món quà...", text: $newListTitle)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(UsTwoTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                        .focused($isListComposerFocused)
                        .submitLabel(.done)
                        .onSubmit { addListItem() }
                        .disabled(isAddingListItem)

                    Button(action: { addListItem() }) {
                        Group {
                            if isAddingListItem {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 19, weight: .semibold))
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(UsTwoTheme.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Thêm mục vào danh sách")
                    .disabled(newListTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAddingListItem)
                    .opacity(newListTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                if let listAddError {
                    Text(listAddError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                }
            }
            .background(UsTwoTheme.background)
        }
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
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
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
            showListToast(
                message: "Đã hoàn thành \"\(updated.title)\".",
                actionTitle: "Hoàn tác",
                action: .undo(updated)
            )
        }
        errorBanner = nil
        if let cid = env.couple?.id {
            persistSharedListItem(updated, fallback: previous, coupleId: cid, errorContext: "Chưa cập nhật được mục danh sách")
        }
    }

    private func addListItem() {
        let title = newListTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cid = env.couple?.id, !title.isEmpty, !isAddingListItem else { return }
        let item = SharedListItem(id: listDraftID, category: newListCategory, title: title, note: nil, isCompleted: false)
        localSharedListMutationRevision += 1
        let alreadyPresent = listItems.contains(where: { $0.id == item.id })
        if !alreadyPresent { listItems.insert(item, at: 0) }
        isAddingListItem = true
        listAddError = nil
        errorBanner = nil
        Task {
            do {
                try await env.gateway.upsertSharedListItem(coupleId: cid, item: item)
                isAddingListItem = false
                hasLoadedLists = true
                listLoadError = nil
                if !listItems.contains(where: { $0.id == item.id }) {
                    listItems.insert(item, at: 0)
                }
                env.recordSharedListsSnapshot(listItems)
                if listDraftID == item.id {
                    newListTitle = ""
                    listDraftID = UUID()
                    isListComposerFocused = false
                }
                let hiddenByFilter = listCategoryFilter != "all" && listCategoryFilter != item.category
                showListToast(
                    message: "Đã thêm vào danh sách chung.",
                    actionTitle: hiddenByFilter ? "Xem mục" : nil,
                    action: hiddenByFilter ? .revealCategory(item.category) : nil
                )
                UsTwoHaptics.success()
            } catch {
                isAddingListItem = false
                if !alreadyPresent { listItems.removeAll { $0.id == item.id } }
                listAddError = "Chưa thêm được mục: \(error.localizedDescription). Nội dung vẫn còn ở ô nhập; hãy thử lại."
            }
        }
    }

    private func persistSharedListItem(
        _ item: SharedListItem,
        fallback: SharedListItem,
        coupleId: UUID,
        errorContext: String
    ) {
        localSharedListMutationRevision += 1
        if listWriteTasks[item.id] == nil {
            listWriteBaselines[item.id] = fallback
        }
        let revision = (listWriteRevisions[item.id] ?? 0) + 1
        listWriteRevisions[item.id] = revision
        let previousTask = listWriteTasks[item.id]
        let task = Task { @MainActor in
            if let previousTask { await previousTask.value }
            do {
                try await env.gateway.upsertSharedListItem(coupleId: coupleId, item: item)
                env.recordSharedListsSnapshot(listItems)
            } catch {
                guard listWriteRevisions[item.id] == revision else { return }
                do {
                    let serverItems = try await env.gateway.fetchSharedLists(coupleId: coupleId)
                    if let serverItem = serverItems.first(where: { $0.id == item.id }),
                       let currentIndex = listItems.firstIndex(where: { $0.id == item.id }) {
                        listItems[currentIndex] = serverItem
                    } else {
                        listItems.removeAll { $0.id == item.id }
                    }
                } catch {
                    if let currentIndex = listItems.firstIndex(where: { $0.id == item.id }),
                       let baseline = listWriteBaselines[item.id] {
                        listItems[currentIndex] = baseline
                    }
                }
                errorBanner = "\(errorContext): \(error.localizedDescription)"
            }
            if listWriteRevisions[item.id] == revision {
                listWriteTasks[item.id] = nil
                listWriteBaselines[item.id] = nil
            }
        }
        listWriteTasks[item.id] = task
    }

    private func undoCompletion(_ item: SharedListItem) {
        guard let current = listItems.first(where: { $0.id == item.id }), current.isCompleted else {
            clearListToast()
            return
        }
        var updated = current
        updated.isCompleted = false
        if let index = listItems.firstIndex(where: { $0.id == item.id }) {
            listItems[index] = updated
        }
        clearListToast()
        if let cid = env.couple?.id {
            persistSharedListItem(updated, fallback: current, coupleId: cid, errorContext: "Chưa hoàn tác được mục")
        }
    }

    private func showListToast(
        message: String,
        actionTitle: String? = nil,
        action: SharedListToast.Action? = nil,
        isError: Bool = false,
        duration: Duration = .seconds(4)
    ) {
        dismissListToastTask?.cancel()
        let toast = SharedListToast(message: message, actionTitle: actionTitle, action: action, isError: isError)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { listToast = toast }
        dismissListToastTask = Task { @MainActor in
            try? await Task.sleep(for: duration)
            guard listToast?.id == toast.id else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { listToast = nil }
        }
    }

    private func clearListToast() {
        dismissListToastTask?.cancel()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { listToast = nil }
    }

    private func performListToastAction(_ toast: SharedListToast) {
        guard let action = toast.action else { return }
        switch action {
        case .undo(let item): undoCompletion(item)
        case .revealCategory(let category):
            listCategoryFilter = category
            clearListToast()
        case .revealItem(let category, let id):
            listCategoryFilter = category
            pendingListItemRevealID = id
            clearListToast()
        case .retryDelete(let item):
            clearListToast()
            Task { await deleteListItem(item) }
        case .openCalendar(let date):
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                activeSegment = 0
                displayedMonth = date
                selectedDate = date
            }
            clearListToast()
        }
    }

    private func openListItemEditor(_ item: SharedListItem) {
        UsTwoHaptics.light()
        editingListItem = item
    }

    private func createCalendarEvent(from item: SharedListItem) {
        creatingFromListItem = item
        editingEvent = nil
        newEventDraftID = UUID()
        newEventTitle = item.title
        newEventNote = item.note ?? ""
        newEventPlace = item.category == "eat" || item.category == "play" ? item.title : ""
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: env.clock.now)) ?? env.clock.now
        newEventDate = tomorrow
        newEventIsImportant = false
        showAddEventSheet = true
    }

    private func applyRemoteSharedLists(_ remoteItems: [SharedListItem]) {
        var protectedIDs = Set(listWriteTasks.keys).union(listDeleteIDs)
        if isAddingListItem { protectedIDs.insert(listDraftID) }
        let localPendingMap: [UUID: SharedListItem] = Dictionary(
            uniqueKeysWithValues: listItems.compactMap { item in
                let isProtected = (listWriteTasks[item.id] != nil || listDeleteIDs.contains(item.id) || (isAddingListItem && item.id == listDraftID))
                    && !listConfirmedDeleteIDs.contains(item.id)
                return isProtected ? (item.id, item) : nil
            }
        )
        var merged: [SharedListItem] = []
        var includedIDs = Set<UUID>()
        for remote in remoteItems where !listConfirmedDeleteIDs.contains(remote.id) {
            if let localOverride = localPendingMap[remote.id] {
                merged.append(localOverride)
            } else {
                merged.append(remote)
            }
            includedIDs.insert(remote.id)
        }
        // Preserve brand-new in-flight items not yet on server at the top in their original local order
        let newLocalPending = listItems.filter { localPendingMap[$0.id] != nil && !includedIDs.contains($0.id) }
        listItems = newLocalPending + merged
        if let pendingDeleteListItem,
           !listDeleteIDs.contains(pendingDeleteListItem.id),
           let latest = remoteItems.first(where: { $0.id == pendingDeleteListItem.id }) {
            self.pendingDeleteListItem = latest
        } else if let pendingDeleteListItem,
                  !listDeleteIDs.contains(pendingDeleteListItem.id),
                  !remoteItems.contains(where: { $0.id == pendingDeleteListItem.id }) {
            self.pendingDeleteListItem = nil
            showListToast(message: "Mục này không còn trong danh sách chung.", duration: .seconds(3))
        }
        if case .undo(let undoItem)? = listToast?.action,
           !protectedIDs.contains(undoItem.id),
           !remoteItems.contains(where: { $0.id == undoItem.id }) {
            clearListToast()
        }
        hasLoadedLists = true
        listLoadError = nil
    }

    private func loadSharedLists() async {
        guard !isLoadingLists else { return }
        guard let cid = env.couple?.id else {
            listLoadError = "Không tìm thấy cặp đôi hiện tại. Hãy tải lại rồi thử lại."
            return
        }
        isLoadingLists = true
        let fetchRevision = localSharedListMutationRevision
        defer { isLoadingLists = false }
        do {
            let fetched = try await env.gateway.fetchSharedLists(coupleId: cid)
            guard fetchRevision == localSharedListMutationRevision else {
                pendingRemoteSharedListsSnapshot = nil
                return
            }
            applyRemoteSharedLists(pendingRemoteSharedListsSnapshot ?? fetched)
            pendingRemoteSharedListsSnapshot = nil
            listLoadError = nil
        } catch {
            guard fetchRevision == localSharedListMutationRevision else {
                pendingRemoteSharedListsSnapshot = nil
                return
            }
            if let pendingRemoteSharedListsSnapshot {
                applyRemoteSharedLists(pendingRemoteSharedListsSnapshot)
                self.pendingRemoteSharedListsSnapshot = nil
            } else {
                listLoadError = error.localizedDescription
            }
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
        guard !deletingEventIDs.contains(ev.id) else { return }
        deletingEventIDs.insert(ev.id)
        defer { deletingEventIDs.remove(ev.id) }
        errorBanner = nil
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            events.removeAll { $0.id == ev.id }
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

    private func deleteListItem(_ item: SharedListItem) async {
        guard !listDeleteIDs.contains(item.id) else { return }
        let originalIndex = listItems.firstIndex(where: { $0.id == item.id }) ?? listItems.count
        listDeleteIDs.insert(item.id)
        defer { listDeleteIDs.remove(item.id) }
        cancelUndoToast(for: item.id)
        let previousTask = listWriteTasks[item.id]
        if let previousTask { await previousTask.value }
        guard let coupleId = env.couple?.id else {
            showListToast(
                message: "Chưa thể xóa mục này.",
                actionTitle: "Thử lại",
                action: .retryDelete(item),
                isError: true
            )
            return
        }
        guard env.authRoute == .ready, env.activeUserId != nil else {
            showListToast(
                message: "Chưa thể xóa mục này.",
                actionTitle: "Thử lại",
                action: .retryDelete(item),
                isError: true
            )
            return
        }
        errorBanner = nil
        do {
            try await env.gateway.deleteSharedListItem(coupleId: coupleId, id: item.id)
            localSharedListMutationRevision += 1
            listConfirmedDeleteIDs.insert(item.id)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                listItems.removeAll { $0.id == item.id }
            }
            env.recordSharedListsSnapshot(listItems)
            showListToast(message: "Đã xóa \"\(item.title)\".", duration: .seconds(3))
            UsTwoHaptics.light()
        } catch {
            do {
                let serverItems = try await env.gateway.fetchSharedLists(coupleId: coupleId)
                if let serverItem = serverItems.first(where: { $0.id == item.id }) {
                    localSharedListMutationRevision += 1
                    listConfirmedDeleteIDs.remove(item.id)
                    if let index = listItems.firstIndex(where: { $0.id == item.id }) {
                        listItems[index] = serverItem
                    } else {
                        listItems.insert(serverItem, at: min(originalIndex, listItems.count))
                    }
                    env.recordSharedListsSnapshot(listItems)
                    showListToast(
                        message: "Chưa thể xóa mục này.",
                        actionTitle: "Thử lại",
                        action: .retryDelete(serverItem),
                        isError: true
                    )
                } else {
                    localSharedListMutationRevision += 1
                    listConfirmedDeleteIDs.insert(item.id)
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        listItems.removeAll { $0.id == item.id }
                    }
                    env.recordSharedListsSnapshot(listItems)
                    showListToast(message: "Mục này không còn trong danh sách chung.", duration: .seconds(3))
                }
            } catch {
                showListToast(
                    message: "Chưa thể xóa mục này.",
                    actionTitle: "Thử lại",
                    action: .retryDelete(item),
                    isError: true
                )
            }
        }
    }

    private func cancelUndoToast(for itemID: UUID) {
        guard case .undo(let undoItem)? = listToast?.action, undoItem.id == itemID else { return }
        clearListToast()
    }

    private func loadAll() async {
        await refreshCalendarEvents()
        await loadSharedLists()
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
