import Foundation

struct ParsedCapture: Equatable {
    var raw: String
    var kind: CaptureKind
    var term: String
    var meaning: String?
    var language: String
}

enum CaptureParser {
    static func parse(_ raw: String) -> ParsedCapture {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pair = splitTermAndMeaning(trimmed) {
            let words = pair.term.split(whereSeparator: \.isWhitespace).count
            return ParsedCapture(raw: raw, kind: words > 1 ? .phrase : .word,
                                 term: pair.term, meaning: pair.meaning, language: "en")
        }

        let words = trimmed.split(whereSeparator: \.isWhitespace).count
        let looksLikeVietnamese = trimmed.range(of: #"[ăâđêôơưáàảãạắằẳẵặấầẩẫậéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ]"#,
                                                   options: [.regularExpression, .caseInsensitive]) != nil
        let hasSentencePunctuation = trimmed.rangeOfCharacter(from: CharacterSet(charactersIn: ".!?…")) != nil
        let isSentence = hasSentencePunctuation || words >= 7 || (looksLikeVietnamese && words >= 4)
        let kind: CaptureKind = isSentence ? (looksLikeVietnamese ? .vietnameseSentence : .sentence)
                                             : (words > 1 ? .phrase : .word)
        return ParsedCapture(raw: raw, kind: kind, term: trimmed,
                             meaning: nil, language: looksLikeVietnamese ? "vi" : "en")
    }

    private static func splitTermAndMeaning(_ text: String) -> (term: String, meaning: String)? {
        let patterns = [#"\s+[–—-]\s+"#, #"\s*:\s*"#]
        for pattern in patterns {
            guard let range = text.range(of: pattern, options: .regularExpression) else { continue }
            let term = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !term.isEmpty && !meaning.isEmpty {
                return (term, meaning)
            }
        }

        // Accept the common "abandon từ bỏ" form only when the head is one English token
        // and the remainder contains Vietnamese text. Never split a hyphenated headword.
        let pieces = text.split(whereSeparator: \.isWhitespace)
        if pieces.count >= 2, pieces[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }),
           pieces.dropFirst().contains(where: { $0.contains { $0.isLetter && !$0.isASCII } }) {
            return (String(pieces[0]), pieces.dropFirst().joined(separator: " "))
        }
        return nil
    }
}

enum SearchText {
    static func normalize(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

enum CaptureDeduplication {
    static func sameLexeme(_ lhs: String, _ rhs: String) -> Bool {
        SearchText.normalize(lhs) == SearchText.normalize(rhs)
    }

    static func sameMeaning(_ lhs: String?, _ rhs: String?) -> Bool {
        SearchText.normalize(lhs ?? "") == SearchText.normalize(rhs ?? "")
    }
}
