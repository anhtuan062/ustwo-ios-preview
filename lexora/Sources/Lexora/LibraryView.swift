import SwiftData
import SwiftUI

private enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case terms = "Từ và cụm từ"
    case sentences = "Câu"
    case review = "Cần xác nhận"
    case incomplete = "Chưa hoàn tất"
    var id: String { rawValue }
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var connectivity = ConnectivityMonitor()
    @Query(sort: \LexemeRecord.createdAt, order: .reverse) private var lexemes: [LexemeRecord]
    @Query(sort: \SentenceRecord.createdAt, order: .reverse) private var sentences: [SentenceRecord]
    @Query private var senses: [SenseRecord]
    @Query private var jobs: [JobRecord]
    @Query private var media: [MediaRecord]
    @Query private var pronunciations: [PronunciationRecord]
    @Query private var enrichments: [EnrichmentRecord]

    @State private var searchText = ""
    @State private var filter: LibraryFilter = .all
    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var deleteTarget: LexemeRecord?
    @State private var alertMessage: String?

    private var normalizedQuery: String { SearchText.normalize(searchText) }
    private var visibleLexemes: [LexemeRecord] {
        guard filter != .sentences else { return [] }
        return lexemes.filter { lexeme in
            if filter == .review {
                let needsReview = senses.contains { sense in
                    sense.lexemeID == lexeme.id && sense.confirmationStatus == "needsReview"
                }
                if !needsReview { return false }
            }
            if filter == .incomplete && lexeme.status == "ready" { return false }
            if normalizedQuery.isEmpty { return true }
            return SearchText.normalize(searchableText(for: lexeme)).contains(normalizedQuery)
        }
    }

    private func searchableText(for lexeme: LexemeRecord) -> String {
        let lexemeFields = [lexeme.headword, lexeme.note, lexeme.variantsJSON]
        let relatedSenses = senses.filter { sense in sense.lexemeID == lexeme.id }
        let senseFields = relatedSenses.flatMap { sense -> [String] in
            let exampleText = sense.examples.map { example in
                "\(example.english) \(example.vietnamese)"
            }.joined(separator: " ")
            return [sense.originalMeaning, sense.selectedMeaning ?? "", sense.suggestedMeaning ?? "",
                    sense.definitionEn ?? "", sense.ipa ?? "", exampleText]
        }
        return (lexemeFields + senseFields).joined(separator: " ")
    }

    private var visibleSentences: [SentenceRecord] {
        guard filter == .all || filter == .sentences else { return [] }
        return sentences.filter { sentence in
            guard sentence.isInLibrary else { return false }
            return normalizedQuery.isEmpty || SearchText.normalize([sentence.original, sentence.english ?? "",
                sentence.vietnamese ?? "", sentence.note, sentence.chunksJSON].joined(separator: " ")).contains(normalizedQuery)
        }
    }
    private var pendingCount: Int { jobs.filter { ["queued", "processing", "partial", "failed", "needsReview"].contains($0.status) }.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Lọc thư viện", selection: $filter) {
                    ForEach(LibraryFilter.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

                if lexemes.isEmpty && sentences.isEmpty {
                    ContentUnavailableView {
                        Label("Bắt đầu sổ tay", systemImage: "text.book.closed")
                    } description: {
                        Text("Nhập một từ, cụm từ hoặc câu. Nội dung được lưu trên iPhone trước khi tra cứu.")
                    } actions: {
                        Button("Thêm mục đầu tiên") { showingAdd = true }.buttonStyle(.borderedProminent)
                    }
                } else if visibleLexemes.isEmpty && visibleSentences.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        if !visibleLexemes.isEmpty {
                            Section("Từ và cụm từ · \(visibleLexemes.count)") {
                                ForEach(visibleLexemes) { lexeme in
                                    NavigationLink { LexemeDetailView(lexeme: lexeme) } label: {
                                        LexemeRow(lexeme: lexeme,
                                            sense: senses.first(where: { $0.lexemeID == lexeme.id }))
                                    }
                                    .swipeActions(edge: .leading) {
                                        Button { lexeme.isFavorite.toggle(); lexeme.updatedAt = .now }
                                        label: { Label(lexeme.isFavorite ? "Bỏ yêu thích" : "Yêu thích",
                                                       systemImage: lexeme.isFavorite ? "star.slash" : "star") }
                                        .tint(.orange)
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) { deleteTarget = lexeme } label: {
                                            Label("Xóa", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                        if !visibleSentences.isEmpty {
                            Section("Câu · \(visibleSentences.count)") {
                                ForEach(visibleSentences) { sentence in
                                    NavigationLink { SentenceDetailView(sentence: sentence) } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(sentence.original).font(.body).foregroundStyle(.primary)
                                            if let translation = sentence.detectedLanguage == "en" ? sentence.vietnamese : sentence.english {
                                                Text(translation).font(.subheadline).foregroundStyle(.secondary)
                                            }
                                            StatusLine(status: sentence.status)
                                        }.padding(.vertical, 3)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Lexora")
            .searchable(text: $searchText, prompt: "Tìm từ, nghĩa, câu hoặc ghi chú")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if pendingCount > 0 { Label("\(pendingCount) chờ", systemImage: "clock")
                        .labelStyle(.titleAndIcon).font(.caption) }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Cài đặt")
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Thêm mục")
                        .accessibilityIdentifier("add-entry")
                }
            }
            .sheet(isPresented: $showingAdd) { QuickAddView() }
            .sheet(isPresented: $showingSettings) { SettingsView() }
            .confirmationDialog("Xóa mục này?", isPresented: Binding(
                get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
                    Button("Xóa", role: .destructive) { if let target = deleteTarget { deleteLexeme(target) }; deleteTarget = nil }
                    Button("Hủy", role: .cancel) { deleteTarget = nil }
                } message: { Text("Nghĩa và liên kết thuộc mục này sẽ bị xóa. Câu độc lập được giữ lại.") }
            .alert("Lexora", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("Đóng", role: .cancel) { alertMessage = nil }
            } message: { Text(alertMessage ?? "") }
        }
        .task { await JobQueueProcessor.resume(context: modelContext) }
        .onChange(of: connectivity.isConnected) { _, connected in
            if connected { Task { await JobQueueProcessor.resume(context: modelContext) } }
        }
    }

    private func deleteLexeme(_ lexeme: LexemeRecord) {
        let targetID = lexeme.id
        let targetSenses = senses.filter { $0.lexemeID == targetID }
        let senseIDs = Set(targetSenses.map(\.id))
        let ownerIDs = senseIDs.union([targetID])
        let targetMedia = media.filter { ownerIDs.contains($0.ownerID) }
        let targetPronunciations = pronunciations.filter { ownerIDs.contains($0.ownerID) }
        let retainedPaths = Set(media.filter { !ownerIDs.contains($0.ownerID) }.compactMap(\.relativePath) +
                                pronunciations.filter { !ownerIDs.contains($0.ownerID) }.compactMap(\.relativePath))
        let filesToRemove = Set((targetMedia.compactMap(\.relativePath) +
                                 targetPronunciations.compactMap(\.relativePath)).filter { !retainedPaths.contains($0) })
        do {
            try modelContext.transaction {
                for item in targetSenses {
                    let senseID = item.id
                    let links = try modelContext.fetch(FetchDescriptor<ExampleLinkRecord>(predicate: #Predicate { $0.senseID == senseID }))
                    for link in links {
                        if let sentenceID = link.sentenceID {
                            let sentence = try modelContext.fetch(FetchDescriptor<SentenceRecord>(predicate: #Predicate { $0.id == sentenceID })).first
                            if let sentence, !sentence.isInLibrary { sentence.isInLibrary = true }
                        }
                        modelContext.delete(link)
                    }
                    for record in enrichments where record.ownerID == senseID { modelContext.delete(record) }
                    modelContext.delete(item)
                }
                for record in enrichments where record.ownerID == targetID { modelContext.delete(record) }
                for job in jobs where job.targetID == targetID { modelContext.delete(job) }
                for item in targetMedia { modelContext.delete(item) }
                for item in targetPronunciations { modelContext.delete(item) }
                modelContext.delete(lexeme)
            }
            for path in filesToRemove { try ImageStorage.deleteStoredMedia(relativePath: path) }
        } catch { alertMessage = "Chưa xóa được mục. Hãy thử lại. \(error.localizedDescription)" }
    }
}

private struct LexemeRow: View {
    let lexeme: LexemeRecord
    let sense: SenseRecord?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(lexeme.headword).font(.headline)
                    if lexeme.isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange) }
                }
                if let ipa = sense?.ipa, !ipa.isEmpty { Text(ipa).font(.caption).foregroundStyle(.secondary) }
                let meaning = sense?.selectedMeaning ?? sense?.originalMeaning
                if let meaning, !meaning.isEmpty { Text(meaning).font(.subheadline).foregroundStyle(.secondary) }
                StatusLine(status: sense?.confirmationStatus == "needsReview" ? "needsReview" : lexeme.status)
            }
            Spacer(minLength: 6)
            Button { Task { await SpeechService.shared.play(lexeme.headword, recordedURL: sense?.pronunciationAudioURL) } } label: {
                Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
            }.buttonStyle(.borderless).accessibilityLabel("Nghe \(lexeme.headword)")
        }.padding(.vertical, 2)
    }
}

struct StatusLine: View {
    let status: String
    var body: some View {
        if status != "ready" && status != "saved" {
            Text(label).font(.caption2).foregroundStyle(status == "failed" ? .red : .secondary)
                .accessibilityLabel("Trạng thái: \(label)")
        }
    }
    private var label: String {
        switch status {
        case "needsReview": "Cần xác nhận"
        case "queued": "Chờ bổ sung"
        case "processing": "Đang xử lý"
        case "partial": "Còn thiếu một phần"
        case "failed": "Lỗi · chạm mục để thử lại"
        default: "Đã lưu · chưa hoàn tất"
        }
    }
}
