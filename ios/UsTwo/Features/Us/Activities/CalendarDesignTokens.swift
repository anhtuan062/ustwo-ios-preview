import SwiftUI

enum CalendarDesignTokens {
    static let background = Color(red: 1.0, green: 0.988, blue: 0.980)
    static let surface = Color.white
    static let primary = Color(red: 0.502, green: 0.059, blue: 0.184)
    static let primaryPressed = Color(red: 0.396, green: 0.043, blue: 0.141)
    static let primarySoft = Color(red: 0.976, green: 0.914, blue: 0.929)
    static let textPrimary = Color(red: 0.129, green: 0.106, blue: 0.114)
    static let textSecondary = Color(red: 0.443, green: 0.412, blue: 0.420)
    static let textTertiary = Color(red: 0.565, green: 0.533, blue: 0.541)
    static let divider = Color(red: 0.918, green: 0.890, blue: 0.886)
    static let inputBorder = Color(red: 0.871, green: 0.839, blue: 0.835)
    static let segmentedBackground = Color(red: 0.953, green: 0.937, blue: 0.929)
    static let danger = Color(red: 0.706, green: 0.137, blue: 0.196)
    static let success = Color(red: 0.204, green: 0.467, blue: 0.333)
}

enum CalendarDateMath {
    static func isLeapYear(_ year: Int) -> Bool {
        (year.isMultiple(of: 4) && !year.isMultiple(of: 100)) || year.isMultiple(of: 400)
    }
}

struct CalendarSegmentedControl: View {
    @Binding var selection: Int
    let options: [String]
    var reduceMotion = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let isSelected = selection == index
                Button {
                    UsTwoHaptics.light()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        selection = index
                    }
                } label: {
                    Text(option)
                        .font(.body.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : CalendarDesignTokens.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 38)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(CalendarDesignTokens.primary)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option)
                .accessibilityValue(isSelected ? "Đang chọn" : "")
            }
        }
        .padding(3)
        .frame(height: 44)
        .background(
            CalendarDesignTokens.segmentedBackground,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }
}

struct CalendarDayCell: View {
    let day: Int
    let isSelected: Bool
    let isToday: Bool
    let markerColors: [Color]
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(String(day))
                    .font(.body.weight(isSelected ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white : (isToday ? CalendarDesignTokens.primary : CalendarDesignTokens.textPrimary))
                    .frame(width: 40, height: 40)
                    .background(isSelected ? CalendarDesignTokens.primary : .clear, in: Circle())
                    .overlay {
                        if isToday && !isSelected {
                            Circle().stroke(CalendarDesignTokens.primary.opacity(0.72), lineWidth: 1)
                        }
                    }
                HStack(spacing: 3) {
                    ForEach(Array(markerColors.prefix(3).enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(isSelected ? Color.white.opacity(0.92) : color)
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isSelected ? "Đang chọn" : "")
    }
}

struct CalendarMonthYearPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var month: Int
    @State private var year: Int

    let timeZone: TimeZone
    let yearRange: ClosedRange<Int>
    let onSelect: (Int, Int) -> Void

    init(date: Date, timeZone: TimeZone, yearRange: ClosedRange<Int>, onSelect: @escaping (Int, Int) -> Void) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        _month = State(initialValue: calendar.component(.month, from: date))
        _year = State(initialValue: calendar.component(.year, from: date))
        self.timeZone = timeZone
        self.yearRange = yearRange
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("Tháng", selection: $month) {
                    ForEach(1...12, id: \.self) { value in
                        Text("Tháng \(value)").tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .accessibilityLabel("Tháng")

                Picker("Năm", selection: $year) {
                    ForEach(yearRange, id: \.self) { value in
                        Text(String(value)).tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .accessibilityLabel("Năm")
            }
            .padding(.horizontal, 12)
            .background(CalendarDesignTokens.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                        .foregroundStyle(CalendarDesignTokens.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") {
                        onSelect(month, year)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(CalendarDesignTokens.primary)
                }
            }
            .toolbarBackground(CalendarDesignTokens.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
    }
}

struct CalendarNativeDatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: Date
    let title: String
    let isDateOnly: Bool
    let calendar: Calendar
    let timeZone: TimeZone

    var body: some View {
        NavigationStack {
            Group {
                if isDateOnly {
                    DatePicker(title, selection: $selection, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .padding(.horizontal, 16)
                } else {
                    DatePicker(title, selection: $selection, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
            }
            .environment(\.calendar, calendar)
            .environment(\.timeZone, timeZone)
            .background(CalendarDesignTokens.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(CalendarDesignTokens.primary)
                }
            }
            .toolbarBackground(CalendarDesignTokens.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationDetents(isDateOnly ? [.medium, .large] : [.height(300)])
        .presentationDragIndicator(.visible)
    }
}

struct CalendarEventAgendaRow: View {
    let event: CalendarEventItem
    let timeZone: TimeZone
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    var supportingText: String? = nil
    var onRSVP: ((String) -> Void)? = nil

    private var timeLabel: String {
        guard event.eventKind != "anniversary" else { return "Hằng năm" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: event.startsAt)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(timeLabel)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(CalendarDesignTokens.textPrimary)
                .frame(width: 60, alignment: .leading)

            Rectangle()
                .fill(CalendarDesignTokens.divider)
                .frame(width: 1, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let place = event.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                    Label(place, systemImage: "mappin")
                        .font(.subheadline)
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let supportingText, !supportingText.isEmpty {
                    Text(supportingText)
                        .font(.subheadline)
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                    Label(notes, systemImage: "note.text")
                        .font(.subheadline)
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)

            Menu {
                if let onRSVP, event.eventKind != "anniversary" {
                    Section("Phản hồi") {
                        Button("Đồng ý", systemImage: "checkmark") { onRSVP("accepted") }
                            .disabled(event.rsvpStatus == "accepted")
                        Button("Đề xuất giờ khác", systemImage: "clock.arrow.2.circlepath") { onRSVP("reschedule_requested") }
                            .disabled(event.rsvpStatus == "reschedule_requested")
                    }
                }
                Button("Chỉnh sửa", systemImage: "pencil", action: onEdit)
                Button("Xóa", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Tùy chọn sự kiện \(event.title)")
        }
        .frame(minHeight: 60, alignment: .center)
        .contentShape(Rectangle())
        .contextMenu {
            if let onRSVP, event.eventKind != "anniversary" {
                Button("Đồng ý", systemImage: "checkmark") { onRSVP("accepted") }
                    .disabled(event.rsvpStatus == "accepted")
                Button("Đề xuất giờ khác", systemImage: "clock.arrow.2.circlepath") { onRSVP("reschedule_requested") }
                    .disabled(event.rsvpStatus == "reschedule_requested")
            }
            Button("Chỉnh sửa", systemImage: "pencil", action: onEdit)
            Button("Xóa", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}
