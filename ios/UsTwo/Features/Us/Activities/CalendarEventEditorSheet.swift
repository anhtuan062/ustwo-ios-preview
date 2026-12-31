import MapKit
import SwiftUI
import UIKit

private enum CalendarEditorMode: Int {
    case event = 0
    case anniversary = 1
}

private enum CalendarEditorPicker: String, Identifiable {
    case day
    case time

    var id: String { rawValue }
}

private enum CalendarEditorField: Hashable {
    case title
    case place
    case notes
}

struct CalendarEventEditorSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: CalendarEditorField?
    @State private var mode: CalendarEditorMode
    @State private var title: String
    @State private var placeName: String
    @State private var notes: String
    @State private var selectedDay: Date
    @State private var selectedTime: Date
    @State private var selectedDurationSeconds: TimeInterval
    @State private var isAdditionalInfoExpanded: Bool
    @State private var isSaving = false
    @State private var titleWasTouched = false
    @State private var saveError: String?
    @State private var activePicker: CalendarEditorPicker?
    @State private var showDiscardConfirmation = false
    @State private var placeSearchResults: [MKMapItem] = []
    @State private var isSearchingPlace = false
    @State private var placeSearchTask: Task<Void, Never>?
    @State private var placeSearchRequestID = UUID()
    @State private var selectedPlaceText: String?

    private let eventID: UUID
    private let initialDate: Date
    private let initialMode: CalendarEditorMode
    private let initialTitle: String
    private let initialPlaceName: String
    private let initialNotes: String
    private let initialEvent: CalendarEventItem?
    private let initialTime: Date
    private let initialDuration: TimeInterval
    private let initialRSVPStatus: String
    private let timeZoneIdentifier: String
    private let now: Date
    private let onSave: (CalendarEventItem) async throws -> Bool
    private let onSaved: (CalendarEventItem, Bool) -> Void

    init(
        eventID: UUID,
        defaultDate: Date,
        timeZoneIdentifier: String,
        now: Date,
        initialTitle: String = "",
        initialPlaceName: String = "",
        initialNotes: String = "",
        isAnniversary: Bool = false,
        initialEvent: CalendarEventItem? = nil,
        onSave: @escaping (CalendarEventItem) async throws -> Bool,
        onSaved: @escaping (CalendarEventItem, Bool) -> Void
    ) {
        let resolvedMode = initialEvent.map { $0.eventKind == "anniversary" } ?? isAnniversary
        let resolvedDate = initialEvent?.startsAt ?? defaultDate
        let resolvedTimeZone = initialEvent?.timeZoneIdentifier ?? timeZoneIdentifier
        let resolvedTitle = initialEvent?.title ?? initialTitle
        let resolvedPlaceName = initialEvent?.placeName ?? initialPlaceName
        let resolvedNotes = initialEvent?.notes ?? initialNotes
        let existingDuration = initialEvent.map { $0.endsAt.timeIntervalSince($0.startsAt) } ?? 3600
        self.eventID = initialEvent?.id ?? eventID
        self.initialDate = resolvedDate
        self.initialMode = resolvedMode ? .anniversary : .event
        self.initialTitle = resolvedTitle
        self.initialPlaceName = resolvedPlaceName
        self.initialNotes = resolvedNotes
        self.initialEvent = initialEvent
        self.initialDuration = existingDuration > 0 ? existingDuration : 3600
        self.initialRSVPStatus = initialEvent?.rsvpStatus ?? "accepted"
        self.timeZoneIdentifier = resolvedTimeZone
        self.now = now
        self.onSave = onSave
        self.onSaved = onSaved

        let defaultTime = initialEvent?.startsAt ?? Self.defaultTime(for: defaultDate, now: now, timeZoneIdentifier: resolvedTimeZone)
        self.initialTime = defaultTime
        _mode = State(initialValue: resolvedMode ? .anniversary : .event)
        _title = State(initialValue: resolvedTitle)
        _placeName = State(initialValue: resolvedPlaceName)
        _notes = State(initialValue: resolvedNotes)
        _selectedDay = State(initialValue: resolvedDate)
        _selectedTime = State(initialValue: defaultTime)
        _selectedDurationSeconds = State(initialValue: existingDuration > 0 ? existingDuration : 3600)
        _isAdditionalInfoExpanded = State(initialValue: !resolvedPlaceName.isEmpty || !resolvedNotes.isEmpty)
    }

    private var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
    }

    private var editorTitle: String {
        if initialEvent != nil {
            return mode == .anniversary ? "Sửa kỷ niệm" : "Sửa sự kiện"
        }
        return mode == .anniversary ? "Thêm kỷ niệm" : "Thêm sự kiện"
    }

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = timeZone
        value.locale = Locale(identifier: "vi_VN")
        value.firstWeekday = 2
        return value
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasTitleError: Bool {
        titleWasTouched && trimmedTitle.isEmpty
    }

    private var hasUnsavedChanges: Bool {
        mode != initialMode
            || normalized(title) != normalized(initialTitle)
            || normalized(placeName) != normalized(initialPlaceName)
            || normalized(notes) != normalized(initialNotes)
            || !calendar.isDate(selectedDay, inSameDayAs: initialDate)
            || timeComponents(of: selectedTime) != timeComponents(of: initialTime)
            || abs(selectedDurationSeconds - initialDuration) > 60
    }

    private var selectedStartDate: Date {
        let day = calendar.dateComponents([.year, .month, .day], from: selectedDay)
        let time = calendar.dateComponents([.hour, .minute], from: selectedTime)
        return calendar.date(from: DateComponents(
            timeZone: timeZone,
            year: day.year,
            month: day.month,
            day: day.day,
            hour: time.hour,
            minute: time.minute
        )) ?? selectedDay
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty
            && trimmedTitle.count <= 120
            && placeName.count <= 120
            && notes.count <= 1000
            && (initialEvent == nil || hasUnsavedChanges)
            && !isSaving
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Hủy", action: requestClose)
                    .font(.body.weight(.medium))
                    .foregroundStyle(CalendarDesignTokens.primary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .disabled(isSaving)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    Text(editorTitle)
                        .font(.system(.largeTitle, design: .serif, weight: .bold))
                        .foregroundStyle(CalendarDesignTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if initialEvent == nil {
                        CalendarSegmentedControl(
                            selection: Binding(
                                get: { mode.rawValue },
                                set: { mode = CalendarEditorMode(rawValue: $0) ?? .event }
                            ),
                            options: ["Sự kiện", "Kỷ niệm"],
                            reduceMotion: reduceMotion
                        )
                    } else {
                        Text(mode == .anniversary ? "Ngày kỷ niệm (lặp hằng năm)" : "Sự kiện hẹn hò")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(CalendarDesignTokens.primarySoft, in: Capsule())
                    }

                    nameField

                    if mode == .anniversary {
                        anniversarySuggestions
                    }

                    VStack(spacing: 12) {
                        datePickerRow
                        if mode == .event {
                            timePickerRow
                            durationPickerRow
                            placeField
                            notesField
                        } else {
                            annualRepeatRow
                            anniversaryPreview
                            additionalInfoDisclosure
                        }
                    }

                    if let saveError {
                        Text(saveError)
                            .font(.subheadline)
                            .foregroundStyle(CalendarDesignTokens.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            .onTapGesture { focusedField = nil }
        }
        .background(CalendarDesignTokens.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            saveButton
        }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $activePicker) { picker in
            CalendarNativeDatePickerSheet(
                selection: picker == .day ? $selectedDay : $selectedTime,
                title: picker == .day ? "Chọn ngày" : "Chọn giờ",
                isDateOnly: picker == .day,
                calendar: calendar,
                timeZone: timeZone
            )
        }
        .confirmationDialog(
            "Bỏ thay đổi?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Tiếp tục chỉnh sửa", role: .cancel) {}
            Button("Bỏ thay đổi", role: .destructive) { dismiss() }
        } message: {
            Text("Nội dung bạn vừa nhập chưa được lưu.")
        }
        .background {
            CalendarSheetDismissAttemptObserver(isDirty: hasUnsavedChanges || isSaving) {
                if !isSaving { showDiscardConfirmation = true }
            }
            .frame(width: 1, height: 1)
            .opacity(0)
            .allowsHitTesting(false)
        }
        .onDisappear { placeSearchTask?.cancel() }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CalendarDesignTokens.background)
        .presentationCornerRadius(24)
        .preferredColorScheme(.light)
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(mode == .event ? "Tên sự kiện" : "Tên kỷ niệm")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CalendarDesignTokens.textPrimary)

            TextField(mode == .event ? "Ví dụ: Hẹn ăn tối" : "Ví dụ: Lần đầu gặp nhau", text: $title)
                .font(.body)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled(false)
                .focused($focusedField, equals: .title)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
                .usTwoOnChange(of: title) { _, _ in saveError = nil }
                .usTwoOnChange(of: focusedField) { _, field in
                    if field != .title { titleWasTouched = true }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            hasTitleError || trimmedTitle.count > 120
                                ? CalendarDesignTokens.danger
                                : (focusedField == .title ? CalendarDesignTokens.primary : CalendarDesignTokens.inputBorder),
                            lineWidth: 1
                        )
                }

            if hasTitleError {
                Text(mode == .event ? "Bạn chưa nhập tên sự kiện." : "Bạn chưa nhập tên kỷ niệm.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
            } else if trimmedTitle.count > 120 {
                Text("Tên không được dài quá 120 ký tự.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
            }
        }
    }

    private var anniversarySuggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([
                    "Ngày yêu",
                    "Ngày chính thức yêu",
                    "Lần đầu gặp nhau",
                    "Lần đầu hẹn hò",
                    "Ngày tỏ tình",
                    "Nụ hôn đầu",
                    "Chuyến đi đầu tiên",
                    "Ngày cầu hôn",
                    "Ngày đặc biệt"
                ], id: \.self) { suggestion in
                    let isSelected = title == suggestion
                    Button {
                        UsTwoHaptics.light()
                        title = suggestion
                        saveError = nil
                    } label: {
                        Text(suggestion)
                            .font(.subheadline)
                            .foregroundStyle(isSelected ? CalendarDesignTokens.primary : CalendarDesignTokens.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(
                                isSelected ? CalendarDesignTokens.primarySoft : CalendarDesignTokens.segmentedBackground,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .usTwoContentMarginsTrailing(2)
    }

    private var datePickerRow: some View {
        Button {
            focusedField = nil
            activePicker = .day
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .frame(width: 24)
                Text("Ngày")
                    .font(.body)
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                Spacer(minLength: 8)
                Text(dateLabel(selectedDay))
                    .font(.body)
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(
                CalendarDesignTokens.inputBorder,
                lineWidth: 1
            ))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ngày, \(dateLabel(selectedDay))")
    }

    private var timePickerRow: some View {
        Button {
            focusedField = nil
            activePicker = .time
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .frame(width: 24)
                Text("Giờ")
                    .font(.body)
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                Spacer()
                Text(timeLabel(selectedTime))
                    .font(.body)
                    .monospacedDigit()
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.textSecondary)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(
                CalendarDesignTokens.inputBorder,
                lineWidth: 1
            ))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Giờ, \(timeLabel(selectedTime))")
    }

    private var durationPickerRow: some View {
        let presets: [(label: String, seconds: TimeInterval)] = [
            ("1 giờ", 3600),
            ("2 giờ", 7200),
            ("3 giờ", 10800),
            ("Nửa ngày", 21600)
        ]
        return HStack(spacing: 8) {
            Text("Thời lượng")
                .font(.caption.weight(.medium))
                .foregroundStyle(CalendarDesignTokens.textSecondary)
            Spacer(minLength: 4)
            ForEach(presets, id: \.label) { preset in
                let isSelected = abs(selectedDurationSeconds - preset.seconds) < 60
                Button {
                    UsTwoHaptics.light()
                    selectedDurationSeconds = preset.seconds
                    saveError = nil
                } label: {
                    Text(preset.label)
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? CalendarDesignTokens.primary : CalendarDesignTokens.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(
                            isSelected ? CalendarDesignTokens.primarySoft : CalendarDesignTokens.segmentedBackground,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
    }

    private var placeField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .frame(width: 24)
                TextField("Thêm địa điểm", text: $placeName)
                    .font(.body)
                    .textInputAutocapitalization(.words)
                    .focused($focusedField, equals: .place)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
                    .usTwoOnChange(of: placeName) { _, newValue in
                        saveError = nil
                        if selectedPlaceText == newValue {
                            placeSearchResults = []
                            placeSearchTask?.cancel()
                        } else {
                            selectedPlaceText = nil
                            queuePlaceSearch()
                        }
                    }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(
                placeName.count > 120 ? CalendarDesignTokens.danger : (focusedField == .place ? CalendarDesignTokens.primary : CalendarDesignTokens.inputBorder),
                lineWidth: 1
            ))

            if isSearchingPlace {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(CalendarDesignTokens.primary)
                    Text("Đang tìm địa điểm…")
                        .font(.caption)
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                }
                .padding(.horizontal, 3)
            } else if !placeSearchResults.isEmpty {
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(placeSearchResults.enumerated()), id: \.offset) { _, item in
                            Button { choosePlaceSearchResult(item) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(CalendarDesignTokens.primary)
                                        .frame(width: 20)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name ?? item.placemark.name ?? "Địa điểm")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                                            .lineLimit(1)
                                        Text(item.placemark.title ?? "Địa chỉ")
                                            .font(.caption)
                                            .foregroundStyle(CalendarDesignTokens.textSecondary)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(CalendarDesignTokens.inputBorder.opacity(0.65)).frame(height: 0.6)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityHint("Chọn địa điểm này")
                        }
                    }
                }
                .frame(maxHeight: 260)
                .padding(.horizontal, 12)
                .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CalendarDesignTokens.inputBorder, lineWidth: 1))
            } else if placeName.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2,
                      selectedPlaceText != placeName.trimmingCharacters(in: .whitespacesAndNewlines) {
                Text("Không có gợi ý phù hợp. Bạn vẫn có thể lưu tên địa điểm này.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.textSecondary)
                    .padding(.horizontal, 3)
            }

            if placeName.count > 120 {
                Text("Địa điểm không được dài quá 120 ký tự.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
            }
        }
    }

    private func queuePlaceSearch() {
        placeSearchTask?.cancel()
        let query = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestID = UUID()
        placeSearchRequestID = requestID
        placeSearchResults = []
        guard query.count >= 2 else {
            isSearchingPlace = false
            return
        }
        isSearchingPlace = true
        placeSearchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, placeSearchRequestID == requestID else { return }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = [.address, .pointOfInterest]
            if let center = env.locationService.lastOwnFix?.coordinate {
                request.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.18, longitudeDelta: 0.18))
            }
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled,
                      placeSearchRequestID == requestID,
                      query == placeName.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                placeSearchResults = Array(response.mapItems.prefix(8))
            } catch {
                guard !Task.isCancelled, placeSearchRequestID == requestID else { return }
                placeSearchResults = []
            }
            if placeSearchRequestID == requestID { isSearchingPlace = false }
        }
    }

    private func choosePlaceSearchResult(_ item: MKMapItem) {
        let display = (item.placemark.title ?? item.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !display.isEmpty else { return }
        placeSearchTask?.cancel()
        placeSearchRequestID = UUID()
        let selectedText = String(display.prefix(120))
        selectedPlaceText = selectedText
        placeName = selectedText
        placeSearchResults = []
        isSearchingPlace = false
        focusedField = nil
        UsTwoHaptics.light()
    }

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "note.text")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .frame(width: 24)
                    .padding(.top, 3)
                TextField("Thêm ghi chú", text: $notes, axis: .vertical)
                    .font(.body)
                    .lineLimit(3...6)
                    .textInputAutocapitalization(.sentences)
                    .focused($focusedField, equals: .notes)
                    .usTwoOnChange(of: notes) { _, _ in saveError = nil }
            }
            .padding(14)
            .frame(minHeight: 112, alignment: .topLeading)
            .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(
                notes.count > 1000 ? CalendarDesignTokens.danger : (focusedField == .notes ? CalendarDesignTokens.primary : CalendarDesignTokens.inputBorder),
                lineWidth: 1
            ))

            if notes.count > 1000 {
                Text("Ghi chú không được dài quá 1.000 ký tự.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
            }
        }
    }

    private var annualRepeatRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "repeat")
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(CalendarDesignTokens.textPrimary)
                .frame(width: 24)
            Text("Lặp lại hằng năm")
                .font(.body)
                .foregroundStyle(CalendarDesignTokens.textPrimary)
            Spacer()
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lặp lại hằng năm")
    }

    private var anniversaryPreview: some View {
        let preview = anniversaryPreviewValues
        return HStack(spacing: 14) {
            Image(systemName: "heart")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(CalendarDesignTokens.primary)
                .frame(width: 56, height: 56)
                .background(CalendarDesignTokens.primarySoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(preview.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(preview.subtitle)
                    .font(.body)
                    .foregroundStyle(CalendarDesignTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 16)
        .overlay(alignment: .top) { CalendarDesignTokens.divider.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var additionalInfoDisclosure: some View {
        DisclosureGroup("Thông tin thêm", isExpanded: $isAdditionalInfoExpanded) {
            VStack(spacing: 12) {
                placeField
                notesField
            }
            .padding(.top, 10)
        }
        .font(.body.weight(.medium))
        .tint(CalendarDesignTokens.primary)
        .padding(.top, 8)
    }

    private var saveButton: some View {
        VStack(spacing: 0) {
            Button(action: save) {
                HStack(spacing: 10) {
                    if isSaving { ProgressView().tint(.white) }
                    Text(isSaving ? "Đang lưu…" : saveButtonTitle)
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(CalendarPrimaryButtonStyle())
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.48)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            CalendarDesignTokens.background
                .overlay(alignment: .top) { CalendarDesignTokens.divider.frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var anniversaryPreviewValues: (title: String, subtitle: String) {
        let origin = calendar.startOfDay(for: selectedDay)
        let today = calendar.startOfDay(for: now)
        let nextDate = nextAnnualOccurrence(of: origin, from: today)
        let remainingDays = max(0, calendar.dateComponents([.day], from: today, to: nextDate).day ?? 0)
        let originYear = calendar.component(.year, from: origin)
        let targetYear = calendar.component(.year, from: nextDate)
        let elapsedYears = max(0, targetYear - originYear)
        let nextDateText = dateLabel(nextDate)

        if calendar.isDate(nextDate, inSameDayAs: now) {
            return ("Hôm nay là ngày kỷ niệm", elapsedYears > 0 ? "Tròn \(elapsedYears) năm · \(nextDateText)" : "Ngày kỷ niệm đầu tiên")
        }
        if elapsedYears > 0 {
            return ("Tròn \(elapsedYears) năm", nextDateText)
        }
        return ("Còn \(remainingDays) ngày", title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Ngày kỷ niệm đầu tiên · \(nextDateText)" : "\(title) · \(nextDateText)")
    }

    private var saveButtonTitle: String {
        if initialEvent != nil { return "Lưu thay đổi" }
        return mode == .anniversary ? "Lưu kỷ niệm" : "Lưu sự kiện"
    }

    private func nextAnnualOccurrence(of origin: Date, from today: Date) -> Date {
        let components = calendar.dateComponents([.month, .day], from: origin)
        let year = calendar.component(.year, from: today)
        for offset in 0...2 {
            let candidateYear = year + offset
            let day = (components.month == 2 && components.day == 29 && !CalendarDateMath.isLeapYear(candidateYear)) ? 28 : (components.day ?? 1)
            if let candidate = calendar.date(from: DateComponents(year: candidateYear, month: components.month, day: day)), candidate >= today {
                return candidate
            }
        }
        return calendar.date(byAdding: .year, value: 1, to: today) ?? today
    }

    private func timeComponents(of date: Date) -> DateComponents {
        calendar.dateComponents([.hour, .minute], from: date)
    }

    private func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "d 'tháng' M, yyyy"
        return formatter.string(from: date)
    }

    private func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func requestClose() {
        guard !isSaving else { return }
        focusedField = nil
        if hasUnsavedChanges {
            showDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    private func save() {
        titleWasTouched = true
        let resolvedTitle = trimmedTitle
        guard !resolvedTitle.isEmpty, resolvedTitle.count <= 120, !isSaving else {
            if resolvedTitle.isEmpty { focusedField = .title }
            return
        }

        let start = mode == .anniversary ? calendar.startOfDay(for: selectedDay) : selectedStartDate
        let trimmedPlace = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedPlace.count <= 120, trimmedNotes.count <= 1000 else {
            saveError = trimmedPlace.count > 120
                ? "Địa điểm không được dài quá 120 ký tự."
                : "Ghi chú không được dài quá 1.000 ký tự."
            return
        }
        let event = CalendarEventItem(
            id: eventID,
            title: resolvedTitle,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
            placeName: trimmedPlace.isEmpty ? nil : trimmedPlace,
            startsAt: start,
            endsAt: start.addingTimeInterval(mode == .anniversary ? 3600 : selectedDurationSeconds),
            eventKind: mode == .anniversary ? "anniversary" : "date",
            rsvpStatus: initialRSVPStatus,
            timeZoneIdentifier: timeZoneIdentifier
        )

        isSaving = true
        saveError = nil
        Task {
            defer { isSaving = false }
            do {
                let reminderScheduled = try await onSave(event)
                UsTwoHaptics.success()
                onSaved(event, reminderScheduled)
                dismiss()
            } catch {
                saveError = localizedSaveError(error)
            }
        }
    }

    private func localizedSaveError(_ error: Error) -> String {
        guard let backendError = error as? BackendError else {
            return "Chưa lưu được. Nội dung vẫn được giữ lại; hãy kiểm tra kết nối rồi thử lại."
        }
        switch backendError {
        case .notConfigured:
            return "UsTwo chưa kết nối được máy chủ. Nội dung vẫn được giữ lại."
        case .unauthenticated, .deviceRevoked:
            return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại rồi thử lưu."
        case .forbidden:
            return "Bạn không còn quyền thêm sự kiện cho cặp đôi này."
        case .networkUnavailable:
            return "Đang mất kết nối mạng. Nội dung vẫn được giữ lại; hãy thử lại khi có mạng."
        case .rateLimited:
            return "Bạn thao tác quá nhanh. Chờ một chút rồi thử lại."
        case .serverError:
            return "Máy chủ chưa lưu được sự kiện. Nội dung vẫn được giữ lại; hãy thử lại."
        }
    }

    private static func defaultTime(for selectedDay: Date, now: Date, timeZoneIdentifier: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .current
        if calendar.isDate(selectedDay, inSameDayAs: now) {
            let roundedTimestamp = ceil((now.timeIntervalSince1970 + 600) / 1800) * 1800
            let roundedTime = Date(timeIntervalSince1970: roundedTimestamp)
            if calendar.isDate(roundedTime, inSameDayAs: selectedDay) {
                return roundedTime
            }
            return calendar.date(bySettingHour: 23, minute: 59, second: 0, of: selectedDay) ?? roundedTime
        }
        return calendar.date(bySettingHour: 18, minute: 30, second: 0, of: selectedDay) ?? selectedDay
    }
}

struct CalendarSheetDismissAttemptObserver: UIViewControllerRepresentable {
    let isDirty: Bool
    let onAttemptDismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.isDirty = isDirty
        context.coordinator.onAttemptDismiss = onAttemptDismiss
        DispatchQueue.main.async { [weak controller, weak coordinator = context.coordinator] in
            guard let controller, let coordinator,
                  let presentationController = controller.parent?.presentationController else { return }
            presentationController.delegate = coordinator
        }
    }

    final class Coordinator: NSObject, UIAdaptivePresentationControllerDelegate {
        var isDirty = false
        var onAttemptDismiss: (() -> Void)?

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            !isDirty
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            onAttemptDismiss?()
        }
    }
}

struct CalendarPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? CalendarDesignTokens.primaryPressed : CalendarDesignTokens.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
            .animation(reduceMotion ? nil : UsTwoTheme.quickAnimation, value: configuration.isPressed)
    }
}

#Preview("Thêm sự kiện") {
    CalendarEventEditorSheet(
        eventID: UUID(),
        defaultDate: Date(),
        timeZoneIdentifier: "Asia/Ho_Chi_Minh",
        now: Date(),
        onSave: { _ in false },
        onSaved: { _, _ in }
    )
}

#Preview("Thêm kỷ niệm") {
    CalendarEventEditorSheet(
        eventID: UUID(),
        defaultDate: Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 14)) ?? Date(),
        timeZoneIdentifier: "Asia/Ho_Chi_Minh",
        now: Date(),
        initialTitle: "Lần đầu gặp nhau",
        isAnniversary: true,
        onSave: { _ in false },
        onSaved: { _, _ in }
    )
}
