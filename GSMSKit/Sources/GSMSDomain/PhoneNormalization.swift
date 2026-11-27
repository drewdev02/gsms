import Foundation

/// Normalizes phone numbers and handle strings without relying on UI or Contacts frameworks.
public enum PhoneNormalization {
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("@") || trimmed.rangeOfCharacter(from: .letters) != nil {
            return trimmed
        }
        let hasLeadingPlus = trimmed.hasPrefix("+")
        let digits = trimmed.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        return hasLeadingPlus ? "+\(digits)" : digits
    }

    public static func matchingKey(_ raw: String) -> String {
        let normalized = normalize(raw)
        if normalized.hasPrefix("+") {
            return String(normalized.dropFirst())
        }
        return normalized
    }

    public static func hasEquivalentDigits(_ lhs: String, _ rhs: String) -> Bool {
        let leftKey = matchingKey(lhs)
        let rightKey = matchingKey(rhs)
        guard !leftKey.isEmpty, !rightKey.isEmpty else { return false }
        if leftKey == rightKey { return true }
        let suffixLength = 10
        guard leftKey.count >= suffixLength, rightKey.count >= suffixLength,
              leftKey.allSatisfy(\.isNumber), rightKey.allSatisfy(\.isNumber) else {
            return false
        }
        return leftKey.suffix(suffixLength) == rightKey.suffix(suffixLength)
    }
}
