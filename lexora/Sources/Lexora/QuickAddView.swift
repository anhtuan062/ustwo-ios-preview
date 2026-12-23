import SwiftData
import SwiftUI

struct QuickAddView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var lexemes: [LexemeRecord]
    @Query private var senses: [SenseRecord]
    @Query private var jobs: [JobRecord]
    @FocusState private var inputFocused: Bool
    @State private var rawInput: String
    @State private var chosenKind: CaptureKind?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var savedID: UUID?
    @State private var showSaved = false
    @State private var showingPreview = false

    init(initialText: String = "") {
        _rawInput = State(initialValue: initialText)
    }

    private var parsed: ParsedCapture { CaptureParser.parse(rawInput) }
    private var canSave: Bool { !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving }

    var body: some View {
        NavigationStack {
            Form {
                Section("Ghi nhanh") {
                    TextEditor(text: $rawInput)
                        .frame(minHeight: 130)
                        .focused($inputFocused)
                        .accessibilityLabel("Từ, cụm từ hoặc câu")
                        .accessibilityIdentifier("quick-add-editor")
                    if !rawInput.isEmpty {
                        Text("Nhận diện: \((chosenKind ?? parsed.kind).title)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Picker("Loại nội dung", selection: Binding(
                            get: { chosenKind ?? parsed.kind }, set: { chosenKind = $0 })) {
                            ForEach(CaptureKind.allCases) { kind in Text(kind.title).tag(kind) }
                        }
                    }
                }
                Section {
                    Button("Xem trước") { showingPreview = true }
                        .disabled(!canSave)
                        .accessibilityIdentifier("quick-preview")
                    Button {
                        Task { await saveQuickly(previewResponse: nil, previewWasAttempted: false) }
                    } label: {
                        HStack { Spacer(); if isSaving { ProgressView() }; Text("Lưu nhanh").fontWeight(.semibold); Spacer() }
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("quick-save")
                    .accessibilityHint("Lưu nội dung trên thiết bị ngay, không cần mạng")
                    if let savedID {
                        NavigationLink("Mở mục vừa lưu", destination: SavedCaptureDestination(id: savedID))
                    }
                } footer: {
                    Text("Lưu nhanh chỉ lưu câu theo nội dung bạn nhập. Mục không đồng bộ ra ngoài trước khi bạn bật dịch vụ.")
                }
            }
            .navigationTitle("Thêm mục")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
            }
            .alert(errorMessage == nil ? "Đã lưu vào thư viện" : "Chưa lưu được", isPresented: Binding(
                get: { errorMessage != nil || showSaved }, set: { if !$0 { errorMessage = nil; showSaved = false } })) {
                    if showSaved {
                        Button("Tiếp tục nhập") { showSaved = false; inputFocused = true }
                        Button("Đóng") { showSaved = false; dismiss() }
                    } else {
                        Button("Đóng", role: .cancel) { errorMessage = nil }
                    }
                } message: { Text(errorMessage ?? "Bản gốc đã được lưu trên iPhone.") }
            .sheet(isPresented: $showingPreview) {
                QuickAddPreviewView(rawInput: rawInput, kind: chosenKind ?? parsed.kind) { response, attempted in
                    Task { await saveQuickly(previewResponse: response, previewWasAttempted: attempted) }
                }
            }
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { inputFocused = true } }
    }

    @MainActor private func saveQuickly(previewResponse: EnrichResponse?, previewWasAttempted: Bool) async {
        guard canSave else { return }
        isSaving = true
        let input = rawInput
        let detected = parsed
        let kind = chosenKind ?? detected.kind
        let capture = CaptureRecord(rawInput: input, detectedKind: detected.kind, selectedKind: kind)
        do {
            try modelContext.transaction {
                modelContext.insert(capture)
                if kind == .sentence || kind == .vietnameseSentence {
                    let language = kind == .vietnameseSentence ? "vi" : "en"
                    let sentence = SentenceRecord(original: input, detectedLanguage: language)
                    modelContext.insert(sentence)
                    capture.targetID = sentence.id
                    if let response = previewResponse, response.revision == capture.revision,
                       response.kind == "sentence" {
                        try JobQueueProcessor.applyPreview(response, targetID: sentence.id, targetType: "sentence",
                                                           senseID: nil, context: modelContext)
                    } else {
                        let job = JobRecord(targetID: sentence.id, targetType: "sentence", revision: capture.revision)
                        if previewWasAttempted { job.status = "partial"; job.sanitizedError = "Bản xem trước chưa hoàn tất; chạm Thử lại khi sẵn sàng." }
                        modelContext.insert(job)
                    }
                } else {
                    let lexicalKind: CaptureKind = kind == .word ? .word : .phrase
                    let lexeme: LexemeRecord
                    if let existing = lexemes.first(where: { CaptureDeduplication.sameLexeme($0.headword, detected.term) }) {
                        lexeme = existing
                    } else {
                        lexeme = LexemeRecord(headword: detected.term, lexicalKind: lexicalKind)
                        modelContext.insert(lexeme)
                    }
                    capture.targetID = lexeme.id
                    let meaning = detected.meaning
                    let existingSense = senses.first(where: {
                        $0.lexemeID == lexeme.id && CaptureDeduplication.sameMeaning($0.selectedMeaning ?? $0.originalMeaning, meaning)
                    })
                    let sense: SenseRecord
                    let isNewSense: Bool
                    if let existingSense {
                        sense = existingSense
                        isNewSense = false
                    } else {
                        sense = SenseRecord(lexemeID: lexeme.id, originalMeaning: meaning ?? "",
                            selectedMeaning: meaning, confirmationStatus: meaning == nil ? "needsReview" : "userProvided")
                        modelContext.insert(sense)
                        isNewSense = true
                    }
                    let targetID = lexeme.id
                    let priorCaptures = try modelContext.fetch(FetchDescriptor<CaptureRecord>(
                        predicate: #Predicate { $0.targetID == targetID }))
                    capture.revision = (priorCaptures.filter { $0.id != capture.id }.map(\.revision).max() ?? 0) + 1
                    let adjustedResponse: EnrichResponse? = previewResponse.map { value in
                        var current = value
                        current.revision = capture.revision
                        return current
                    }
                    if let response = adjustedResponse, response.revision == capture.revision,
                       response.kind == (lexicalKind == .word ? "word" : "phrase") {
                        try JobQueueProcessor.applyPreview(response, targetID: lexeme.id, targetType: "lexeme",
                                                           senseID: sense.id, context: modelContext)
                    } else if isNewSense || (sense.selectedMeaning?.isEmpty == false &&
                        sense.definitionEn == nil && sense.examplesJSON == "[]" &&
                        !jobs.contains(where: { $0.targetID == lexeme.id && $0.senseID == sense.id })) {
                        let job = JobRecord(targetID: lexeme.id, targetType: "lexeme",
                                            revision: capture.revision, senseID: sense.id)
                        if previewWasAttempted { job.status = "partial"; job.sanitizedError = "Bản xem trước chưa hoàn tất; chạm Thử lại khi sẵn sàng." }
                        modelContext.insert(job)
                    }
                    if isNewSense { lexeme.status = "queued"; lexeme.updatedAt = .now }
                }
            }
            savedID = capture.targetID
            rawInput = ""
            chosenKind = nil
            showSaved = true
            if !previewWasAttempted { Task { await JobQueueProcessor.resume(context: modelContext) } }
        } catch {
            modelContext.rollback()
            errorMessage = "Nội dung vẫn nằm trong ô nhập. Kiểm tra dung lượng thiết bị rồi thử lại."
        }
        isSaving = false
    }
}

private struct SavedCaptureDestination: View {
    let id: UUID
    @Query private var lexemes: [LexemeRecord]
    @Query private var sentences: [SentenceRecord]
    init(id: UUID) { self.id = id }
    var body: some View {
        if let lexeme = lexemes.first(where: { $0.id == id }) { LexemeDetailView(lexeme: lexeme) }
        else if let sentence = sentences.first(where: { $0.id == id }) { SentenceDetailView(sentence: sentence) }
        else { ContentUnavailableView("Không tìm thấy mục", systemImage: "questionmark.folder") }
    }
}
