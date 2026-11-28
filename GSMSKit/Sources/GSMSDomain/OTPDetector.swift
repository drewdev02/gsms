import Foundation

public struct OTPDetection: Hashable, Sendable, Codable {
    public enum Confidence: String, Hashable, Sendable, Codable {
        case high
        case medium
    }

    public let code: String
    public let confidence: Confidence

    public init(code: String, confidence: Confidence) {
        self.code = code
        self.confidence = confidence
    }
}

public enum OTPDetector {
    private static let googleRegex = try? NSRegularExpression(
        pattern: #"\bG-(\d{6})\b"#
    )

    private static let keywordAlternates = [
        #"(?:verification|security|login|auth(?:entication)?|confirmation|access|2fa|sms)\s+code"#,
        #"(?:your|the)\s+(?:[a-z]+\s+)?code"#,
        #"one[-\s]+time\s+(?:code|pass(?:word|code))"#,
        #"passcode"#,
        #"otp(?:\s+code)?"#,
        #"c[oó]digo(?:\s+de\s+(?:verificaci[oó]n|seguridad|acceso|confirmaci[oó]n|autenticaci[oó]n|uso\s+[uú]nico))?"#,
        #"clave(?:\s+temporal)?(?:\s+sms)?"#,
        #"pin(?:\s+de\s+(?:verificaci[oó]n|seguridad))?"#,
    ]

    private static let labeledRegex: NSRegularExpression? = {
        let kw = keywordAlternates.joined(separator: "|")
        let pattern = "(?i)(?:\(kw))(?:\\s+[a-záéíóúñ]{1,8}){0,2}\\s*(?::|#|-|\\s)*\\b([A-Z0-9]{4,8})\\b"
        return try? NSRegularExpression(pattern: pattern)
    }()

    private static let trailingRegex: NSRegularExpression? = {
        let kw = keywordAlternates.joined(separator: "|")
        let pattern = "(?i)\\b([A-Z0-9]{4,8})\\b\\s+(?:es|is)\\s+(?:tu|su|your|the)\\s+(?:\(kw))"
        return try? NSRegularExpression(pattern: pattern)
    }()

    public static func detect(in text: String) -> OTPDetection? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 600 else { return nil }

        let nsText = trimmed as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        if let match = googleRegex?.firstMatch(in: trimmed, range: fullRange),
           let codeRange = Range(match.range(at: 1), in: trimmed) {
            return OTPDetection(code: String(trimmed[codeRange]), confidence: .high)
        }

        if let match = labeledRegex?.firstMatch(in: trimmed, range: fullRange),
           let candidate = validCandidate(from: match, groupIndex: 1, in: trimmed) {
            return OTPDetection(code: candidate, confidence: .high)
        }

        if let match = trailingRegex?.firstMatch(in: trimmed, range: fullRange),
           let candidate = validCandidate(from: match, groupIndex: 1, in: trimmed) {
            return OTPDetection(code: candidate, confidence: .high)
        }

        return nil
    }

    private static func validCandidate(
        from match: NSTextCheckingResult,
        groupIndex: Int,
        in source: String
    ) -> String? {
        let nsRange = match.range(at: groupIndex)
        guard let swiftRange = Range(nsRange, in: source) else { return nil }
        let code = String(source[swiftRange])

        let digitCount = code.filter(\.isNumber).count
        guard digitCount >= 2 else { return nil }
        guard !looksDisqualifiedByNeighbors(range: swiftRange, in: source) else { return nil }

        return code
    }

    private static func looksDisqualifiedByNeighbors(range: Range<String.Index>, in source: String) -> Bool {
        if range.lowerBound > source.startIndex {
            let prev = source[source.index(before: range.lowerBound)]
            if prev == "$" || prev == "€" || prev == "£" || prev == "+" || prev == "(" || prev == ":" {
                return true
            }
        }
        if range.upperBound < source.endIndex {
            let next = source[range.upperBound]
            if next == "." {
                let afterDot = source.index(after: range.upperBound)
                return afterDot < source.endIndex && source[afterDot].isNumber
            }
            if next == "-" || next == ")" || next == ":" || next == "%" {
                return true
            }
        }
        return false
    }
}
