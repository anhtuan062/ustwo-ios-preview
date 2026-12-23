import XCTest
@testable import Lexora

final class CaptureParserTests: XCTestCase {
    func testTermAndMeaningVariantsKeepHeadwordAndRawInput() {
        let values = ["abandon - từ bỏ", "abandon: từ bỏ", "abandon từ bỏ"]
        for value in values {
            let parsed = CaptureParser.parse(value)
            XCTAssertEqual(parsed.term, "abandon")
            XCTAssertEqual(parsed.meaning, "từ bỏ")
            XCTAssertEqual(parsed.raw, value)
        }
    }

    func testPhraseAndHyphenatedHeadwordAreNotSplitMechanically() {
        XCTAssertEqual(CaptureParser.parse("look forward to").term, "look forward to")
        let idiom = CaptureParser.parse("break the ice")
        XCTAssertEqual(idiom.kind, .phrase)
        XCTAssertEqual(idiom.term, "break the ice")
        let hyphenated = CaptureParser.parse("well-known - nổi tiếng")
        XCTAssertEqual(hyphenated.term, "well-known")
        XCTAssertEqual(hyphenated.meaning, "nổi tiếng")
    }

    func testMeaningMismatchAndUnknownWordArePreservedForReview() {
        XCTAssertEqual(CaptureParser.parse("actual - hiện tại").term, "actual")
        XCTAssertEqual(CaptureParser.parse("recieve - nhận").term, "recieve")
        XCTAssertEqual(CaptureParser.parse("light").term, "light")
    }

    func testSentenceDoesNotInventAnObjectOrSelectedWord() {
        let parsed = CaptureParser.parse("Tôi quên mang ô.")
        XCTAssertEqual(parsed.kind, .vietnameseSentence)
        XCTAssertNil(parsed.meaning)
        XCTAssertFalse(parsed.raw.contains("umbrella"))
    }

    func testSearchNormalizationIgnoresVietnameseDiacriticsAndCurlyQuotes() {
        XCTAssertEqual(SearchText.normalize("bờ sông"), SearchText.normalize("bo song"))
        XCTAssertEqual(SearchText.normalize("‘put off’"), SearchText.normalize("'put off'"))
    }

    func testEquivalentCapturesReuseOneLexemeAndSenseKey() {
        XCTAssertTrue(CaptureDeduplication.sameLexeme("abandon", " ABANDON "))
        XCTAssertTrue(CaptureDeduplication.sameMeaning("từ bỏ", "tu bo"))
        XCTAssertFalse(CaptureDeduplication.sameMeaning("bờ sông", "ngân hàng"))
    }
}
