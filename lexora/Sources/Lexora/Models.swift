import Foundation
import SwiftData

enum CaptureKind: String, Codable, CaseIterable, Identifiable {
    case word = "word"
    case phrase = "phrase"
    case sentence = "sentence"
    case vietnameseSentence = "vietnameseSentence"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .word: "Từ"
        case .phrase: "Từ và cụm từ"
        case .sentence, .vietnameseSentence: "Câu"
        }
    }
}

struct ExampleItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var english: String
    var vietnamese: String
    var source: String?
}

struct ChunkItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var surface: String
    var lemma: String
    var meaningVi: String
    var tokenStart: Int
    var tokenEnd: Int
}

@Model
final class CaptureRecord {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var idempotencyKey: String
    var rawInput: String
    var detectedKind: String
    var selectedKind: String
    var createdAt: Date
    var status: String
    var revision: Int
    var targetID: UUID?

    init(id: UUID = UUID(), idempotencyKey: String = UUID().uuidString, rawInput: String,
         detectedKind: CaptureKind, selectedKind: CaptureKind? = nil, createdAt: Date = .now,
         status: String = "saved", revision: Int = 1, targetID: UUID? = nil) {
        self.id = id
        self.idempotencyKey = idempotencyKey
        self.rawInput = rawInput
        self.detectedKind = detectedKind.rawValue
        self.selectedKind = (selectedKind ?? detectedKind).rawValue
        self.createdAt = createdAt
        self.status = status
        self.revision = revision
        self.targetID = targetID
    }
}

@Model
final class LexemeRecord {
    @Attribute(.unique) var id: UUID
    var headword: String
    var lexicalKind: String
    var searchKey: String
    var variantsJSON: String
    var suggestedLemma: String?
    var isFavorite: Bool
    var note: String
    var status: String
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), headword: String, lexicalKind: CaptureKind, note: String = "",
         createdAt: Date = .now) {
        self.id = id
        self.headword = headword
        self.lexicalKind = lexicalKind.rawValue
        self.searchKey = SearchText.normalize(headword)
        self.variantsJSON = "[]"
        self.suggestedLemma = nil
        self.isFavorite = false
        self.note = note
        self.status = "queued"
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}

@Model
final class SenseRecord {
    @Attribute(.unique) var id: UUID
    var lexemeID: UUID
    var partOfSpeech: String?
    var originalMeaning: String
    var suggestedMeaning: String?
    var selectedMeaning: String?
    var definitionEn: String?
    var confirmationStatus: String
    var missingFieldsJSON: String
    var notApplicableFieldsJSON: String
    var candidateSensesJSON: String
    var dictionaryDefinitionsJSON: String
    var dictionarySource: String?
    var ipa: String?
    var ipaSource: String?
    var pronunciationAudioURL: String?
    var examplesJSON: String
    var formsJSON: String
    var collocationsJSON: String
    var userEditedFieldsJSON: String
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), lexemeID: UUID, originalMeaning: String = "",
         selectedMeaning: String? = nil, confirmationStatus: String = "needsReview",
         createdAt: Date = .now) {
        self.id = id
        self.lexemeID = lexemeID
        self.partOfSpeech = nil
        self.originalMeaning = originalMeaning
        self.suggestedMeaning = nil
        self.selectedMeaning = selectedMeaning
        self.definitionEn = nil
        self.confirmationStatus = confirmationStatus
        self.missingFieldsJSON = "[]"
        self.notApplicableFieldsJSON = "[]"
        self.candidateSensesJSON = "[]"
        self.dictionaryDefinitionsJSON = "[]"
        self.dictionarySource = nil
        self.ipa = nil
        self.ipaSource = nil
        self.pronunciationAudioURL = nil
        self.examplesJSON = "[]"
        self.formsJSON = "[]"
        self.collocationsJSON = "[]"
        self.userEditedFieldsJSON = "[]"
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var examples: [ExampleItem] { JSONValue.decode([ExampleItem].self, from: examplesJSON) ?? [] }
}

@Model
final class SentenceRecord {
    @Attribute(.unique) var id: UUID
    var original: String
    var detectedLanguage: String
    var english: String?
    var vietnamese: String?
    var correctionSuggestion: String?
    var explanation: String?
    var chunksJSON: String
    var missingFieldsJSON: String
    var notApplicableFieldsJSON: String
    var isInLibrary: Bool
    var note: String
    var status: String
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), original: String, detectedLanguage: String, isInLibrary: Bool = true,
         createdAt: Date = .now) {
        self.id = id
        self.original = original
        self.detectedLanguage = detectedLanguage
        self.english = detectedLanguage == "en" ? original : nil
        self.vietnamese = detectedLanguage == "vi" ? original : nil
        self.correctionSuggestion = nil
        self.explanation = nil
        self.chunksJSON = "[]"
        self.missingFieldsJSON = "[]"
        self.notApplicableFieldsJSON = "[]"
        self.isInLibrary = isInLibrary
        self.note = ""
        self.status = "queued"
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var chunks: [ChunkItem] { JSONValue.decode([ChunkItem].self, from: chunksJSON) ?? [] }
}

