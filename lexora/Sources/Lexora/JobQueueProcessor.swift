import Foundation
import SwiftData

private struct JobSnapshot: Sendable {
    var jobID: UUID
    var requestID: String
    var targetID: UUID
    var targetType: String
    var senseID: UUID?
    var purpose: String
    var operation: String
    var context: String?
    var revision: Int
    var groups: [String]
    var rawInput: String
    var term: String?
    var meaning: String?
    var kind: String
}

private struct JobCompletion: Sendable {
    var snapshot: JobSnapshot
    var result: Result<EnrichResponse, ServiceFailure>
}

@MainActor enum JobQueueProcessor {
    private static var isRunning = false

    static func applyPreview(_ response: EnrichResponse, targetID: UUID, targetType: String,
                             senseID: UUID?, context: ModelContext) throws {
        let captures = try context.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
        guard captures.contains(where: { $0.revision == response.revision }) else {
            throw ServiceFailure(message: "Bản xem trước đã cũ. Hãy xem lại trước khi lưu.",
                                 statusCode: nil, retryAfter: nil, retryable: false)
        }
        if targetType == "lexeme" {
            let lexemes = try context.fetch(FetchDescriptor<LexemeRecord>(predicate: #Predicate { $0.id == targetID }))
            guard let lexeme = lexemes.first, let senseID else { return }
            let senses = try context.fetch(FetchDescriptor<SenseRecord>(predicate: #Predicate { $0.id == senseID }))
            guard let sense = senses.first else { return }
            apply(response.data, sources: response.sources, missing: response.missingFields,
                  notApplicable: response.notApplicableFields, to: sense)
            lexeme.suggestedLemma = response.data?.suggestedLemma
            lexeme.status = response.status
        } else {
            let sentences = try context.fetch(FetchDescriptor<SentenceRecord>(predicate: #Predicate { $0.id == targetID }))
            guard let sentence = sentences.first else { return }
            apply(response.data, missing: response.missingFields,
                  notApplicable: response.notApplicableFields, to: sentence)
            sentence.status = response.status
        }
        if response.status == "partial" {
            let job = JobRecord(targetID: targetID, targetType: targetType, revision: response.revision,
                                senseID: senseID)
            job.status = "partial"
            job.sanitizedError = "Bản xem trước đã lưu. Một số phần vẫn cần cấu hình hoặc thử lại riêng."
            context.insert(job)
        }
    }

    static func resume(context: ModelContext) async {
        guard !isRunning, NetworkSettings.canCallService,
              let baseURL = NetworkSettings.baseURL, let token = KeychainTokenStore.read() else { return }
        isRunning = true
        defer { isRunning = false }

        do {
            let allJobs = try context.fetch(FetchDescriptor<JobRecord>())
            for job in allJobs where job.status == "processing" { job.status = "queued" }
            let now = Date.now
            let pending = allJobs.filter {
                $0.status == "queued" &&
                ($0.nextAttemptAt == nil || $0.nextAttemptAt! <= now) && $0.attemptCount < 3
            }.sorted { $0.createdAt < $1.createdAt }
            for job in pending { job.status = "processing" }
            try context.save()
            var snapshots: [JobSnapshot] = []
            for job in pending {
                if let value = snapshot(for: job, context: context) { snapshots.append(value) }
                else { context.delete(job) }
            }
            guard !snapshots.isEmpty else { try context.save(); return }

            await withTaskGroup(of: JobCompletion.self) { group in
                var iterator = snapshots.makeIterator()
                for _ in 0..<min(2, snapshots.count) {
                    if let next = iterator.next() { add(next, baseURL: baseURL, token: token, to: &group) }
                }
                while let completion = await group.next() {
                    apply(completion, context: context)
                    if let next = iterator.next() { add(next, baseURL: baseURL, token: token, to: &group) }
                }
            }
            try context.save()
        } catch {
            // Persisted jobs remain recoverable at the next foreground launch.
        }
    }

    private static func add(_ snapshot: JobSnapshot, baseURL: URL, token: String,
                            to group: inout TaskGroup<JobCompletion>) {
        group.addTask {
            let request = EnrichRequest(requestId: snapshot.requestID, revision: snapshot.revision,
                operation: snapshot.operation, input: .init(raw: snapshot.rawInput, kind: snapshot.kind,
                    term: snapshot.term, meaningVi: snapshot.meaning, context: snapshot.context), fields: snapshot.groups)
            return JobCompletion(snapshot: snapshot,
                result: await EnrichmentClient.enrich(baseURL: baseURL, token: token, requestBody: request))
        }
    }

    private static func snapshot(for job: JobRecord, context: ModelContext) -> JobSnapshot? {
        do {
            let jobID = job.id
            let savedJobs = try context.fetch(FetchDescriptor<JobRecord>(predicate: #Predicate { $0.id == jobID }))
            guard savedJobs.first != nil else { return nil }
            let targetID = job.targetID
            let captures = try context.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
            guard let capture = captures.filter({ $0.revision == job.revision })
                .max(by: { $0.createdAt < $1.createdAt }) else { return nil }
            let parsed = CaptureParser.parse(capture.rawInput)
            let groups = JSONValue.decode([String].self, from: job.groupsJSON) ?? []
            var term: String?
            var meaning: String?
            if job.targetType == "lexeme" {
                let lexemes = try context.fetch(FetchDescriptor<LexemeRecord>(predicate: #Predicate { $0.id == targetID }))
                guard let lexeme = lexemes.first else { return nil }
                term = lexeme.headword
                let requestedSenseID = job.senseID
                let senses = try context.fetch(FetchDescriptor<SenseRecord>(predicate: #Predicate { $0.id == requestedSenseID }))
                meaning = senses.first?.selectedMeaning
            } else {
                let sentences = try context.fetch(FetchDescriptor<SentenceRecord>(predicate: #Predicate { $0.id == targetID }))
                guard !sentences.isEmpty else { return nil }
            }
            return JobSnapshot(jobID: job.id, requestID: job.idempotencyKey, targetID: targetID,
                targetType: job.targetType, senseID: job.senseID, purpose: job.purpose, operation: job.operation,
                context: job.context, revision: job.revision, groups: groups, rawInput: capture.rawInput,
                term: term, meaning: meaning, kind: job.targetType == "lexeme"
                    ? (capture.selectedKind == CaptureKind.phrase.rawValue ? "phrase" : "word") : "sentence")
        } catch { return nil }
    }

    private static func apply(_ completion: JobCompletion, context: ModelContext) {
        let snapshot = completion.snapshot
        do {
            let jobID = snapshot.jobID
            let jobs = try context.fetch(FetchDescriptor<JobRecord>(predicate: #Predicate { $0.id == jobID }))
            guard let job = jobs.first else { return }
            let targetID = snapshot.targetID
            let captures = try context.fetch(FetchDescriptor<CaptureRecord>(predicate: #Predicate { $0.targetID == targetID }))
            guard captures.contains(where: { $0.revision == snapshot.revision }) else {
                context.delete(job)
                return
            }

            switch completion.result {
            case .success(let response):
                guard response.requestId == snapshot.requestID, response.revision == snapshot.revision else {
                    job.status = "failed"; job.sanitizedError = "Phản hồi không khớp yêu cầu."; return
                }
                if snapshot.targetType == "lexeme" {
                    let lexemes = try context.fetch(FetchDescriptor<LexemeRecord>(predicate: #Predicate { $0.id == targetID }))
                    guard let lexeme = lexemes.first else { context.delete(job); return }
                    guard let senseID = snapshot.senseID else { return }
                    let senses = try context.fetch(FetchDescriptor<SenseRecord>(predicate: #Predicate { $0.id == senseID }))
                    guard let sense = senses.first, sense.lexemeID == targetID else { context.delete(job); return }
                    if snapshot.purpose == "core" {
                        apply(response.data, sources: response.sources, missing: response.missingFields,
                              notApplicable: response.notApplicableFields, to: sense)
                        if let suggested = response.data?.suggestedLemma,
                           SearchText.normalize(suggested) != SearchText.normalize(lexeme.headword) { lexeme.suggestedLemma = suggested }
                        lexeme.status = response.status
                    } else {
                        applyExpansion(response.data, ownerID: sense.id, ownerType: "sense",
                                       groups: snapshot.groups, operation: snapshot.purpose,
                                       userContext: snapshot.context, context: context)
                    }
                } else {
                    let sentences = try context.fetch(FetchDescriptor<SentenceRecord>(predicate: #Predicate { $0.id == targetID }))
                    guard let sentence = sentences.first else { context.delete(job); return }
                    apply(response.data, missing: response.missingFields,
                          notApplicable: response.notApplicableFields, to: sentence)
                    sentence.status = response.status
                }
                job.status = response.status
                job.sanitizedError = response.errors.values.first
                if response.status == "partial" { job.nextAttemptAt = nil }
            case .failure(let failure):
                job.attemptCount += 1
                job.sanitizedError = failure.message
                if let delay = RetryPolicy.delay(attempt: job.attemptCount, retryAfter: failure.retryAfter,
                                                 jitterUnit: Double.random(in: 0...1), retryable: failure.retryable) {
                    job.nextAttemptAt = Date.now.addingTimeInterval(delay)
                    job.status = "queued"
                } else {
                    job.status = "failed"
                    let lexemes = try context.fetch(FetchDescriptor<LexemeRecord>(predicate: #Predicate { $0.id == targetID }))
                    lexemes.first?.status = "failed"
                    let sentences = try context.fetch(FetchDescriptor<SentenceRecord>(predicate: #Predicate { $0.id == targetID }))
                    sentences.first?.status = "failed"
                }
            }
        } catch { }
    }

    private static func apply(_ data: EnrichmentData?, sources: [SourceAttribution], missing: [String],
                              notApplicable: [String], to sense: SenseRecord) {
        guard let data else { return }
        sense.missingFieldsJSON = JSONValue.encode(missing) ?? "[]"
        sense.notApplicableFieldsJSON = JSONValue.encode(notApplicable) ?? "[]"
        let edited = Set(JSONValue.decode([String].self, from: sense.userEditedFieldsJSON) ?? [])
        if !edited.contains("partOfSpeech"), let value = data.partOfSpeech { sense.partOfSpeech = value }
        if !edited.contains("suggestedMeaning"), let value = data.suggestedMeaningVi { sense.suggestedMeaning = value }
        if !edited.contains("candidateSenses"), let values = data.candidateSenses {
            sense.candidateSensesJSON = JSONValue.encode(values) ?? "[]"
        }
        if sense.dictionaryDefinitionsJSON == "[]", let values = data.dictionaryDefinitions {
            sense.dictionaryDefinitionsJSON = JSONValue.encode(values) ?? "[]"
        }
        if !edited.contains("definitionEn"), sense.definitionEn == nil { sense.definitionEn = data.definitionEn }
        if !edited.contains("ipa"), sense.ipa == nil { sense.ipa = data.ipa }
        if !edited.contains("examples"), sense.examplesJSON == "[]", let values = data.examples {
            sense.examplesJSON = JSONValue.encode(values) ?? "[]"
        }
        if !edited.contains("forms"), sense.formsJSON == "[]", let values = data.forms {
            sense.formsJSON = JSONValue.encode(values) ?? "[]"
        }
        if !edited.contains("collocations"), sense.collocationsJSON == "[]", let values = data.collocations {
            sense.collocationsJSON = JSONValue.encode(values) ?? "[]"
        }
        if let source = sources.first(where: { $0.kind == "dictionary" }) {
            if sense.dictionarySource == nil { sense.dictionarySource = source.url }
            if sense.ipaSource == nil && data.ipa != nil { sense.ipaSource = source.id }
        }
        if sense.pronunciationAudioURL == nil { sense.pronunciationAudioURL = data.pronunciationAudioURL }
        sense.updatedAt = .now
    }

    private static func apply(_ data: EnrichmentData?, missing: [String], notApplicable: [String],
                              to sentence: SentenceRecord) {
        guard let data else { return }
        sentence.missingFieldsJSON = JSONValue.encode(missing) ?? "[]"
        sentence.notApplicableFieldsJSON = JSONValue.encode(notApplicable) ?? "[]"
        if sentence.english == nil { sentence.english = data.english }
        if sentence.vietnamese == nil { sentence.vietnamese = data.vietnamese }
        if sentence.explanation == nil { sentence.explanation = data.explanation }
        if sentence.correctionSuggestion == nil { sentence.correctionSuggestion = data.correctionSuggestion }
        if sentence.chunksJSON == "[]", let chunks = data.chunks { sentence.chunksJSON = JSONValue.encode(chunks) ?? "[]" }
        sentence.updatedAt = .now
    }

    private static func applyExpansion(_ data: EnrichmentData?, ownerID: UUID, ownerType: String,
                                       groups: [String], operation: String, userContext: String?,
                                       context: ModelContext) {
        guard let data else { return }
        for group in groups {
            guard let payload = groupPayload(data, key: group), !payload.isEmpty else { continue }
            do {
                let owner = ownerID
                let key = group
                let records = try context.fetch(FetchDescriptor<EnrichmentRecord>(
                    predicate: #Predicate { $0.ownerID == owner && $0.groupKey == key }))
                if let existing = records.first {
                    if existing.userEdited {
                        existing.pendingPayloadJSON = payload
                    } else {
                        existing.payloadJSON = payload
                        existing.pendingPayloadJSON = nil
                        existing.version += 1
                        existing.context = userContext
                        existing.source = "AI · chưa đối chiếu"
                        existing.updatedAt = .now
                    }
                } else {
                    context.insert(EnrichmentRecord(ownerID: ownerID, ownerType: ownerType,
                        groupKey: group, payloadJSON: payload, source: "AI · chưa đối chiếu",
                        context: userContext))
                }
            } catch { }
        }
        _ = operation
    }

    private static func groupPayload(_ data: EnrichmentData, key: String) -> String? {
        switch key {
        case "wordFamily": data.wordFamily?.joined(separator: "\n")
        case "synonyms": data.synonyms?.joined(separator: "\n")
        case "antonyms": data.antonyms?.joined(separator: "\n")
        case "structures": data.structures?.joined(separator: "\n")
        case "registerNotes": data.registerNotes?.joined(separator: "\n")
        case "confusableWords": data.confusableWords?.joined(separator: "\n")
        case "commonMistakes": data.commonMistakes?.joined(separator: "\n")
        case "stress": data.stress
        case "syllables": data.syllables.map(String.init)
        case "usageExplanation": data.usageExplanation
        case "memoryTip": data.memoryTip
        case "themedExamples": data.themedExamples?.first.map { "\($0.english)\n\($0.vietnamese)" }
        default: nil
        }
    }
}

enum RetryPolicy {
    static func delay(attempt: Int, retryAfter: TimeInterval?, jitterUnit: Double,
                      retryable: Bool) -> TimeInterval? {
        guard retryable, attempt >= 1, attempt < 3 else { return nil }
        if let retryAfter { return min(3600, max(1, retryAfter)) }
        let backoff = min(900.0, pow(2.0, Double(attempt)) * 30.0)
        return backoff + min(20, backoff * 0.2) * max(0, min(1, jitterUnit))
    }
}
