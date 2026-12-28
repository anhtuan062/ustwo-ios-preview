import SwiftUI

enum SharedListCategory: String, CaseIterable, Identifiable {
    case eat
    case play
    case movie
    case gift

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eat: return "Ăn uống"
        case .play: return "Đi chơi"
        case .movie: return "Phim hay"
        case .gift: return "Quà tặng"
        }
    }

    var symbol: String {
        switch self {
        case .eat: return "fork.knife"
        case .play: return "mountain.2"
        case .movie: return "film"
        case .gift: return "gift"
        }
    }
}

struct SharedListFilterBar: View {
    @Binding var selection: String

    private struct Filter: Identifiable {
        let code: String
        let title: String
        var id: String { code }
    }

    private let filters: [Filter] = [
        Filter(code: "all", title: "Tất cả"),
        Filter(code: "eat", title: "Ăn uống"),
        Filter(code: "play", title: "Đi chơi"),
        Filter(code: "movie", title: "Phim hay"),
        Filter(code: "gift", title: "Quà tặng")
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filters) { filter in
                    let selected = selection == filter.code
                    Button {
                        selection = filter.code
                        UsTwoHaptics.light()
                    } label: {
                        Text(filter.title)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.white : UsTwoTheme.textPrimary)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 40)
                            .background(
                                selected ? UsTwoTheme.accent : UsTwoTheme.surface,
                                in: Capsule()
                            )
                            .overlay(Capsule().stroke(selected ? .clear : UsTwoTheme.divider, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

struct SharedListCategoryMenu: View {
    @Binding var selection: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var style: Style = .composer

    enum Style: Equatable {
        case composer
        case editorRow
    }

    private var selectedCategory: SharedListCategory? { SharedListCategory(rawValue: selection) }
    private var selectedTitle: String { selectedCategory?.title ?? "Không xác định" }
    private var selectedSymbol: String { selectedCategory?.symbol ?? "questionmark.circle" }

    var body: some View {
        Menu {
            ForEach(SharedListCategory.allCases) { category in
                Button {
                    selection = category.rawValue
                    UsTwoHaptics.light()
                } label: {
                    HStack {
                        Label(category.title, systemImage: category.symbol)
                        Spacer()
                        if selection == category.rawValue {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Group {
                if style == .editorRow {
                    HStack(spacing: 11) {
                        Image(systemName: selectedSymbol)
                            .font(.system(size: 21, weight: .regular))
                            .foregroundStyle(CalendarDesignTokens.primary)
                            .frame(width: 24)
                        Text("Phân loại")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                        Spacer(minLength: 8)
                        Text(selectedTitle)
                            .font(.body)
                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                            .lineLimit(1)
                        VStack(spacing: -2) {
                            Image(systemName: "chevron.up")
                            Image(systemName: "chevron.down")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CalendarDesignTokens.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CalendarDesignTokens.inputBorder, lineWidth: 1))
                } else {
                    HStack(spacing: 7) {
                        Image(systemName: selectedSymbol)
                            .font(.subheadline)
                        Text(selectedTitle)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                    .background(UsTwoTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selection)
        }
        .accessibilityLabel(style == .editorRow ? "Phân loại hiện tại, \(selectedTitle)" : "Phân loại mục mới: \(selectedTitle)")
    }
}

struct SharedListRow: View {
    let item: SharedListItem
    let onToggle: () -> Void
    let onCreateEvent: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    var isDeleting = false
    var isHighlighted = false
    var reduceMotion = false

    private var subtitle: String {
        let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let categoryLabel = SharedListCategory(rawValue: item.category)?.title ?? "Không xác định"
        return note.isEmpty ? categoryLabel : "\(categoryLabel) · \(note)"
    }

    var body: some View {
        HStack(spacing: 11) {
            Button(action: onToggle) {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 27, weight: .regular))
                    .foregroundStyle(item.isCompleted ? UsTwoTheme.sage : UsTwoTheme.textPrimary)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDeleting)
            .accessibilityLabel(item.isCompleted
                ? "Đánh dấu \(item.title) là chưa hoàn thành"
                : "Đánh dấu \(item.title) là đã hoàn thành")

            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .strikethrough(item.isCompleted)
                        .foregroundStyle(item.isCompleted ? UsTwoTheme.textSecondary : UsTwoTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sửa mục \(item.title)")
            .accessibilityHint("Mở biểu mẫu chỉnh sửa tên, phân loại và ghi chú")
            .contextMenu {
                Button(action: onEdit) {
                    Label("Chỉnh sửa", systemImage: "pencil")
                }
                Button(role: .destructive, action: onDelete) {
                    Label("Xóa mục", systemImage: "trash")
                }
            }
            .disabled(isDeleting)

            Button(action: onCreateEvent) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDeleting)
            .accessibilityLabel("Tạo lịch hẹn từ \(item.title)")

            if isDeleting {
                ProgressView()
                    .tint(UsTwoTheme.accent)
                    .frame(width: 44, height: 48)
                    .accessibilityLabel("Đang xóa \(item.title)")
            } else {
                Menu {
                    Button(action: onEdit) {
                        Label("Chỉnh sửa", systemImage: "pencil")
                    }
                    Button(role: .destructive, action: onDelete) {
                        Label("Xóa mục", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 44, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Tùy chọn cho \(item.title)")
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 8)
        .background(isHighlighted ? CalendarDesignTokens.primarySoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(isDeleting ? 0.68 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isHighlighted)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isDeleting)
        .accessibilityElement(children: .contain)
    }
}

struct SharedListSnackbar: View {
    let message: String
    let actionTitle: String?
    let action: (() -> Void)?
    let dismiss: () -> Void
    var isError = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.title3)
            Text(message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .underline()
                    .frame(minHeight: 44)
            } else {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Đóng thông báo")
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 54)
        .background(isError ? CalendarDesignTokens.danger : UsTwoTheme.accent, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

struct SharedListDeleteConfirmationModifier: ViewModifier {
    @Binding var item: SharedListItem?
    let onConfirm: (SharedListItem) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Xóa mục này?",
            isPresented: Binding(
                get: { item != nil },
                set: { if !$0 { item = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa mục", role: .destructive) {
                guard let selectedItem = item else { return }
                item = nil
                onConfirm(selectedItem)
            }
            .accessibilityLabel(item.map { "Xóa mục \($0.title)" } ?? "Xóa mục")
            Button("Hủy", role: .cancel) { item = nil }
                .accessibilityLabel("Hủy xóa")
        } message: {
            if let item {
                Text("\"\(item.title)\" sẽ bị xóa khỏi danh sách chung của cả hai. Lịch hẹn đã tạo từ mục này vẫn được giữ nguyên.")
            }
        }
    }
}

private struct SharedListDeleteConfirmationPreview: View {
    private let sample: SharedListItem
    @State private var pendingItem: SharedListItem?

    init() {
        let item = SharedListItem(
            id: UUID(),
            category: "eat",
            title: "Cà phê ven hồ",
            note: "Ngắm hoàng hôn, chọn bàn ngoài trời.",
            isCompleted: false
        )
        sample = item
        _pendingItem = State(initialValue: item)
    }

    var body: some View {
        VStack {
            SharedListRow(
                item: sample,
                onToggle: {},
                onCreateEvent: {},
                onEdit: {},
                onDelete: { pendingItem = sample }
            )
            Spacer()
        }
        .modifier(SharedListDeleteConfirmationModifier(item: $pendingItem) { _ in })
    }
}

#Preview("K11 · Xác nhận xóa") {
    SharedListDeleteConfirmationPreview()
}

