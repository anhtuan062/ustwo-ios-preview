import SwiftUI

struct QuickAddPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    let rawInput: String
    let kind: CaptureKind
    let onSave: (EnrichResponse?, Bool) -> Void
    @State private var response: EnrichResponse?
    @State private var statusText = ""
    @State private var isLoading = false
    @State private var wasAttempted = false

    private var parsed: ParsedCapture { CaptureParser.parse(rawInput) }
    private var serviceKind: String {
        kind == .word ? "word" : (kind == .phrase ? "phrase" : "sentence")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Nội dung gốc") {
                    Text(rawInput).textSelection(.enabled)
                    LabeledContent("Kiểu", value: kind.title)
                    Text(statusText).font(.footnote).foregroundStyle(.secondary)
                }
                if isLoading { Section { ProgressView("Đang tạo bản xem trước…") } }
                if let data = response?.data {
                    if let lemma = data.suggestedLemma {
                        Section("Cần bạn xác nhận") { Text("Có thể bạn muốn viết ‘\(lemma)’. Lexora chưa tự đổi từ.") }
                    }
                    if let meaning = data.suggestedMeaningVi {
                        Section("Nghĩa đề xuất · chưa đối chiếu") { Text(meaning) }
                    }
                    if let definition = data.definitionEn { Section("Định nghĩa tiếng Anh") { Text(definition) } }
                    if let translation = data.english ?? data.vietnamese { Section("Bản dịch") { Text(translation) } }
                    if !data.examples.orEmpty.isEmpty {
                        Section("Ví dụ") {
                            ForEach(data.examples.orEmpty) { example in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(example.english)
                                    Text(example.vietnamese).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if !data.chunks.orEmpty.isEmpty {
                        Section("Cụm được nhận diện · chưa lưu từ nào") {
                            ForEach(data.chunks.orEmpty) { chunk in Text("\(chunk.surface) → \(chunk.lemma) · \(chunk.meaningVi)") }
                        }
                    }
                    if let result = response {
                        Section("Nguồn và trạng thái") {
                            Text(result.validation == "userProvided" ? "Nghĩa do bạn cung cấp" : "Nội dung đề xuất chưa được xác minh")
                            ForEach(result.sources, id: \.id) { Text($0.label).font(.footnote) }
                            ForEach(result.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                            if !result.missingFields.isEmpty { Text("Còn thiếu: \(result.missingFields.joined(separator: ", "))").font(.footnote) }
                            if !result.notApplicableFields.isEmpty { Text("Không áp dụng: \(result.notApplicableFields.joined(separator: ", "))").font(.footnote) }
                        }
                    }
                }
                Section {
                    Button("Lưu mục này") { onSave(response, wasAttempted); dismiss() }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("preview-save")
                } footer: { Text("Hủy bản xem trước không tạo mục, liên kết hoặc tệp trong thư viện.") }
            }
            .navigationTitle("Xem trước")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Hủy") { dismiss() }.accessibilityIdentifier("preview-cancel")
            } }
            .task { await loadPreview() }
        }
    }

    @MainActor private func loadPreview() async {
        guard !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { statusText = "Nhập nội dung trước."; return }
        guard NetworkSettings.canCallService, let baseURL = NetworkSettings.baseURL,
              let token = KeychainTokenStore.read() else {
            statusText = "Chỉ phân loại cục bộ. Hãy cấu hình HTTPS, token và quyền tra cứu nếu muốn gọi dịch vụ."
            return
        }
        isLoading = true
        wasAttempted = true
        statusText = "Đang gửi nội dung hiện tại và nghĩa đã chọn tới backend."
        defer { isLoading = false }
        let requestID = UUID().uuidString
        let body = EnrichRequest(requestId: requestID, revision: 1, operation: "core",
            input: .init(raw: rawInput, kind: serviceKind,
                term: kind == .word || kind == .phrase ? parsed.term : nil,
                meaningVi: kind == .word || kind == .phrase ? parsed.meaning : nil),
            fields: ["meaning", "definition", "examples", "forms", "collocations", "translation", "explanation", "chunks"],
            locale: "vi")
        switch await EnrichmentClient.enrich(baseURL: baseURL, token: token, requestBody: body) {
        case .success(let value): response = value; statusText = "Đã nhận phản hồi có cấu trúc. Chưa có gì được lưu."
        case .failure(let error): response = nil; statusText = "Chưa lấy được bổ sung: \(error.message) Bạn vẫn có thể lưu bản gốc offline."
        }
    }
}

private extension Optional where Wrapped == [ExampleItem] {
    var orEmpty: [ExampleItem] { self ?? [] }
}

private extension Optional where Wrapped == [ChunkItem] {
    var orEmpty: [ChunkItem] { self ?? [] }
}
