import SwiftUI
import UIKit

/// M10 — Nhật ký chung (U30)
/// - Exact M10 editorial layout: serif "Nhật ký" + compose icon, subtle date label ("12 tháng 12"),
///   optional full-bleed photo, serif title ("Quán cũ, bàn cũ"), 2-line excerpt + pin location.
/// - Timeline vs Milestones switcher, auto-saved local draft, full reader sheet, honest sync error + retry.
public struct JournalView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var viewMode = 0 // 0 = Dòng thời gian, 1 = Cột mốc
    @State private var entries: [JournalEntryItem] = []
    @State private var selectedEntry: JournalEntryItem?
    @State private var showComposer = false

    @State private var draftTitle = ""
    @State private var draftBody = ""
    @State private var draftPlace = ""
    @State private var draftDate = Date()
    @State private var pendingRetryEntry: JournalEntryItem?
    @State private var syncError: String?

    private var draftStorageKey: String {
        "ustwo.journal.draft.\(env.couple?.id.uuidString ?? "local")"
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Nhật ký")
                            .font(UsTwoTheme.editorialDisplay(30))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        Button {
                            loadSavedDraftIfAny()
                            showComposer = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                        }
                        .accessibilityLabel("Viết nhật ký mới")
                    }

                    Picker("Chế độ", selection: $viewMode) {
                        Text("Dòng thời gian").tag(0)
                        Text("Cột mốc").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)

                if let syncError {
                    HStack {
                        Text(syncError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                        Spacer()
                        if let retry = pendingRetryEntry {
                            Button("Thử lại") {
                                Task { await persistEntry(retry) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }

                if viewMode == 1 {
                    MilestonesView()
                } else {
                    timelineList
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showComposer) { composerSheet }
        .sheet(item: $selectedEntry) { entry in readerSheet(entry) }
        .task {
            if let cid = env.couple?.id {
                entries = ((try? await env.gateway.fetchJournal(coupleId: cid)) ?? [])
                    .sorted { $0.entryDate > $1.entryDate }
            }
        }
    }

    // MARK: - Editorial Timeline (M10)

    private var timelineList: some View {
        ScrollView(showsIndicators: false) {
            if entries.isEmpty {
                UsTwoEmptyStateView(
                    icon: "book.closed",
                    title: "Chưa có trang nhật ký nào",
                    subtitle: "Ghi lại một buổi chiều đáng nhớ hay quán cũ hai đứa hay ngồi.",
                    actionTitle: "Viết trang đầu tiên"
                ) {
                    loadSavedDraftIfAny()
                    showComposer = true
                }
                .padding(.top, 40)
            } else {
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(entries) { entry in
                        Button {
                            selectedEntry = entry
                        } label: {
                            JournalCardView(entry: entry)
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(UsTwoTheme.divider)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Reader Sheet

    private func readerSheet(_ entry: JournalEntryItem) -> some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(formatJournalDate(entry.entryDate))
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        Text(entry.title)
                            .font(UsTwoTheme.editorialDisplay(26))
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        if let place = entry.placeName, !place.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin")
                                    .font(.caption)
                                Text(place)
                                    .font(.caption)
                            }
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        }

                        if let mediaId = entry.mediaId {
                            JournalPhotoView(mediaId: mediaId, height: 240)
                        }

                        Text(entry.body)
                            .font(UsTwoTheme.editorialBody(17))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineSpacing(6)
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { selectedEntry = nil }
                }
            }
        }
    }

    // MARK: - Composer with Auto-Save Draft

    private var composerSheet: some View {
        NavigationStack {
            Form {
                Section("Tiêu đề & Thời gian") {
                    TextField("VD: Quán cũ, bàn cũ", text: $draftTitle)
                        .font(UsTwoTheme.editorialTitle(18))
                    DatePicker("Ngày", selection: $draftDate, displayedComponents: .date)
                    TextField("Địa điểm (tùy chọn, VD: Tây Hồ)", text: $draftPlace)
                }

                Section(header: Text("Nội dung"), footer: Text("Bản nháp tự động lưu trên máy cho đến khi bạn bấm Lưu.")) {
                    TextEditor(text: $draftBody)
                        .font(UsTwoTheme.editorialBody(16))
                        .frame(minHeight: 180)
                }
            }
            .navigationTitle("Viết nhật ký")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draftTitle) { _, _ in saveDraftLocally() }
            .onChange(of: draftBody) { _, _ in saveDraftLocally() }
            .onChange(of: draftPlace) { _, _ in saveDraftLocally() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showComposer = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task { await submitNewEntry() }
                    }
                    .fontWeight(.semibold)
                    .disabled(draftTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func submitNewEntry() async {
        guard let uid = env.activeUserId else { return }
        let item = JournalEntryItem(
            id: UUID(),
            authorId: uid,
            title: draftTitle.trimmingCharacters(in: .whitespaces),
            entryDate: draftDate,
            body: draftBody.trimmingCharacters(in: .whitespacesAndNewlines),
            mediaId: nil,
            placeName: draftPlace.trimmingCharacters(in: .whitespaces).isEmpty ? nil : draftPlace.trimmingCharacters(in: .whitespaces),
            isReference: false
        )
        entries.insert(item, at: 0)
        clearLocalDraft()
        draftTitle = ""
        draftBody = ""
        draftPlace = ""
        draftDate = env.clock.now
        showComposer = false
        await persistEntry(item)
    }

    private func persistEntry(_ item: JournalEntryItem) async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: item)
            syncError = nil
            pendingRetryEntry = nil
        } catch {
            syncError = "Chưa đồng bộ được trang nhật ký. \(error.localizedDescription)"
            pendingRetryEntry = item
        }
    }

    private func saveDraftLocally() {
        let payload = ["title": draftTitle, "body": draftBody, "place": draftPlace]
        UserDefaults.standard.set(payload, forKey: draftStorageKey)
    }

    private func loadSavedDraftIfAny() {
        guard draftTitle.isEmpty && draftBody.isEmpty,
              let dict = UserDefaults.standard.dictionary(forKey: draftStorageKey) as? [String: String] else { return }
        draftTitle = dict["title"] ?? ""
        draftBody = dict["body"] ?? ""
        draftPlace = dict["place"] ?? ""
    }

    private func clearLocalDraft() {
        UserDefaults.standard.removeObject(forKey: draftStorageKey)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(formattedDate)
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)

            if let mediaId = entry.mediaId {
                JournalPhotoView(mediaId: mediaId, height: 210)
            }

            Text(entry.title)
                .font(UsTwoTheme.editorialTitle(22))
                .foregroundStyle(UsTwoTheme.textPrimary)

            if !entry.body.isEmpty {
                Text(entry.body)
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineSpacing(3)
                    .lineLimit(2)
            }

            if let place = entry.placeName, !place.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "mappin")
                        .font(.caption2)
                    Text(place)
                        .font(.caption)
                }
                .foregroundStyle(UsTwoTheme.textSecondary)
            }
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
    let height: CGFloat
    @State private var data: Data?

    var body: some View {
        Group {
            if let imgData = data ?? env.mediaCache[mediaId], let uiImage = UIImage(data: imgData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .task(id: mediaId) {
            if data == nil {
                data = await env.loadMediaData(mediaId: mediaId)
            }
        }
    }
}
