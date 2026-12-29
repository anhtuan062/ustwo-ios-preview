import SwiftUI

enum CalendarDesignTokens {
    static let background = UsTwoPaperPalette.background
    static let surface = UsTwoPaperPalette.surface
    static let primary = UsTwoPaperPalette.wine
    static let primaryPressed = UsTwoPaperPalette.winePressed
    static let primarySoft = UsTwoPaperPalette.wineSoft
    static let textPrimary = UsTwoPaperPalette.ink
    static let textSecondary = UsTwoPaperPalette.secondary
    static let textTertiary = Color(red: 0.565, green: 0.533, blue: 0.541)
    static let divider = UsTwoPaperPalette.divider
    static let inputBorder = UsTwoPaperPalette.inputBorder
    static let segmentedBackground = UsTwoPaperPalette.controlSurface
    static let danger = UsTwoTheme.statusDanger
    static let success = UsTwoTheme.sage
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
        UsTwoSegmentedControl(
            selection: $selection,
            options: Array(options.enumerated()).map { UsTwoSegmentedOption($0.offset, title: $0.element) }
        )
    }
}

struct CalendarDayMarker: Identifiable {
    let id: String
    let symbol: String
    let color: Color
}

struct CalendarDayCell: View {
    let day: Int
    let isSelected: Bool
    let isToday: Bool
    let markers: [CalendarDayMarker]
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
                HStack(spacing: 2) {
                    ForEach(Array(markers.prefix(4))) { marker in
                        Image(systemName: marker.symbol)
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.96) : marker.color)
                            .accessibilityHidden(true)
                    }
                }
                .frame(height: 9)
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
            .tint(CalendarDesignTokens.primary)
        }
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .presentationBackground(CalendarDesignTokens.background)
        .presentationCornerRadius(24)
        .preferredColorScheme(.light)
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
            .tint(CalendarDesignTokens.primary)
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
        .presentationBackground(CalendarDesignTokens.background)
        .presentationCornerRadius(24)
        .preferredColorScheme(.light)
    }
}

struct CalendarEventAgendaRow: View {
    let event: CalendarEventItem
    let timeZone: TimeZone
    let onOpen: () -> Void
    var supportingText: String? = nil
    var dateBadgeText: String? = nil
    var countdownBadgeText: String? = nil

    private var timeLabel: String {
        guard event.eventKind != "anniversary" else { return "Hằng năm" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: event.startsAt)
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let dateBadgeText, !dateBadgeText.isEmpty {
                        Text(dateBadgeText)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .lineLimit(1)
                    }
                    Text(timeLabel)
                        .font(dateBadgeText == nil ? .body.weight(.semibold) : .caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(dateBadgeText == nil ? CalendarDesignTokens.textPrimary : CalendarDesignTokens.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: 66, alignment: .leading)

                Rectangle()
                    .fill(CalendarDesignTokens.divider)
                    .frame(width: 1, height: 42)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(event.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if let countdownBadgeText, !countdownBadgeText.isEmpty {
                            Text(countdownBadgeText)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(CalendarDesignTokens.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(CalendarDesignTokens.primarySoft, in: Capsule())
                        }
                    }
                    if let place = event.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                        Label(place, systemImage: "mappin.and.ellipse")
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
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .center)
            .background(CalendarDesignTokens.background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.title), \(dateBadgeText ?? "") \(timeLabel)")
        .accessibilityHint("Chạm để xem chi tiết, chỉnh sửa hoặc xóa sự kiện.")
        .frame(minHeight: 60, alignment: .center)
    }
}
