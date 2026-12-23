import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct LexemeDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(NetworkSettings.consentKey) private var networkConsent = false
    @Bindable var lexeme: LexemeRecord
    @Query private var allLexemes: [LexemeRecord]
    @Query private var allSenses: [SenseRecord]
    @Query private var jobs: [JobRecord]
    @Query private var allMedia: [MediaRecord]
    @Query private var allPronunciations: [PronunciationRecord]
    @Query private var allExampleLinks: [ExampleLinkRecord]
    @Query private var allEnrichments: [EnrichmentRecord]
    @State private var selectedSenseID: UUID?
    @State private var editingMeaning = false
    @State private var meaningDraft = ""
    @State private var editingDefinition = false
    @State private var definitionDraft = ""
    @State private var editingExamples = false
    @State private var examplesDraft: [ExampleItem] = []
    @State private var addingSense = false
    @State private var newMeaning = ""
    @State private var alertMessage: String?
    @State private var candidates: [ImageCandidate] = []
    @State private var imageMessage: String?
    @State private var isSearchingImages = false
    @State private var photo: PhotosPickerItem?
    @State private var askingTopic = false
    @State private var deleteSenseTarget: SenseRecord?
    @State private var topicDraft = ""
    @FocusState private var meaningFocused: Bool
    @FocusState private var newSenseFocused: Bool

    private var senses: [SenseRecord] { allSenses.filter { $0.lexemeID == lexeme.id }.sorted { $0.createdAt < $1.createdAt } }
    private var selectedSense: SenseRecord? { senses.first(where: { $0.id == (selectedSenseID ?? senses.first?.id) }) }
    private var activeJob: JobRecord? { jobs.first(where: { $0.targetID == lexeme.id && ["queued", "processing", "failed", "partial"].contains($0.status) }) }
    private var image: MediaRecord? {
        allMedia.first(where: { $0.ownerID == selectedSense?.id }) ??
        allMedia.first(where: { $0.ownerID == lexeme.id })
    }
    private var linkedExamples: [ExampleLinkRecord] { allExampleLinks.filter { $0.senseID == selectedSense?.id } }
    private var expansions: [EnrichmentRecord] { allEnrichments.filter { $0.ownerID == selectedSense?.id }.sorted { $0.groupKey < $1.groupKey } }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(lexeme.headword).font(.largeTitle.weight(.semibold))
                        Spacer()
                        Button { Task { await SpeechService.shared.play(lexeme.headword, recordedURL: selectedSense?.pronunciationAudioURL) } } label: {
                            Image(systemName: "speaker.wave.2.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("Nghe phát âm")
                    }
                    if let sense = selectedSense, let ipa = sense.ipa, !ipa.isEmpty { Text(ipa).font(.title3).foregroundStyle(.secondary) }
                    if let sense = selectedSense, let pos = sense.partOfSpeech, !pos.isEmpty { Text(pos).font(.subheadline).foregroundStyle(.secondary) }
                    StatusLine(status: activeJob?.status ?? lexeme.status)
                    Toggle("Yêu thích", isOn: $lexeme.isFavorite).tint(.orange)
                }.padding(.vertical, 6)
            }

            Section("Nghĩa") {
                if let suggestion = lexeme.suggestedLemma {
                    Label("Có thể sai chính tả hoặc dạng từ", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                    Text("Đề xuất: \(suggestion)")
                    Button("Dùng ‘\(suggestion)’ cho mục này") { acceptLemmaSuggestion(suggestion) }
                }
                if senses.count > 1 {
                    Picker("Nghĩa đang xem", selection: Binding(get: { selectedSense?.id ?? senses[0].id }, set: { selectedSenseID = $0 })) {
                        ForEach(senses) { sense in
                            Text((sense.selectedMeaning?.isEmpty == false ? sense.selectedMeaning : nil)
                                 ?? (sense.originalMeaning.isEmpty ? "Nghĩa chưa chọn" : sense.originalMeaning)).tag(sense.id)
                        }
                    }
                }
                if let sense = selectedSense {
                    if !sense.originalMeaning.isEmpty {
                        LabeledContent("Bạn nhập", value: sense.originalMeaning)
                    }
                    if let suggested = sense.suggestedMeaning, !suggested.isEmpty {
                        LabeledContent("Nghĩa đề xuất", value: suggested)
                        Button("Xác nhận nghĩa đề xuất") { sense.selectedMeaning = suggested; sense.confirmationStatus = "confirmed"; markEdited(sense, field: "selectedMeaning") }
                    }
                    if let selected = sense.selectedMeaning, !selected.isEmpty {
                        LabeledContent("Nghĩa đang dùng", value: selected)
                    }
                    if editingDefinition {
                        TextEditor(text: $definitionDraft).frame(minHeight: 88)
                            .accessibilityLabel("Định nghĩa tiếng Anh")
                        HStack {
                            Button("Lưu định nghĩa") {
                                let value = definitionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                sense.definitionEn = value.isEmpty ? nil : value
                                markEdited(sense, field: "definitionEn")
                                editingDefinition = false
                            }
                            Button("Hủy") { editingDefinition = false }
                        }
                    } else {
                        if let definition = sense.definitionEn { Text(definition).font(.body) }
                        Button(sense.definitionEn == nil ? "Thêm định nghĩa" : "Chỉnh định nghĩa") {
                            definitionDraft = sense.definitionEn ?? ""
                            editingDefinition = true
                        }
                    }
                    if let definitions = JSONValue.decode([String].self, from: sense.candidateSensesJSON), !definitions.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Các cách hiểu cần bạn chọn").font(.subheadline.weight(.semibold))
                            ForEach(definitions, id: \.self) { candidate in
                                Button { selectCandidate(candidate, sense: sense) } label: {
                                    HStack(alignment: .top) {
                                        Text(candidate).multilineTextAlignment(.leading)
                                        Spacer()
                                        Image(systemName: "arrow.turn.down.right")
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if let definitions = JSONValue.decode([String].self, from: sense.dictionaryDefinitionsJSON), !definitions.isEmpty {
                        DisclosureGroup("Định nghĩa từ điển") {
                            ForEach(definitions, id: \.self) { Text($0).font(.subheadline) }
                        }
                    }
                    if sense.confirmationStatus == "needsReview" {
                        Label("Nghĩa cần bạn xác nhận", systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
                    }
                    let missing = JSONValue.decode([String].self, from: sense.missingFieldsJSON) ?? []
                    if !missing.isEmpty {
                        Text("Còn thiếu: \(missing.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                    }
                    if editingMeaning {
                        TextField("Nghĩa tiếng Việt", text: $meaningDraft)
                            .focused($meaningFocused).accessibilityIdentifier("edit-meaning-field")
                        HStack {
                            Button("Lưu nghĩa") { sense.selectedMeaning = meaningDraft; sense.confirmationStatus = "userEdited"; markEdited(sense, field: "selectedMeaning"); editingMeaning = false }
                            Button("Hủy") { editingMeaning = false }
                        }
                    } else {
                        Button("Chỉnh nghĩa") { meaningDraft = sense.selectedMeaning ?? sense.originalMeaning; editingMeaning = true; meaningFocused = true }
                    }
                    Button("Xóa nghĩa này", role: .destructive) { deleteSenseTarget = sense }
                } else {
                    Text("Chưa có nghĩa. Bạn có thể nhập nghĩa hoặc tra cứu sau.").foregroundStyle(.secondary)
                }
                if addingSense {
                    TextField("Nghĩa tiếng Việt", text: $newMeaning)
                        .focused($newSenseFocused).accessibilityIdentifier("new-sense-field")
                    HStack {
                        Button("Thêm nghĩa") { addSense() }
                        Button("Hủy") { addingSense = false }
                    }
                } else {
                    Button("Thêm nghĩa") { newMeaning = ""; addingSense = true; newSenseFocused = true }
                }
            }

            if let sense = selectedSense {
                Section("Ví dụ") {
                    ForEach(sense.examples) { example in
                        VStack(alignment: .leading, spacing: 4) {
                            Button { SpeechService.shared.speak(example.english) } label: {
                                HStack(alignment: .top) { Text(example.english).foregroundStyle(.primary); Spacer(); Image(systemName: "speaker.wave.2") }
                            }.buttonStyle(.plain)
                            Text(example.vietnamese).font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                    ForEach(linkedExamples) { example in
                        VStack(alignment: .leading, spacing: 5) {
                            Button { SpeechService.shared.speak(example.originalText) } label: {
                                HStack(alignment: .top) { Text(example.originalText).foregroundStyle(.primary); Spacer(); Image(systemName: "speaker.wave.2") }
                            }.buttonStyle(.plain)
                            Text("Câu bạn chọn làm ngữ cảnh").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                    if editingExamples {
                        ForEach($examplesDraft) { $example in
                            VStack(spacing: 6) {
                                TextField("Câu tiếng Anh", text: $example.english, axis: .vertical)
                                    .lineLimit(2...5)
                                TextField("Bản dịch tiếng Việt", text: $example.vietnamese, axis: .vertical)
                                    .lineLimit(2...5)
                            }.padding(.vertical, 5)
                        }
                        Button("Thêm ví dụ") { examplesDraft.append(ExampleItem(english: "", vietnamese: "", source: "user")) }
                        HStack {
                            Button("Lưu ví dụ") {
                                let values = examplesDraft.filter {
                                    !$0.english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                    !$0.vietnamese.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                }
                                sense.examplesJSON = JSONValue.encode(values) ?? "[]"
                                markEdited(sense, field: "examples")
                                editingExamples = false
                            }
                            Button("Hủy") { editingExamples = false }
                        }
                    } else {
                        Button(sense.examples.isEmpty ? "Thêm ví dụ" : "Chỉnh ví dụ") {
                            examplesDraft = sense.examples
                            if examplesDraft.isEmpty { examplesDraft.append(ExampleItem(english: "", vietnamese: "", source: "user")) }
                            editingExamples = true
                        }
                    }
                }
            }

            if let sense = selectedSense, let source = sense.dictionarySource,
               let sourceURL = URL(string: source), !source.isEmpty {
                Section("Nguồn") { Link("Mở dữ liệu từ điển", destination: sourceURL) }
            }
            if let sense = selectedSense, let forms = JSONValue.decode([String].self, from: sense.formsJSON), !forms.isEmpty {
                Section("Dạng từ") { ForEach(forms, id: \.self) { Text($0) } }
            }
            if let sense = selectedSense, let collocations = JSONValue.decode([String].self, from: sense.collocationsJSON), !collocations.isEmpty {
                Section("Cụm thường gặp") { ForEach(collocations, id: \.self) { Text($0) } }
            }

            Section("Hình minh họa") {
                if let image, let local = image.relativePath,
                   let data = try? Data(contentsOf: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(local)),
                   let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                    Text("\(image.author) · \(image.license)").font(.caption).foregroundStyle(.secondary)
                    if let source = URL(string: image.sourceURL), !image.sourceURL.isEmpty {
                        Link("Mở trang nguồn", destination: source)
                    }
                    if let license = image.licenseURL, let licenseURL = URL(string: license) {
                        Link("Mở giấy phép", destination: licenseURL)
                    }
                } else if image == nil {
                    Text("Chưa có ảnh phù hợp với nghĩa này.").foregroundStyle(.secondary)
                }
                Button { Task { await searchImages() } } label: {
                    HStack { Text("Tìm ảnh trên Wikimedia Commons"); if isSearchingImages { Spacer(); ProgressView() } }
                }.disabled(isSearchingImages || selectedSense?.selectedMeaning == nil || !NetworkSettings.canCallService)
                PhotosPicker(selection: $photo, matching: .images) { Label("Chọn ảnh từ Photos", systemImage: "photo") }
                    .onChange(of: photo) { _, item in Task { await savePhoto(item) } }
                if let imageMessage { Text(imageMessage).font(.footnote).foregroundStyle(.secondary) }
                ForEach(candidates) { candidate in
                    Button {
                        Task { await saveCommonsImage(candidate) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            AsyncImage(url: URL(string: candidate.thumbnailURL)) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { Color.secondary.opacity(0.1).overlay { ProgressView() } }
                            }.frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.title).font(.subheadline).foregroundStyle(.primary)
                                Text("\(candidate.author) · \(candidate.license)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Ghi chú của bạn") {
                TextField("Ghi chú", text: $lexeme.note, axis: .vertical).lineLimit(2...6)
                    .onChange(of: lexeme.note) { _, _ in lexeme.updatedAt = .now }
            }

            Section("Mở rộng theo nhu cầu") {
                Text("Các nhóm này chỉ được yêu cầu khi bạn chạm. Mỗi nhóm lưu riêng và không thay ghi chú hay nghĩa đã chọn.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Tải họ từ, từ gần nghĩa và cấu trúc") {
                    enqueueExpansion(purpose: "associations", operation: "core",
                        groups: ["wordFamily", "synonyms", "antonyms", "structures", "registerNotes",
                                 "confusableWords", "commonMistakes", "stress", "syllables"])
                }
                Button("Giải thích cách dùng") {
                    enqueueExpansion(purpose: "usage", operation: "usage", groups: ["usageExplanation"])
                }
                Button("Tạo mẹo nhớ") {
                    enqueueExpansion(purpose: "memory", operation: "memory", groups: ["memoryTip"])
                }
                if askingTopic {
                    TextField("Chủ đề ví dụ", text: $topicDraft).accessibilityIdentifier("example-topic-field")
                    HStack {
                        Button("Tạo ví dụ") {
                            let topic = topicDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !topic.isEmpty else { return }
                            enqueueExpansion(purpose: "examples", operation: "examples",
                                             groups: ["themedExamples"], context: topic, force: true)
                            askingTopic = false
                        }
                        Button("Hủy") { askingTopic = false }
                    }
                } else {
                    let hasThemedExample = expansions.contains { $0.groupKey == "themedExamples" }
                    Button(hasThemedExample ? "Tạo lại ví dụ theo chủ đề" : "Thêm ví dụ theo chủ đề") {
                        topicDraft = expansions.first(where: { $0.groupKey == "themedExamples" })?.context ?? ""
                        askingTopic = true
                    }
                }
                ForEach(expansions) { record in
                    ExpansionRecordRow(record: record) {
                        let operation: String
                        switch record.groupKey {
                        case "usageExplanation": operation = "usage"
                        case "memoryTip": operation = "memory"
                        case "themedExamples": operation = "examples"
                        default: operation = "core"
                        }
                        enqueueExpansion(purpose: record.groupKey, operation: operation,
                            groups: [record.groupKey], context: record.context, force: true)
                    }
                }
            }

            if let activeJob {
                Section("Bổ sung nội dung") {
                    Text(activeJob.sanitizedError ?? (activeJob.status == "queued" ? "Mục đã lưu; chờ dịch vụ được cấu hình." : "Một số nội dung còn thiếu."))
                        .font(.footnote).foregroundStyle(.secondary)
                    if activeJob.status == "failed" || activeJob.status == "partial" {
                        Button("Thử lại") { activeJob.attemptCount = 0; activeJob.status = "queued"; activeJob.nextAttemptAt = nil; Task { await JobQueueProcessor.resume(context: modelContext) } }
                    }
                }
            }
        }
        .navigationTitle(lexeme.headword).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { SpeechService.shared.stop() } label: { Image(systemName: "stop.fill") }.accessibilityLabel("Dừng phát âm")
            }
        }
        .onDisappear { SpeechService.shared.stop() }
        .onChange(of: networkConsent) { _, allowed in if !allowed { candidates = [] } }
        .task(id: selectedSense?.id) {
            if UserDefaults.standard.bool(forKey: NetworkSettings.imageSearchKey), image == nil,
               NetworkSettings.canCallService { await searchImages() }
        }
        .alert("Lexora", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("Đóng", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
        .confirmationDialog("Xóa nghĩa này?", isPresented: Binding(
            get: { deleteSenseTarget != nil }, set: { if !$0 { deleteSenseTarget = nil } }), titleVisibility: .visible) {
                Button("Xóa nghĩa", role: .destructive) {
                    if let target = deleteSenseTarget { deleteSense(target) }
                    deleteSenseTarget = nil
                }
                Button("Hủy", role: .cancel) { deleteSenseTarget = nil }
            } message: { Text("Các nghĩa khác và câu độc lập vẫn được giữ. Tệp chỉ bị xóa khi không còn bản ghi nào dùng.") }
    }

    @discardableResult private func markEdited(_ sense: SenseRecord, field: String) -> Int {
        var fields = Set(JSONValue.decode([String].self, from: sense.userEditedFieldsJSON) ?? [])
        fields.insert(field)
        sense.userEditedFieldsJSON = JSONValue.encode(Array(fields)) ?? "[]"
        sense.updatedAt = .now
        lexeme.updatedAt = .now
        do {
            let targetID = lexeme.id
            let captures = try modelContext.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
            captures.forEach { $0.revision += 1 }
            return captures.map(\.revision).max() ?? 1
        } catch { }
        return 1
    }

    private func addSense() {
        let value = newMeaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let sense = SenseRecord(lexemeID: lexeme.id, originalMeaning: value,
                                selectedMeaning: value, confirmationStatus: "userProvided")
        modelContext.insert(sense)
        let revision = advanceRevision(for: lexeme.id)
        modelContext.insert(JobRecord(targetID: lexeme.id, targetType: "lexeme", revision: revision,
                                      groups: ["definition", "examples", "forms", "collocations"], senseID: sense.id))
        selectedSenseID = sense.id
        lexeme.updatedAt = .now
        addingSense = false
    }

    private func selectCandidate(_ value: String, sense: SenseRecord) {
        guard sense.selectedMeaning == nil || sense.selectedMeaning?.isEmpty == true else {
            alertMessage = "Mục đã có nghĩa được chọn. Hãy dùng ‘Chỉnh nghĩa’ nếu bạn muốn thay đổi."; return
        }
        sense.selectedMeaning = value
        sense.confirmationStatus = "userSelected"
        let revision = markEdited(sense, field: "selectedMeaning")
        let job = JobRecord(targetID: lexeme.id, targetType: "lexeme", revision: revision,
                            groups: ["meaning", "definition", "examples", "forms", "collocations"], senseID: sense.id)
        modelContext.insert(job)
        Task { await JobQueueProcessor.resume(context: modelContext) }
    }

    private func acceptLemmaSuggestion(_ value: String) {
        let normalized = SearchText.normalize(value)
        if allLexemes.contains(where: { $0.id != lexeme.id && SearchText.normalize($0.headword) == normalized }) {
            alertMessage = "Đã có mục ‘\(value)’. Hãy mở mục đó để so sánh; Lexora chưa tự gộp nghĩa."; return
        }
        var variants = JSONValue.decode([String].self, from: lexeme.variantsJSON) ?? []
        if !variants.contains(where: { SearchText.normalize($0) == SearchText.normalize(lexeme.headword) }) {
            variants.append(lexeme.headword)
            lexeme.variantsJSON = JSONValue.encode(variants) ?? "[]"
        }
        lexeme.headword = value
        lexeme.searchKey = normalized
        lexeme.suggestedLemma = nil
        lexeme.updatedAt = .now
        _ = advanceRevision(for: lexeme.id)
        alertMessage = "Đã đổi dạng từ sau khi bạn xác nhận. Nghĩa và câu ví dụ vẫn được giữ."
    }

    private func deleteSense(_ sense: SenseRecord) {
        let senseID = sense.id
        let targetMedia = allMedia.filter { $0.ownerID == senseID }
        let targetPronunciations = allPronunciations.filter { $0.ownerID == senseID }
        let retainedPaths = Set(allMedia.filter { $0.ownerID != senseID }.compactMap(\.relativePath) +
                                allPronunciations.filter { $0.ownerID != senseID }.compactMap(\.relativePath))
        let filesToRemove = Set((targetMedia.compactMap(\.relativePath) +
                                 targetPronunciations.compactMap(\.relativePath)).filter { !retainedPaths.contains($0) })
        do {
            try modelContext.transaction {
                for link in allExampleLinks where link.senseID == senseID {
                    if let sentenceID = link.sentenceID,
                       !allExampleLinks.contains(where: { $0.id != link.id && $0.sentenceID == sentenceID }),
                       let sentence = try? modelContext.fetch(FetchDescriptor<SentenceRecord>(
                            predicate: #Predicate { $0.id == sentenceID })).first,
                       !sentence.isInLibrary {
                        sentence.isInLibrary = true
                    }
                    modelContext.delete(link)
                }
                for job in jobs where job.targetID == lexeme.id && job.senseID == senseID { modelContext.delete(job) }
                for media in targetMedia { modelContext.delete(media) }
                for pronunciation in targetPronunciations { modelContext.delete(pronunciation) }
                for record in allEnrichments where record.ownerID == senseID { modelContext.delete(record) }
                modelContext.delete(sense)
                lexeme.status = senses.contains(where: { $0.id != senseID }) ? lexeme.status : "needsReview"
                lexeme.updatedAt = .now
            }
            for path in filesToRemove { try ImageStorage.deleteStoredMedia(relativePath: path) }
            if selectedSenseID == senseID { selectedSenseID = nil }
        } catch { alertMessage = "Chưa xóa được nghĩa. Hãy thử lại." }
    }

    @MainActor private func searchImages() async {
        guard NetworkSettings.canCallService, let baseURL = NetworkSettings.baseURL,
              let token = KeychainTokenStore.read(), let sense = selectedSense,
              let meaning = sense.selectedMeaning, !meaning.isEmpty else { return }
        isSearchingImages = true; imageMessage = nil
        defer { isSearchingImages = false }
        do {
            let response = try await EnrichmentClient.searchImages(baseURL: baseURL, token: token,
                requestId: UUID().uuidString, term: lexeme.headword, meaning: meaning)
            guard NetworkSettings.canCallService else { candidates = []; return }
            candidates = response.candidates
            if candidates.isEmpty { imageMessage = "Không tìm thấy ứng viên ảnh. Bạn vẫn có thể bỏ qua phần ảnh." }
        } catch { imageMessage = "Không tìm ảnh được. Kiểm tra kết nối hoặc thử lại sau." }
    }

    @MainActor private func saveCommonsImage(_ candidate: ImageCandidate) async {
        guard let url = URL(string: candidate.thumbnailURL), url.scheme == "https", url.host == "upload.wikimedia.org" else {
            imageMessage = "Nguồn ảnh không hợp lệ."; return
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  http.url?.scheme == "https", http.url?.host == "upload.wikimedia.org",
                  data.count <= 8_000_000,
                  let mime = http.value(forHTTPHeaderField: "Content-Type"), mime.hasPrefix("image/"),
                  UIImage(data: data) != nil else {
                throw URLError(.badServerResponse)
            }
            let relative = try ImageStorage.save(data, suggestedName: "\(lexeme.id.uuidString)-\(UUID().uuidString).img")
            persistImage(ownerID: selectedSense?.id ?? lexeme.id, ownerType: selectedSense == nil ? "lexeme" : "sense",
                imageURL: candidate.thumbnailURL, sourceURL: candidate.sourceURL, author: candidate.author,
                license: candidate.license, licenseURL: candidate.licenseURL, relativePath: relative)
            imageMessage = "Đã lưu ảnh và thông tin giấy phép trên thiết bị."
        } catch { imageMessage = "Tải ảnh thất bại; nghĩa và ví dụ vẫn được giữ nguyên." }
    }

    @MainActor private func savePhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), data.count <= 8_000_000,
                  UIImage(data: data) != nil else {
                imageMessage = "Ảnh không đọc được hoặc quá lớn."; return
            }
            let relative = try ImageStorage.save(data, suggestedName: "\(lexeme.id.uuidString)-photo.img")
            persistImage(ownerID: selectedSense?.id ?? lexeme.id, ownerType: selectedSense == nil ? "lexeme" : "sense",
                imageURL: "", sourceURL: "", author: "Ảnh do bạn chọn", license: "Quyền sử dụng do bạn quản lý",
                relativePath: relative)
            imageMessage = "Đã lưu ảnh riêng cùng mục."
        } catch { imageMessage = "Không lưu được ảnh. Học liệu khác vẫn nguyên vẹn." }
    }

    private func persistImage(ownerID: UUID, ownerType: String, imageURL: String, sourceURL: String,
                              author: String, license: String, licenseURL: String? = nil, relativePath: String) {
        let oldRecords = allMedia.filter { $0.ownerID == ownerID }
        let oldPaths = oldRecords.compactMap(\.relativePath).filter { oldPath in
            !allMedia.contains(where: { $0.ownerID != ownerID && $0.relativePath == oldPath }) &&
            !allPronunciations.contains(where: { $0.relativePath == oldPath })
        }
        do {
            try modelContext.transaction {
                for old in oldRecords { modelContext.delete(old) }
                modelContext.insert(MediaRecord(ownerID: ownerID, ownerType: ownerType, imageURL: imageURL,
                    sourceURL: sourceURL, author: author, license: license, licenseURL: licenseURL,
                    relativePath: relativePath, status: "ready"))
            }
        } catch {
            try? ImageStorage.deleteStoredMedia(relativePath: relativePath)
            imageMessage = "Không lưu được ảnh; ảnh và thông tin cũ vẫn được giữ."
            return
        }
        for path in oldPaths { try? ImageStorage.deleteStoredMedia(relativePath: path) }
        candidates = []
    }

    private func enqueueExpansion(purpose: String, operation: String, groups requestedGroups: [String],
                                  context value: String? = nil, force: Bool = false) {
        guard let sense = selectedSense else { alertMessage = "Hãy chọn hoặc thêm một nghĩa trước."; return }
        guard !(sense.selectedMeaning?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) else {
            alertMessage = "Hãy xác nhận nghĩa trước khi tạo nội dung mở rộng."; return
        }
        let groups = force ? requestedGroups : requestedGroups.filter { group in
            !allEnrichments.contains { $0.ownerID == sense.id && $0.groupKey == group }
        }
        guard !groups.isEmpty else { return }
        if jobs.contains(where: { $0.senseID == sense.id && $0.purpose == purpose &&
            ["queued", "processing"].contains($0.status) }) { return }
        let targetID = lexeme.id
        let revision: Int
        do {
            revision = try modelContext.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
                .map(\.revision).max() ?? 1
        } catch { revision = 1 }
        modelContext.insert(JobRecord(targetID: lexeme.id, targetType: "lexeme", revision: revision,
            purpose: purpose, groups: groups, senseID: sense.id, operation: operation, context: value))
        Task { await JobQueueProcessor.resume(context: modelContext) }
    }

    private func advanceRevision(for targetID: UUID) -> Int {
        do {
            let captures = try modelContext.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
            let nextRevision = (captures.map(\.revision).max() ?? 0) + 1
            for capture in captures { capture.revision = nextRevision }
            return nextRevision
        } catch { return 1 }
    }
}

private struct ExpansionRecordRow: View {
    @Bindable var record: EnrichmentRecord
    let regenerate: () -> Void
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if record.userEdited { Text("Bạn đã sửa").font(.caption2).foregroundStyle(.secondary) }
            }
            if editing {
                TextEditor(text: $draft).frame(minHeight: 76)
                    .accessibilityLabel("Nội dung nhóm \(title)")
                HStack {
                    Button("Lưu sửa đổi") { record.payloadJSON = draft; record.userEdited = true; record.updatedAt = .now; editing = false }
                    Button("Hủy") { editing = false }
                }
            } else {
                Text(record.payloadJSON).textSelection(.enabled)
                HStack {
                    Button("Chỉnh") { draft = record.payloadJSON; editing = true }
                    Button("Tạo lại nhóm này") { regenerate() }
                }.font(.caption)
            }
            if let pending = record.pendingPayloadJSON {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Bản đề xuất mới · chưa thay bản bạn sửa").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    Text(pending).font(.subheadline)
                    HStack {
                        Button("Dùng bản đề xuất") { record.payloadJSON = pending; record.pendingPayloadJSON = nil; record.userEdited = false; record.updatedAt = .now }
                        Button("Giữ bản của tôi") { record.pendingPayloadJSON = nil; record.updatedAt = .now }
                    }.font(.caption)
                }.padding(.top, 4)
            }
        }.padding(.vertical, 4)
    }

    private var title: String {
        switch record.groupKey {
        case "wordFamily": "Họ từ"
        case "synonyms": "Từ gần nghĩa"
        case "antonyms": "Từ trái nghĩa"
        case "structures": "Mẫu cấu trúc"
        case "registerNotes": "Sắc thái"
        case "confusableWords": "Từ dễ nhầm"
        case "commonMistakes": "Lỗi thường gặp"
        case "stress": "Trọng âm"
        case "syllables": "Âm tiết"
        case "usageExplanation": "Cách dùng"
        case "memoryTip": "Mẹo nhớ"
        case "themedExamples": "Ví dụ theo chủ đề"
        default: "Nội dung bổ sung"
        }
    }
}

struct SentenceDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var sentence: SentenceRecord
    @Query private var lexemes: [LexemeRecord]
    @Query private var senses: [SenseRecord]
    @Query private var links: [ExampleLinkRecord]
    @State private var lookupTerm: String?
    @State private var selectedChunkID: UUID?
    @State private var alertMessage: String?

    var body: some View {
        List {
            Section("Câu gốc") {
                Text(highlightedOriginal).font(.title3).textSelection(.enabled)
                TokenFlow(tokens: tokens) { term in lookupTerm = term }
                if let correction = sentence.correctionSuggestion {
                    LabeledContent("Gợi ý sửa", value: correction)
                }
                if let explanation = sentence.explanation { Text(explanation).font(.subheadline).foregroundStyle(.secondary) }
                Toggle("Hiện câu độc lập trong thư viện", isOn: $sentence.isInLibrary)
                    .onChange(of: sentence.isInLibrary) { _, _ in sentence.updatedAt = .now }
            }
            if let translation = sentence.detectedLanguage == "en" ? sentence.vietnamese : sentence.english {
                Section("Bản dịch") {
                    Text(translation)
                    if sentence.detectedLanguage == "vi", !translatedEnglishTokens.isEmpty {
                        TokenFlow(tokens: translatedEnglishTokens) { term in
                            lookupTerm = term
                        }
                    }
                    Button { SpeechService.shared.speak(sentence.detectedLanguage == "en" ? sentence.original : translation) } label: {
                        Label("Nghe câu tiếng Anh", systemImage: "speaker.wave.2")
                    }
                }
            }
            MissingFieldsSection(json: sentence.missingFieldsJSON)
            if !sentence.chunks.isEmpty {
                Section("Cụm trong ngữ cảnh") {
                    ForEach(sentence.chunks) { chunk in
                        SentenceChunkRow(chunk: chunk,
                            select: { selectedChunkID = chunk.id },
                            lookup: { lookupTerm = chunk.lemma },
                            speak: { SpeechService.shared.speak(chunk.surface) },
                            save: { saveChunk(chunk) })
                    }
                }
            } else {
                Section("Lưu cụm từ") {
                    Text("Chạm một từ trong câu để tra cục bộ, hoặc nhập cụm cần lưu.").font(.footnote).foregroundStyle(.secondary)
                    TokenFlow(tokens: tokens) { term in lookupTerm = term }
                }
            }
            if !sentenceExampleLinks.isEmpty {
                Section("Được dùng làm ví dụ") {
                    ForEach(sentenceExampleLinks) { link in
                        Text(link.originalText).font(.subheadline)
                    }
                }
            }
            Section {
                Button(role: .destructive) { hideOrDeleteSentence() } label: {
                    Text(sentence.isInLibrary ? "Gỡ câu khỏi thư viện" : "Xóa câu")
                }
            } footer: { Text("Nếu cụm từ đang dùng câu này làm ví dụ, nội dung ví dụ vẫn được giữ.") }
        }
        .navigationTitle("Câu").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) {
            Button { SpeechService.shared.stop() } label: { Image(systemName: "stop.fill") }.accessibilityLabel("Dừng phát âm")
        } }
        .onDisappear { SpeechService.shared.stop() }
        .sheet(item: Binding(get: { lookupTerm.map { LookupSelection(term: $0) } },
                             set: { lookupTerm = $0?.term })) { item in
            LocalLookupSheet(term: item.term)
        }
        .alert("Lexora", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("Đóng", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var tokens: [String] {
        sentence.original.split(whereSeparator: \.isWhitespace).map { token in
            String(token).trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        }.filter { !$0.isEmpty }
    }

    private var translatedEnglishTokens: [String] {
        guard let english = sentence.english else { return [] }
        return english.split(whereSeparator: \.isWhitespace).map { String($0) }
    }

    private var sentenceExampleLinks: [ExampleLinkRecord] {
        let sentenceID = sentence.id
        return links.filter { link in link.sentenceID == sentenceID }
    }

    private var highlightedOriginal: AttributedString {
        var result = AttributedString(sentence.original)
        guard let chunk = sentence.chunks.first(where: { $0.id == selectedChunkID }),
              chunk.tokenStart >= 0, chunk.tokenEnd > chunk.tokenStart,
              let regex = try? NSRegularExpression(pattern: #"\w+(?:['’\-]\w+)*"#) else { return result }
        let nsText = sentence.original as NSString
        let matches = regex.matches(in: sentence.original, range: NSRange(location: 0, length: nsText.length))
        guard chunk.tokenEnd <= matches.count else { return result }
        let first = matches[chunk.tokenStart].range
        let last = matches[chunk.tokenEnd - 1].range
        let selected = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
        guard let stringRange = Range(selected, in: sentence.original),
              let attributedRange = Range(stringRange, in: result) else { return result }
        result[attributedRange].backgroundColor = Color.accentColor.opacity(0.18)
        result[attributedRange].font = .system(size: 18, weight: .semibold)
        return result
    }

    private func saveChunk(_ chunk: ChunkItem) {
        selectedChunkID = chunk.id
        let headword = chunk.lemma.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headword.isEmpty else { return }
        let key = SearchText.normalize(headword)
        let lexeme: LexemeRecord
        if let existing = lexemes.first(where: { SearchText.normalize($0.headword) == key }) {
            lexeme = existing
        } else {
            let item = LexemeRecord(headword: headword, lexicalKind: .phrase)
            modelContext.insert(item)
            lexeme = item
        }
        let meaningKey = SearchText.normalize(chunk.meaningVi)
        let sense: SenseRecord
        if let existing = senses.first(where: {
            $0.lexemeID == lexeme.id && SearchText.normalize($0.selectedMeaning ?? $0.originalMeaning) == meaningKey
        }) {
            sense = existing
        } else {
            let item = SenseRecord(lexemeID: lexeme.id, originalMeaning: chunk.meaningVi,
                                   selectedMeaning: chunk.meaningVi, confirmationStatus: "contextSelected")
            modelContext.insert(item)
            let capture = CaptureRecord(rawInput: sentence.original, detectedKind: .sentence,
                                        selectedKind: .phrase, targetID: lexeme.id)
            modelContext.insert(capture)
            let targetID = lexeme.id
            let previousCaptures = (try? modelContext.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))) ?? []
            capture.revision = (previousCaptures.filter { $0.id != capture.id }.map(\.revision).max() ?? 0) + 1
            modelContext.insert(JobRecord(targetID: lexeme.id, targetType: "lexeme", revision: capture.revision,
                groups: ["definition", "examples", "forms", "collocations"], senseID: item.id))
            sense = item
        }
        let sentenceID = sentence.id
        let senseID = sense.id
        let exists = links.contains { $0.sentenceID == sentenceID && $0.senseID == senseID && $0.originalText == sentence.original }
        if !exists {
            modelContext.insert(ExampleLinkRecord(senseID: sense.id, sentenceID: sentence.id,
                originalText: sentence.original, tokenStart: chunk.tokenStart, tokenEnd: chunk.tokenEnd, source: "userSelectedContext"))
        }
        sentence.isInLibrary = false
        sentence.updatedAt = .now
        alertMessage = "Đã lưu ‘\(headword)’ và giữ câu gốc làm ví dụ."
    }

    private func hideOrDeleteSentence() {
        if links.contains(where: { $0.sentenceID == sentence.id }) {
            sentence.isInLibrary = false
            for link in links where link.sentenceID == sentence.id { link.sentenceID = nil }
        } else { modelContext.delete(sentence) }
    }
}

private struct SentenceChunkRow: View {
    let chunk: ChunkItem
    let select: () -> Void
    let lookup: () -> Void
    let speak: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Button(action: select) { Text(chunk.surface).font(.headline) }
                Spacer()
                Button("Tra cứu", action: lookup).font(.caption)
                Button(action: speak) {
                    Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
                }.accessibilityLabel("Nghe \(chunk.surface)")
            }
            Text("Dạng gốc: \(chunk.lemma)").font(.caption).foregroundStyle(.secondary)
            Text(chunk.meaningVi).font(.subheadline)
            Button("Lưu cụm và giữ câu làm ví dụ", action: save)
        }
        .padding(.vertical, 4)
    }
}

