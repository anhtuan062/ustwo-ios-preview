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

    // Calendar sheet
    @State private var showAddEventSheet = false
    @State private var newEventTitle = ""
    @State private var newEventPlace = ""
    @State private var newEventDate = Date().addingTimeInterval(86400)

    // Lists
    @State private var listCategoryFilter = "all"
    @State private var newListCategory = "eat"
    @State private var newListTitle = ""
    @State private var lastCompletedUndoItem: SharedListItem?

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
                    Text("Lịch").tag(0)
                    Text("Danh sách").tag(1)
                    Text("Quỹ").tag(2)
                    Text("Tổng kết").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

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

                switch tab {
                case 0: calendarSection
                case 1: listsSection
                case 2: fundSection
                default: recapSection
                }
            }
        }
        .navigationTitle("Lịch chung")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if tab == 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newEventTitle = ""
                        newEventPlace = ""
                        newEventDate = env.clock.now.addingTimeInterval(86400)
                        showAddEventSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .accessibilityLabel("Thêm lịch hẹn")
                }
            }
        }
        .sheet(isPresented: $showAddEventSheet) { addEventSheet }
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

    // MARK: - U42 Calendar (Upcoming First + Real RSVP)

    private var calendarSection: some View {
        ScrollView(showsIndicators: false) {
            if events.isEmpty {
                UsTwoEmptyStateView(
                    icon: "calendar",
                    title: "Chưa có lịch hẹn sắp tới",
                    subtitle: "Tạo một lịch hẹn hoặc ngày rảnh để hai đứa dễ sắp xếp thời gian.",
                    actionTitle: "Thêm lịch hẹn"
                ) {
                    showAddEventSheet = true
                }
                .padding(.top, 36)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(events.sorted { $0.startsAt < $1.startsAt }) { ev in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ev.title)
                                        .font(UsTwoTheme.editorialTitle(19))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(ev.startsAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    if let place = ev.placeName, !place.isEmpty {
                                        Label(place, systemImage: "mappin")
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                Text(rsvpLabelVi(ev.rsvpStatus))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(ev.rsvpStatus == "accepted" ? UsTwoTheme.sage : UsTwoTheme.accent)
                            }

                            Divider().overlay(UsTwoTheme.divider)

                            HStack(spacing: 10) {
                                Button("Đồng ý") {
                                    Task { await updateRSVP(event: ev, status: "accepted") }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ev.rsvpStatus == "accepted" ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .background(ev.rsvpStatus == "accepted" ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                .clipShape(Capsule())

                                Button("Đề xuất giờ khác") {
                                    Task { await updateRSVP(event: ev, status: "reschedule_requested") }
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(Capsule())

                                Spacer()
                            }
                        }
                        .usTwoCard(cornerRadius: 14)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }

    private var addEventSheet: some View {
        NavigationStack {
            Form {
                TextField("Tên lịch hẹn (VD: Ăn tối thứ 7)", text: $newEventTitle)
                TextField("Địa điểm (tùy chọn)", text: $newEventPlace)
                DatePicker("Thời gian", selection: $newEventDate)
            }
            .navigationTitle("Thêm lịch chung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { showAddEventSheet = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        guard let cid = env.couple?.id, !newEventTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        let ev = CalendarEventItem(
                            id: UUID(),
                            title: newEventTitle.trimmingCharacters(in: .whitespaces),
                            notes: nil,
                            placeName: newEventPlace.trimmingCharacters(in: .whitespaces).isEmpty ? nil : newEventPlace.trimmingCharacters(in: .whitespaces),
                            startsAt: newEventDate,
                            endsAt: newEventDate.addingTimeInterval(7200),
                            eventKind: "date",
                            rsvpStatus: "pending"
                        )
                        events.append(ev)
                        showAddEventSheet = false
                        Task { try? await env.gateway.addCalendarEvent(coupleId: cid, event: ev) }
                    }
                    .disabled(newEventTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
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
                                    Text(categoryLabelVi(item.category))
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }

                                Spacer()

                                Button {
                                    newEventTitle = item.title
                                    newEventPlace = item.category == "eat" || item.category == "play" ? item.title : ""
                                    newEventDate = env.clock.now.addingTimeInterval(86400)
                                    showAddEventSheet = true
                                } label: {
                                    Image(systemName: "calendar.badge.plus")
                                        .font(.subheadline)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                                }
                                .accessibilityLabel("Tạo lịch hẹn từ \(item.title)")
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
        listItems[idx].isCompleted.toggle()
        let updated = listItems[idx]
        if updated.isCompleted {
            lastCompletedUndoItem = updated
        }
        if let cid = env.couple?.id {
            Task { try? await env.gateway.upsertSharedListItem(coupleId: cid, item: updated) }
        }
    }

    private func addListItem() {
        let title = newListTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cid = env.couple?.id, !title.isEmpty else { return }
        let item = SharedListItem(id: UUID(), category: newListCategory, title: title, note: nil, isCompleted: false)
        listItems.insert(item, at: 0)
        newListTitle = ""
        Task { try? await env.gateway.upsertSharedListItem(coupleId: cid, item: item) }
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

    private func loadAll() async {
        guard let cid = env.couple?.id else { return }
        events = (try? await env.gateway.fetchCalendarEvents(coupleId: cid)) ?? []
        listItems = (try? await env.gateway.fetchSharedLists(coupleId: cid)) ?? []
        fundEntries = (try? await env.gateway.fetchSharedFund(coupleId: cid)) ?? []
    }
}