@Model
final class ExampleLinkRecord {
    @Attribute(.unique) var id: UUID
    var senseID: UUID
    var sentenceID: UUID?
    var originalText: String
    var tokenStart: Int?
    var tokenEnd: Int?
    var source: String
    var createdAt: Date

    init(id: UUID = UUID(), senseID: UUID, sentenceID: UUID? = nil, originalText: String,
         tokenStart: Int? = nil, tokenEnd: Int? = nil, source: String = "user",
         createdAt: Date = .now) {
        self.id = id
        self.senseID = senseID
        self.sentenceID = sentenceID
        self.originalText = originalText
        self.tokenStart = tokenStart
        self.tokenEnd = tokenEnd
        self.source = source
        self.createdAt = createdAt
    }
}

@Model
final class PronunciationRecord {
    @Attribute(.unique) var id: UUID
    var ownerID: UUID
    var ownerType: String
    var accent: String
    var ipa: String?
    var source: String
    var audioURL: String?
    var relativePath: String?
    var status: String

    init(ownerID: UUID, ownerType: String, accent: String = "", ipa: String? = nil,
         source: String = "", audioURL: String? = nil, relativePath: String? = nil,
         status: String = "missing") {
        self.id = UUID()
        self.ownerID = ownerID
        self.ownerType = ownerType
        self.accent = accent
        self.ipa = ipa
        self.source = source
        self.audioURL = audioURL
        self.relativePath = relativePath
        self.status = status
    }
}

@Model
final class MediaRecord {
    @Attribute(.unique) var id: UUID
    var ownerID: UUID
    var ownerType: String
    var imageURL: String
    var sourceURL: String
    var author: String
    var license: String
    var licenseURL: String?
    var relativePath: String?
    var status: String

    init(ownerID: UUID, ownerType: String, imageURL: String, sourceURL: String,
         author: String, license: String, licenseURL: String? = nil,
         relativePath: String? = nil, status: String = "remote") {
        self.id = UUID()
        self.ownerID = ownerID
        self.ownerType = ownerType
        self.imageURL = imageURL
        self.sourceURL = sourceURL
        self.author = author
        self.license = license
        self.licenseURL = licenseURL
        self.relativePath = relativePath
        self.status = status
    }
}

@Model
final class EnrichmentRecord {
    @Attribute(.unique) var id: UUID
    var ownerID: UUID
    var ownerType: String
    var groupKey: String
    var payloadJSON: String
    var pendingPayloadJSON: String?
    var context: String?
    var source: String
    var version: Int
    var userEdited: Bool
    var updatedAt: Date

    init(ownerID: UUID, ownerType: String, groupKey: String, payloadJSON: String,
         source: String, version: Int = 1, userEdited: Bool = false,
         pendingPayloadJSON: String? = nil, context: String? = nil, updatedAt: Date = .now) {
        self.id = UUID()
        self.ownerID = ownerID
        self.ownerType = ownerType
        self.groupKey = groupKey
        self.payloadJSON = payloadJSON
        self.pendingPayloadJSON = pendingPayloadJSON
        self.context = context
        self.source = source
        self.version = version
        self.userEdited = userEdited
        self.updatedAt = updatedAt
    }
}

@Model
final class JobRecord {
    @Attribute(.unique) var id: UUID
    var purpose: String
    var idempotencyKey: String
    var targetID: UUID
    var targetType: String
    var senseID: UUID?
    var operation: String
    var context: String?
    var revision: Int
    var groupsJSON: String
    var attemptCount: Int
    var nextAttemptAt: Date?
    var sanitizedError: String?
    var status: String
    var createdAt: Date

    init(targetID: UUID, targetType: String, revision: Int, purpose: String = "core",
         groups: [String] = ["meaning", "definition", "examples", "forms", "collocations"],
         senseID: UUID? = nil, operation: String? = nil, context: String? = nil,
         idempotencyKey: String = UUID().uuidString, createdAt: Date = .now) {
        self.id = UUID()
        self.purpose = purpose
        self.idempotencyKey = idempotencyKey
        self.targetID = targetID
        self.targetType = targetType
        self.senseID = senseID
        self.operation = operation ?? (["examples", "usage", "memory"].contains(purpose) ? purpose : "core")
        self.context = context
        self.revision = revision
        self.groupsJSON = JSONValue.encode(groups) ?? "[]"
        self.attemptCount = 0
        self.nextAttemptAt = nil
        self.sanitizedError = nil
        self.status = "queued"
        self.createdAt = createdAt
    }
}

enum JSONValue {
    static func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode<T: Decodable>(_ type: T.Type, from value: String) -> T? {
        guard let data = value.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
