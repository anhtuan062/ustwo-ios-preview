import SwiftUI

struct SharedListItemDraft: Equatable {
    var title: String
    var category: String
    var note: String

    init(item: SharedListItem) {
        title = item.title
        category = item.category
        note = item.note ?? ""
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var normalizedNote: String? {
        let value = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private enum SharedListEditorField: Hashable {
    case title
    case note
}

struct SharedListItemEditorSheet: View {
    typealias SaveAction = (SharedListItem, SharedListItemDraft) async throws -> SharedListItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: SharedListEditorField?
    @State private var baselineItem: SharedListItem
    @State private var draft: SharedListItemDraft
    @State private var isSaving = false
    @State private var titleWasTouched = false
    @State private var saveError: String?
    @State private var conflictItem: SharedListItem?
    @State private var itemNoLongerExists = false
    @State private var showDiscardConfirmation = false
    @State private var selectedDetent: PresentationDetent = .fraction(0.72)

    let onSave: SaveAction
    let onConflict: (SharedListItem) -> Void
    let onSaved: (SharedListItem) -> Void
    let onClose: () -> Void

    init(
        item: SharedListItem,
        onSave: @escaping SaveAction,
        onConflict: @escaping (SharedListItem) -> Void = { _ in },
        onSaved: @escaping (SharedListItem) -> Void,
        onClose: @escaping () -> Void
    ) {
        _baselineItem = State(initialValue: item)
        _draft = State(initialValue: SharedListItemDraft(item: item))
        self.onSave = onSave
        self.onConflict = onConflict
        self.onSaved = onSaved
        self.onClose = onClose
    }

    private var normalizedBaseline: SharedListItemDraft {
        SharedListItemDraft(
            title: baselineItem.title.trimmingCharacters(in: .whitespacesAndNewlines),
            category: baselineItem.category,
            note: baselineItem.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
    }

    private var isDirty: Bool {
        draft.trimmedTitle != normalizedBaseline.title
            || draft.category != normalizedBaseline.category
            || (draft.normalizedNote ?? "") != normalizedBaseline.note
    }

    private var categoryIsValid: Bool {
        SharedListCategory(rawValue: draft.category) != nil || draft.category == baselineItem.category
    }

    private var titleIsInvalid: Bool {
        (titleWasTouched && draft.trimmedTitle.isEmpty) || draft.trimmedTitle.count > 140
    }

    private var noteIsInvalid: Bool { draft.note.count > 400 }

    private var canSave: Bool {
        isDirty
            && !draft.trimmedTitle.isEmpty
            && draft.trimmedTitle.count <= 140
            && draft.note.count <= 400
            && categoryIsValid
            && !isSaving
            && !itemNoLongerExists
            && conflictItem == nil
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
            .padding(.top, 5)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Sửa mục")
                            .font(.system(.largeTitle, design: .serif, weight: .bold))
                            .foregroundStyle(CalendarDesignTokens.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        titleField.id("shared-list-editor-title")

                        SharedListCategoryMenu(selection: $draft.category, style: .editorRow)
                            .disabled(isSaving || itemNoLongerExists)

                        noteField.id("shared-list-editor-note")

                        if let conflictItem {
                            conflictResolution(for: conflictItem)
                        } else if itemNoLongerExists {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Mục này không còn trong danh sách chung.")
                                    .font(.subheadline)
                                    .foregroundStyle(CalendarDesignTokens.danger)
                                Button("Quay lại danh sách", action: close)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CalendarDesignTokens.primary)
                                    .frame(minHeight: 44, alignment: .leading)
                            }
                        } else if let saveError {
                            Text(saveError)
                                .font(.subheadline)
                                .foregroundStyle(CalendarDesignTokens.danger)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityLiveRegion(.assertive)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 9)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: focusedField) { previousField, field in
                    if previousField == .title && field != .title { titleWasTouched = true }
                    selectedDetent = field == nil ? .fraction(0.72) : .large
                    guard let field else { return }
                    let target = field == .title ? "shared-list-editor-title" : "shared-list-editor-note"
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
        .background(CalendarDesignTokens.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { saveButton }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Xong") { focusedField = nil }
                    .foregroundStyle(CalendarDesignTokens.primary)
            }
        }
        .onChange(of: draft.title) { _, _ in
            titleWasTouched = true
            if conflictItem == nil && !itemNoLongerExists { saveError = nil }
        }
        .onChange(of: draft.category) { _, _ in
            if conflictItem == nil && !itemNoLongerExists { saveError = nil }
        }
        .onChange(of: draft.note) { _, _ in
            if conflictItem == nil && !itemNoLongerExists { saveError = nil }
        }
        .confirmationDialog(
            "Bỏ thay đổi?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Tiếp tục chỉnh sửa", role: .cancel) {}
            Button("Bỏ thay đổi", role: .destructive, action: close)
        } message: {
            Text("Những chỉnh sửa của bạn chưa được lưu.")
        }
        .background {
            CalendarSheetDismissAttemptObserver(isDirty: isDirty || isSaving) {
                guard !isSaving else { return }
                if isDirty { showDiscardConfirmation = true } else { close() }
            }
            .frame(width: 1, height: 1)
            .opacity(0)
            .allowsHitTesting(false)
        }
        .presentationDetents([.fraction(0.72), .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
        .presentationBackground(CalendarDesignTokens.surface)
        .preferredColorScheme(.light)
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tên mục")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(CalendarDesignTokens.textPrimary)

            TextField("Tên quán, bộ phim hoặc món quà", text: $draft.title)
                .font(.body)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled(false)
                .focused($focusedField, equals: .title)
                .submitLabel(.next)
                .onSubmit { focusedField = .note }
                .padding(.horizontal, 15)
                .frame(minHeight: 54)
                .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            titleIsInvalid
                                ? CalendarDesignTokens.danger
                                : (focusedField == .title ? CalendarDesignTokens.primary : CalendarDesignTokens.inputBorder),
                            lineWidth: 1
                        )
                }
                .accessibilityLabel("Tên mục")
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: focusedField)

            if titleIsInvalid {
                Text(draft.trimmedTitle.isEmpty ? "Bạn chưa nhập tên mục." : "Tên mục quá dài.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
                    .accessibilityLiveRegion(.assertive)
            }
        }
        .disabled(isSaving || itemNoLongerExists)
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ghi chú")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(CalendarDesignTokens.textPrimary)

            TextField("Thêm ghi chú cho hai đứa…", text: $draft.note, axis: .vertical)
                .font(.body)
                .lineLimit(4...6)
                .textInputAutocapitalization(.sentences)
                .focused($focusedField, equals: .note)
                .padding(15)
                .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                .background(CalendarDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(noteIsInvalid ? CalendarDesignTokens.danger : CalendarDesignTokens.inputBorder, lineWidth: 1)
                }
                .accessibilityLabel("Ghi chú")
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: focusedField)

