import Foundation

public enum Redaction {
    private static let patterns: [(regex: NSRegularExpression, replacement: String)] = {
        let specs: [(String, String)] = [
            (
                #"(?i)\b(SAPISID|__Secure-[13]PAPISID|__Secure-[13]PSID|HSID|SSID|APISID|SID|OSID)=[^;\s]+"#,
                "$1=[REDACTED]"
            ),
            (#"(?i)\bSAPISIDHASH\s+[^\s,;]+"#, "SAPISIDHASH [REDACTED]"),
            (#"(?i)\bBearer\s+[A-Za-z0-9\-._~+/]+=*"#, "Bearer [REDACTED]"),
            (#"\+?[1-9]\d{7,14}\b"#, "[PHONE]"),
        ]
        return specs.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (regex, replacement)
        }
    }()

    public static func scrub(_ text: String) -> String {
        var result = text
        for entry in patterns {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = entry.regex.stringByReplacingMatches(in: result, range: range, withTemplate: entry.replacement)
        }
        return result
    }
}
