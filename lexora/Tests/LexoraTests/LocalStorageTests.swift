import SwiftData
import XCTest
@testable import Lexora

@MainActor final class LocalStorageTests: XCTestCase {
    func testOfflineCaptureAndSenseCanBeSavedAndReopened() throws {
        let schema = Schema(versionedSchema: LexoraSchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)

        let capture = CaptureRecord(rawInput: "bank - bờ sông", detectedKind: .word)
        let lexeme = LexemeRecord(headword: "bank", lexicalKind: .word)
        let sense = SenseRecord(lexemeID: lexeme.id, originalMeaning: "bờ sông",
                                selectedMeaning: "bờ sông", confirmationStatus: "userProvided")
        context.insert(capture); context.insert(lexeme); context.insert(sense)
        capture.targetID = lexeme.id
        context.insert(JobRecord(targetID: lexeme.id, targetType: "lexeme", revision: 1, senseID: sense.id))
        try context.save()

        let reopened = ModelContext(container)
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<LexemeRecord>()).first?.headword, "bank")
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<SenseRecord>()).first?.selectedMeaning, "bờ sông")
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<CaptureRecord>()).first?.rawInput, "bank - bờ sông")
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<JobRecord>()).count, 1)
    }

    func testSentenceIsNotGivenExtractedWordSelections() {
        let sentence = SentenceRecord(original: "I ran out of money.", detectedLanguage: "en")
        XCTAssertEqual(sentence.original, "I ran out of money.")
        XCTAssertEqual(sentence.chunks, [])
        XCTAssertTrue(sentence.isInLibrary)
    }

    func testRetryPolicyIsBoundedAndHonorsRetryAfter() {
        XCTAssertEqual(RetryPolicy.delay(attempt: 1, retryAfter: nil, jitterUnit: 0, retryable: true), 60)
        XCTAssertEqual(RetryPolicy.delay(attempt: 2, retryAfter: 90, jitterUnit: 0.5, retryable: true), 90)
        XCTAssertNil(RetryPolicy.delay(attempt: 3, retryAfter: nil, jitterUnit: 1, retryable: true))
        XCTAssertNil(RetryPolicy.delay(attempt: 1, retryAfter: nil, jitterUnit: 0, retryable: false))
    }
}