            if noteIsInvalid {
                Text("Ghi chú quá dài.")
                    .font(.caption)
                    .foregroundStyle(CalendarDesignTokens.danger)
                    .accessibilityLiveRegion(.assertive)
            }
        }
        .disabled(isSaving || itemNoLongerExists)
    }

    private func conflictResolution(for current: SharedListItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mục này vừa được người kia cập nhật.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CalendarDesignTokens.danger)
            Text(current.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CalendarDesignTokens.textPrimary)
                    Text(conflictSummary(for: current))
                .font(.caption)
                .foregroundStyle(CalendarDesignTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("Dùng nội dung mới") { useLatestContent(current) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.primary)
                    .frame(minHeight: 44)
                Spacer(minLength: 4)
                Button("Tiếp tục chỉnh sửa") { continueEditingAgainst(current) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CalendarDesignTokens.primary)
                    .frame(minHeight: 44)
            }
        }
        .padding(14)
        .background(CalendarDesignTokens.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func conflictSummary(for item: SharedListItem) -> String {
        let category = SharedListCategory(rawValue: item.category)?.title ?? "Không xác định"
        let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return "\(category) · \(note.isEmpty ? "Không có ghi chú" : note)"
    }

    private var saveButton: some View {
        Button(action: save) {
            HStack(spacing: 10) {
                if isSaving { ProgressView().tint(.white) }
                Text(isSaving ? "Đang lưu…" : "Lưu thay đổi")
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(CalendarPrimaryButtonStyle())
        .accessibilityLabel(isSaving ? "Đang lưu thay đổi" : "Lưu thay đổi")
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.48)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background {
            CalendarDesignTokens.background
                .overlay(alignment: .top) { CalendarDesignTokens.divider.frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func requestClose() {
        guard !isSaving else { return }
        focusedField = nil
        if isDirty {
            showDiscardConfirmation = true
        } else {
            close()
        }
    }

    private func close() {
        onClose()
        dismiss()
    }

    private func save() {
        titleWasTouched = true
        guard canSave else {
            if draft.trimmedTitle.isEmpty { focusedField = .title }
            return
        }

        let normalizedDraft = SharedListItemDraft(
            title: draft.trimmedTitle,
            category: draft.category,
            note: draft.normalizedNote ?? ""
        )
        isSaving = true
        saveError = nil
        Task { @MainActor in
            defer { isSaving = false }
            do {
                let updated = try await onSave(baselineItem, normalizedDraft)
                UsTwoHaptics.success()
                onSaved(updated)
                dismiss()
            } catch let updateError as SharedListItemUpdateError {
                switch updateError {
                case .itemNotFound:
                    itemNoLongerExists = true
                    saveError = nil
                case .conflict(let current):
                    onConflict(current)
                    conflictItem = current
                    saveError = nil
                }
            } catch {
                saveError = friendlyError(for: error)
            }
        }
    }

    private func useLatestContent(_ current: SharedListItem) {
        baselineItem = current
        draft = SharedListItemDraft(item: current)
        conflictItem = nil
        saveError = nil
        titleWasTouched = false
    }

    private func continueEditingAgainst(_ current: SharedListItem) {
        baselineItem = current
        conflictItem = nil
        saveError = nil
    }

    private func friendlyError(for error: Error) -> String {
        guard let backendError = error as? BackendError else {
            return "Chưa lưu được mục. Nội dung vẫn được giữ lại; hãy thử lại."
        }
        switch backendError {
        case .notConfigured:
            return "Chưa kết nối được máy chủ. Nội dung vẫn được giữ lại."
        case .unauthenticated, .deviceRevoked:
            return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại rồi thử lưu."
        case .forbidden:
            return "Bạn không còn quyền chỉnh sửa mục này. Nội dung vẫn được giữ lại."
        case .networkUnavailable:
            return "Mất kết nối mạng. Nội dung vẫn được giữ lại; hãy thử lại khi có mạng."
        case .rateLimited:
            return "Bạn thao tác quá nhanh. Hãy chờ một chút rồi thử lại."
        case .serverError:
            return "Máy chủ chưa lưu được mục. Nội dung vẫn được giữ lại; hãy thử lại."
        }
    }
}

private func sharedListEditorPreview(item: SharedListItem, shouldFail: Bool = false) -> some View {
    SharedListItemEditorSheet(
        item: item,
        onSave: { expected, draft in
            if shouldFail { throw BackendError.networkUnavailable }
            return SharedListItem(id: expected.id, category: draft.category, title: draft.trimmedTitle, note: draft.normalizedNote, isCompleted: expected.isCompleted)
        },
        onSaved: { _ in },
        onClose: {}
    )
}

#Preview("K10 · Mặc định") {
    sharedListEditorPreview(item: SharedListItem(
        id: UUID(), category: "eat", title: "Cà phê ven hồ",
        note: "Ngắm hoàng hôn, chọn bàn ngoài trời.", isCompleted: false
    ))
}

#Preview("K10 · Đã hoàn thành, không ghi chú") {
    sharedListEditorPreview(item: SharedListItem(
        id: UUID(), category: "gift", title: "Mua hoa", note: nil, isCompleted: true
    ))
}

#Preview("K10 · Category cũ chưa nhận diện") {
    sharedListEditorPreview(item: SharedListItem(
        id: UUID(), category: "bucket", title: "Một ý tưởng cũ", note: nil, isCompleted: false
    ))
}

#Preview("K10 · Lỗi lưu") {
    sharedListEditorPreview(item: SharedListItem(
        id: UUID(), category: "eat", title: "Cà phê ven hồ", note: nil, isCompleted: false
    ), shouldFail: true)
}

#Preview("K10 · Dynamic Type lớn") {
    sharedListEditorPreview(item: SharedListItem(
        id: UUID(), category: "movie", title: "Xem phim cuối tuần",
        note: "Chọn suất tối.", isCompleted: false
    ))
    .dynamicTypeSize(.accessibility2)
}

