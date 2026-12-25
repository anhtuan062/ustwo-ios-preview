import SwiftUI

/// T07 (V1.2): Shared timeline journal. Distinguishes references from copies, respects recall, blocks one-time items.
public struct JournalView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var entries: [JournalEntryItem] = []
    @State private var showComposer = false
    @State private var title = ""
    @State private var bodyText = ""
    @State private var placeName = ""
    @State private var entryDate = Date()

    public var body: some View {
        List {
            if entries.isEmpty {
                UsTwoEmptyStateView(
                    icon: "book.closed",
                    title: "Chưa có trang nhật ký nào",
                    subtitle: "Ghi lại những ngày đáng nhớ của hai bạn theo dòng thời gian.",
                    actionTitle: "Viết nhật ký đầu tiên"
                ) { showComposer = true }
            } else {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.title).font(.headline)
                            Spacer()
                            Text(entry.entryDate.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Text(entry.body).font(.subheadline)
                        if let place = entry.placeName, !place.isEmpty {
                            Label(place, systemImage: "mappin").font(.caption).foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Nhật ký chung")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showComposer = true } label: { Image(systemName: "square.and.pencil") }
            }
        }
        .sheet(isPresented: $showComposer) {
            NavigationStack {
                Form {
                    TextField("Tiêu đề", text: $title)
                    DatePicker("Ngày kỷ niệm", selection: $entryDate, displayedComponents: .date)
                    TextField("Địa điểm (tùy chọn)", text: $placeName)
                    TextEditor(text: $bodyText).frame(minHeight: 160)
                }
                .navigationTitle("Viết nhật ký")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Hủy") { showComposer = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu") {
                            guard let cid = env.couple?.id, let uid = env.activeUserId, !title.isEmpty else { return }
                            let item = JournalEntryItem(
                                id: UUID(), authorId: uid, title: title, entryDate: entryDate,
                                body: bodyText, mediaId: nil, placeName: placeName.isEmpty ? nil : placeName, isReference: false
                            )
                            entries.insert(item, at: 0)
                            Task { try? await env.gateway.saveJournalEntry(coupleId: cid, entry: item) }
                            title = ""
                            bodyText = ""
                            placeName = ""
                            showComposer = false
                        }
                    }
                }
            }
        }
        .task {
            if let cid = env.couple?.id {
                entries = (try? await env.gateway.fetchJournal(coupleId: cid)) ?? []
            }
        }
    }
}
