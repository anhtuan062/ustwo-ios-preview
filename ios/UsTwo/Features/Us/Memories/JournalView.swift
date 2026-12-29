import PhotosUI
import SwiftUI
import UIKit

/// J01–J07 — Nhật ký chung
/// - Light editorial paper timeline matching Hai đứa aesthetic.
/// - Strictly respects Supabase RLS (`author_id = auth.uid()`): only the author sees Edit/Delete actions.
/// - Scoped local draft (user + couple + entry) including date; never clears draft or closes sheet until save succeeds.
/// - Shows upload/save/PhotosPicker errors inside the composer sheet; honest fetch error + retry without wiping entries.
public struct JournalView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var entries: [JournalEntryItem] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var selectedEntry: JournalEntryItem?
    @State private var editingEntry: JournalEntryItem?
    @State private var existingEditingMediaId: UUID?
    @State private var originalEditingMediaData: Data?
    @State private var pendingDeleteEntry: JournalEntryItem?
    @State private var showComposer = false
    @State private var showDiscardConfirm = false

    @State private var draftTitle = ""
    @State private var draftBody = ""
    @State private var draftPlace = ""
    @State private var draftDate = Date()
    @State private var draftPhotoItem: PhotosPickerItem?
    @State private var draftPhotoData: Data?
    @State private var isLoadingExistingPhoto = false
    @State private var isUploadingEntry = false
    @State private var composerError: String?
    @State private var syncError: String?
    @State private var isDeletingEntry = false

    private var draftStorageKey: String {
        let uid = env.activeUserId?.uuidString ?? "anon"
        let cid = env.couple?.id.uuidString ?? "local"
        let eid = editingEntry?.id.uuidString ?? "new"
        return "ustwo.journal.draft.\(uid).\(cid).\(eid)"
    }

    private var hasUnsavedComposerChanges: Bool {
        if let editing = editingEntry {
            let trimmedTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBody = draftBody.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedPlace = draftPlace.trimmingCharacters(in: .whitespacesAndNewlines)
            let origPlace = (editing.placeName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let photoChanged = existingEditingMediaId != editing.mediaId
                || (draftPhotoData != nil && draftPhotoData != originalEditingMediaData)
            return trimmedTitle != editing.title
                || trimmedBody != editing.body
                || trimmedPlace != origPlace
                || !Calendar.current.isDate(draftDate, inSameDayAs: editing.entryDate)
                || photoChanged
        }
        return !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !draftPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || draftPhotoData != nil
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text("Nhật ký")
                        .font(.system(size: 32, weight: .bold, design: .serif))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    Spacer()
                    Button {
                        openNewComposer()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Viết nhật ký mới")
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)

                if let syncError {
                    HStack(spacing: 10) {
                        Text(syncError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("Thử lại") {
                            Task { await loadEntries() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                }

                timelineList
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showComposer) { composerSheet }
        .sheet(item: $selectedEntry) { entry in readerSheet(entry) }
        .confirmationDialog(
            "Xóa trang nhật ký này?",
            isPresented: Binding(
                get: { pendingDeleteEntry != nil },
                set: { if !$0 { pendingDeleteEntry = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa vĩnh viễn", role: .destructive) {
                if let target = pendingDeleteEntry {
                    pendingDeleteEntry = nil
                    Task { await deleteEntry(target) }
                }
            }
            Button("Hủy", role: .cancel) { pendingDeleteEntry = nil }
        } message: {
            if let target = pendingDeleteEntry {
                Text("\"\(target.title)\" sẽ bị xóa khỏi Nhật ký chung. Ảnh gốc trong Album (nếu có) vẫn được giữ nguyên.")
            }
        }
        .task {
            await loadEntries()
        }
        .onChange(of: env.realtime.refreshSequence) { _, _ in
            guard !isUploadingEntry, !isDeletingEntry else { return }
            Task { await loadEntries() }
        }
    }

    // MARK: - Editorial Timeline (J01)

    private var timelineList: some View {
        ScrollView(showsIndicators: false) {
            if isLoading && !hasLoaded {
                ProgressView("Đang tải nhật ký…")
                    .tint(UsTwoPaperPalette.wine)
                    .frame(maxWidth: .infinity, minHeight: 240)
            } else if entries.isEmpty {
                UsTwoEmptyStateView(
                    icon: "book.closed",
                    title: "Chưa có trang nhật ký nào",
                    subtitle: "Ghi lại một buổi chiều đáng nhớ hay quán cũ hai đứa hay ngồi.",
                    actionTitle: "Viết trang đầu tiên"
                ) {
                    openNewComposer()
                }
                .padding(.top, 40)
            } else {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(entries) { entry in
                        let isAuthor = entry.authorId == env.activeUserId
                        JournalCardView(
                            entry: entry,
                            authorName: authorDisplayName(for: entry),
                            isAuthor: isAuthor,
                            onOpen: { selectedEntry = entry },
                            onEdit: { startEditingEntry(entry) },
                            onDelete: { pendingDeleteEntry = entry }
                        )
                        .contextMenu {
                            if isAuthor {
                                Button {
                                    startEditingEntry(entry)
                                } label: {
                                    Label("Sửa trang nhật ký", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    pendingDeleteEntry = entry
                                } label: {
                                    Label("Xóa trang nhật ký", systemImage: "trash")
                                }
                            }
                        }

                        Divider().overlay(UsTwoPaperPalette.divider)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
        .refreshable {
            await loadEntries()
        }
    }

    // MARK: - Reader Sheet (J02)

    private func readerSheet(_ entry: JournalEntryItem) -> some View {
        let isAuthor = entry.authorId == env.activeUserId

        return NavigationStack {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 6) {
                            Text(formatJournalDate(entry.entryDate))
                            Text("·")
                            Text(authorDisplayName(for: entry))
                        }
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)

                        Text(entry.title)
                            .font(UsTwoTheme.editorialDisplay(26))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)

                        if let place = entry.placeName, !place.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin")
                                    .font(.caption)
                                Text(place)
                                    .font(.caption)
                            }
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }

                        if let mediaId = entry.mediaId {
                            JournalPhotoView(mediaId: mediaId, maxHeight: 340)
                        }

                        Text(entry.body)
                            .font(UsTwoTheme.editorialBody(17))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .lineSpacing(6)
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isAuthor {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button {
                            UsTwoHaptics.light()
                            selectedEntry = nil
                            startEditingEntry(entry)
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        .accessibilityLabel("Sửa trang nhật ký")

                        Button {
                            UsTwoHaptics.light()
                            selectedEntry = nil
                            pendingDeleteEntry = entry
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }
                        .accessibilityLabel("Xóa trang nhật ký")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { selectedEntry = nil }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
        }
    }

    // MARK: - Composer with Scoped Auto-Save Draft (J03–J06)

    private var composerSheet: some View {
        NavigationStack {
            Form {
                if let composerError {
                    Section {
                        Text(composerError)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }

                Section("Tiêu đề & Thời gian") {
                    TextField("VD: Quán cũ, bàn cũ", text: $draftTitle)
                        .font(UsTwoTheme.editorialTitle(18))
                    DatePicker("Ngày", selection: $draftDate, displayedComponents: .date)
                    TextField("Địa điểm (tùy chọn, VD: Tây Hồ)", text: $draftPlace)
                }

                Section("Ảnh kỷ niệm (tùy chọn)") {
                    PhotosPicker(selection: $draftPhotoItem, matching: .images) {
                        HStack(spacing: 12) {
                            if isLoadingExistingPhoto {
                                ProgressView()
                                    .tint(UsTwoPaperPalette.wine)
                                    .frame(width: 56, height: 56)
                                    .background(UsTwoPaperPalette.controlFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else if let data = draftPhotoData, let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                Image(systemName: "photo.badge.plus")
                                    .font(.title3)
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(width: 44, height: 44)
                                    .background(UsTwoPaperPalette.wineSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            Text(draftPhotoData != nil || existingEditingMediaId != nil ? "Đổi ảnh đính kèm" : "Thêm ảnh từ thư viện")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                    }
                    if draftPhotoData != nil || existingEditingMediaId != nil {
                        Button("Bỏ ảnh", role: .destructive) {
                            draftPhotoData = nil
                            existingEditingMediaId = nil
                            originalEditingMediaData = nil
                        }
                        .font(.caption)
                    }
                }

                Section(
                    header: Text("Nội dung"),
                    footer: Text(editingEntry == nil
                        ? "Bản nháp tự động lưu trên máy cho đến khi bạn lưu thành công."
                        : "Chỉ tác giả trang nhật ký mới có thể chỉnh sửa hoặc xóa.")
                ) {
                    TextEditor(text: $draftBody)
                        .font(UsTwoTheme.editorialBody(16))
                        .frame(minHeight: 180)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingEntry == nil ? "Viết nhật ký" : "Sửa nhật ký")
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .interactiveDismissDisabled(isUploadingEntry || hasUnsavedComposerChanges)
            .onChange(of: draftTitle) { _, _ in composerError = nil; if editingEntry == nil { saveDraftLocally() } }
            .onChange(of: draftBody) { _, _ in composerError = nil; if editingEntry == nil { saveDraftLocally() } }
            .onChange(of: draftPlace) { _, _ in composerError = nil; if editingEntry == nil { saveDraftLocally() } }
            .onChange(of: draftDate) { _, _ in if editingEntry == nil { saveDraftLocally() } }
            .onChange(of: draftPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    do {
                        if let data = try await item.loadTransferable(type: Data.self),
                           UIImage(data: data) != nil {
                            draftPhotoData = data
                            composerError = nil
                        } else {
                            composerError = "Không đọc được ảnh từ thư viện. Hãy chọn ảnh khác."
                        }
                    } catch {
                        composerError = "Chưa tải được ảnh từ thư viện: \(error.localizedDescription)"
                    }
                    draftPhotoItem = nil
                }
            }
            .confirmationDialog(
                "Bỏ thay đổi?",
                isPresented: $showDiscardConfirm,
                titleVisibility: .visible
            ) {
                Button("Tiếp tục viết", role: .cancel) {}
                Button(editingEntry == nil ? "Đóng (giữ nháp trên máy)" : "Bỏ thay đổi", role: .destructive) {
                    closeComposerResettingState()
                }
            } message: {
                Text(editingEntry == nil
                    ? "Nội dung chữ vẫn được giữ trong bản nháp trên máy cho lần mở sau."
                    : "Các chỉnh sửa chưa lưu sẽ không được áp dụng.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        guard !isUploadingEntry else { return }
                        if hasUnsavedComposerChanges {
                            showDiscardConfirm = true
                        } else {
                            closeComposerResettingState()
                        }
                    }
                    .disabled(isUploadingEntry)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isUploadingEntry ? "Đang lưu" : "Lưu") {
                        Task { await submitEntry() }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .disabled(isUploadingEntry || draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    // MARK: - Actions

    private func openNewComposer() {
        editingEntry = nil
        existingEditingMediaId = nil
        originalEditingMediaData = nil
        draftPhotoData = nil
        draftTitle = ""
        draftBody = ""
        draftPlace = ""
        draftDate = env.clock.now
        composerError = nil
        loadSavedDraftIfAny()
        showComposer = true
    }

    private func startEditingEntry(_ entry: JournalEntryItem) {
        guard entry.authorId == env.activeUserId else { return }
        editingEntry = entry
        draftTitle = entry.title
        draftBody = entry.body
        draftPlace = entry.placeName ?? ""
        draftDate = entry.entryDate
        existingEditingMediaId = entry.mediaId
        composerError = nil

        if let mediaId = entry.mediaId {
            if let cached = env.mediaCache[mediaId] {
                draftPhotoData = cached
                originalEditingMediaData = cached
                isLoadingExistingPhoto = false
            } else {
                draftPhotoData = nil
                originalEditingMediaData = nil
                isLoadingExistingPhoto = true
                Task {
                    let fetched = await env.loadMediaData(mediaId: mediaId)
                    if editingEntry?.id == entry.id, existingEditingMediaId == mediaId, draftPhotoData == nil {
                        draftPhotoData = fetched
                        originalEditingMediaData = fetched
                    }
                    isLoadingExistingPhoto = false
                }
            }
        } else {
            draftPhotoData = nil
            originalEditingMediaData = nil
            isLoadingExistingPhoto = false
        }
        showComposer = true
    }

    private func closeComposerResettingState() {
        editingEntry = nil
        existingEditingMediaId = nil
        originalEditingMediaData = nil
        draftPhotoData = nil
        composerError = nil
        showComposer = false
    }

    private func loadEntries() async {
        guard let cid = env.couple?.id else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await env.gateway.fetchJournal(coupleId: cid)
            entries = fetched.sorted { $0.entryDate > $1.entryDate }
            hasLoaded = true
            syncError = nil
        } catch {
            syncError = "Chưa tải được nhật ký: \(error.localizedDescription)"
        }
    }

    private func submitEntry() async {
        guard let uid = env.activeUserId, let cid = env.couple?.id, !isUploadingEntry else { return }
        let trimmedTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        UsTwoKeyboard.dismiss()
        isUploadingEntry = true
        composerError = nil
        defer { isUploadingEntry = false }

        var uploadedMediaId: UUID? = existingEditingMediaId
        let hasNewPhoto = draftPhotoData != nil
            && (existingEditingMediaId == nil || draftPhotoData != originalEditingMediaData)

        if hasNewPhoto, let raw = draftPhotoData {
            guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
                composerError = "Ảnh không hợp lệ hoặc không thể xử lý. Hãy chọn ảnh khác."
                return
            }
            do {
                let mid = try await env.gateway.reserveAndUploadMedia(
                    coupleId: cid,
                    kind: "photo",
                    mimeType: "image/jpeg",
                    data: processed.fullJpegData,
                    thumbnailData: processed.thumbnailJpegData,
                    durationSeconds: nil,
                    isOneTime: false,
                    unlockAt: nil
                )
                uploadedMediaId = mid
                env.mediaCache[mid] = processed.fullJpegData
            } catch {
                composerError = "Chưa tải được ảnh đính kèm: \(error.localizedDescription)"
                return
            }
        }

        let isEdit = editingEntry != nil
        let trimmedPlace = draftPlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = JournalEntryItem(
            id: editingEntry?.id ?? UUID(),
            authorId: editingEntry?.authorId ?? uid,
            title: trimmedTitle,
            entryDate: draftDate,
            body: draftBody.trimmingCharacters(in: .whitespacesAndNewlines),
            mediaId: uploadedMediaId,
            placeName: trimmedPlace.isEmpty ? nil : trimmedPlace,
            isReference: editingEntry?.isReference ?? false
        )

        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: item)
            if let idx = entries.firstIndex(where: { $0.id == item.id }) {
                entries[idx] = item
            } else {
                entries.insert(item, at: 0)
            }
            entries.sort { $0.entryDate > $1.entryDate }
            if !isEdit { clearLocalDraft() }
            syncError = nil
            draftTitle = ""
            draftBody = ""
            draftPlace = ""
            draftDate = env.clock.now
            closeComposerResettingState()
            UsTwoHaptics.success()
        } catch {
            composerError = "Chưa lưu được trang nhật ký: \(error.localizedDescription). Bản nháp vẫn được giữ nguyên."
        }
    }

    private func deleteEntry(_ entry: JournalEntryItem) async {
        guard entry.authorId == env.activeUserId, !isDeletingEntry else { return }
        isDeletingEntry = true
        defer { isDeletingEntry = false }
        let backup = entries
        entries.removeAll { $0.id == entry.id }
        if selectedEntry?.id == entry.id { selectedEntry = nil }
        do {
            try await env.gateway.deleteJournalEntry(id: entry.id)
            syncError = nil
            UsTwoHaptics.light()
        } catch {
            entries = backup
            syncError = "Chưa xóa được trang nhật ký: \(error.localizedDescription)"
        }
    }

    private func saveDraftLocally() {
        let payload: [String: Any] = [
            "title": draftTitle,
            "body": draftBody,
            "place": draftPlace,
            "date": draftDate.timeIntervalSince1970
        ]
        UserDefaults.standard.set(payload, forKey: draftStorageKey)
    }

    private func loadSavedDraftIfAny() {
        guard let dict = UserDefaults.standard.dictionary(forKey: draftStorageKey) else { return }
        draftTitle = dict["title"] as? String ?? ""
        draftBody = dict["body"] as? String ?? ""
        draftPlace = dict["place"] as? String ?? ""
        if let ts = dict["date"] as? TimeInterval {
            draftDate = Date(timeIntervalSince1970: ts)
        }
    }

    private func clearLocalDraft() {
        UserDefaults.standard.removeObject(forKey: draftStorageKey)
    }

    private func authorDisplayName(for entry: JournalEntryItem) -> String {
        entry.authorId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
    }

    private func formatJournalDate(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.day, .month, .year], from: date)
        let d = comps.day ?? 1
        let m = comps.month ?? 1
        let y = comps.year ?? 2026
        let currentYear = Calendar.current.component(.year, from: env.clock.now)
        return y == currentYear ? "\(d) tháng \(m)" : "\(d) tháng \(m), \(y)"
    }
}

private struct JournalCardView: View {
    @Environment(AppEnvironment.self) private var env
    let entry: JournalEntryItem
    let authorName: String
    let isAuthor: Bool
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Text(formattedDate)
                    Text("·")
                    Text(authorName)
                }
                .font(.caption)
                .foregroundStyle(UsTwoPaperPalette.textSecondary)

                Spacer()

                if isAuthor {
                    Menu {
                        Button {
                            onEdit()
                        } label: {
                            Label("Sửa trang nhật ký", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Label("Xóa trang nhật ký", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Tùy chọn trang nhật ký")
                }
            }

            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 10) {
                    if let mediaId = entry.mediaId {
                        JournalPhotoView(mediaId: mediaId, maxHeight: 240)
                    }

                    Text(entry.title)
                        .font(UsTwoTheme.editorialTitle(22))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        .multilineTextAlignment(.leading)

                    if !entry.body.isEmpty {
                        Text(entry.body)
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .lineSpacing(3)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if let place = entry.placeName, !place.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin")
                                .font(.caption2)
                            Text(place)
                                .font(.caption)
                        }
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var formattedDate: String {
        let comps = Calendar.current.dateComponents([.day, .month, .year], from: entry.entryDate)
        let d = comps.day ?? 1
        let m = comps.month ?? 1
        let y = comps.year ?? 2026
        let currentYear = Calendar.current.component(.year, from: env.clock.now)
        return y == currentYear ? "\(d) tháng \(m)" : "\(d) tháng \(m), \(y)"
    }
}

private struct JournalPhotoView: View {
    @Environment(AppEnvironment.self) private var env
    let mediaId: UUID
    let maxHeight: CGFloat
    @State private var data: Data?
    @State private var didAttemptLoad = false

    var body: some View {
        Group {
            if let imgData = data ?? env.mediaCache[mediaId], let uiImage = UIImage(data: imgData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if didAttemptLoad {
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.subheadline)
                    Text("Ảnh đính kèm không còn khả dụng")
                        .font(.caption)
                }
                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(UsTwoPaperPalette.controlFill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(UsTwoPaperPalette.controlFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
            }
        }
        .task(id: mediaId) {
            if data == nil {
                data = await env.loadMediaData(mediaId: mediaId)
            }
            didAttemptLoad = true
        }
    }
}
