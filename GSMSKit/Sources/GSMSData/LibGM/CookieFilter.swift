import Foundation
import GSMSDomain

public enum CookieFilter {
    private static let allowedDomains = [".google.com", "google.com", "messages.google.com"]

    public static func extractGoogleAuthCookies(
        from cookies: [SessionCookie],
        now: Date = Date()
    ) -> [String: String] {
        var result: [String: String] = [:]
        for cookie in cookies {
            if let expiresAt = cookie.expiresAt, expiresAt <= now {
                continue
            }
            let domain = cookie.domain.lowercased()
            let isGoogle = allowedDomains.contains { allowed in
                let trimmed = allowed.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return domain == allowed || domain.hasSuffix(".\(trimmed)")
            }
            guard isGoogle, !cookie.value.isEmpty else { continue }
            result[cookie.name] = cookie.value
        }
        return result
    }

    public static func hasMinimumGaiaCookies(_ cookies: [String: String]) -> Bool {
        let hasApiSid = cookies["SAPISID"] != nil || cookies["__Secure-1PAPISID"] != nil
        let hasSessionId = cookies["SID"] != nil || cookies["__Secure-1PSID"] != nil
        return hasApiSid && hasSessionId
    }
}