private struct MissingFieldsSection: View {
    let json: String

    private var fields: [String] {
        JSONValue.decode([String].self, from: json) ?? []
    }

    @ViewBuilder var body: some View {
        if !fields.isEmpty {
            Section("Còn thiếu") {
                Text(fields.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LookupSelection: Identifiable { var id = UUID(); var term: String }

private struct TokenFlow: View {
    let tokens: [String]
    let select: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 3) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                Button(token) { select(token) }
                    .buttonStyle(.plain).foregroundStyle(.tint)
                    .padding(.vertical, 2)
                    .accessibilityLabel("Tra cứu \(token)")
            }
        }.font(.body)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0; var y: CGFloat = 0; var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX; var y = bounds.minY; var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct LocalLookupSheet: View {
    let term: String
    @Environment(\.dismiss) private var dismiss
    @Query private var lexemes: [LexemeRecord]
    @Query private var senses: [SenseRecord]
    @State private var showingAdd = false
    private var matches: [LexemeRecord] { lexemes.filter { SearchText.normalize($0.headword) == SearchText.normalize(term) } }
    var body: some View {
        NavigationStack {
            List {
                if matches.isEmpty {
                    ContentUnavailableView("Chưa có trong thư viện", systemImage: "magnifyingglass",
                        description: Text("Tra cứu không tự tạo mục."))
                    Button("Thêm ‘\(term)’ vào sổ tay") { showingAdd = true }
                } else {
                    ForEach(matches) { lexeme in
                        NavigationLink { LexemeDetailView(lexeme: lexeme) } label: {
                            VStack(alignment: .leading) {
                                Text(lexeme.headword).font(.headline)
                                if let sense = senses.first(where: { $0.lexemeID == lexeme.id }) {
                                    Text(sense.selectedMeaning ?? sense.originalMeaning).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tra nhanh: \(term)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .sheet(isPresented: $showingAdd) { QuickAddView(initialText: term) }
        }
    }
}
