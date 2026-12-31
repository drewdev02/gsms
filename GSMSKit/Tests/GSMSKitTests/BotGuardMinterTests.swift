import GSMSDomain
@testable import GSMSData
import Testing

@MainActor
struct BotGuardMinterTests {
    @Test func parsesMintedToken() throws {
        let token = try BotGuardMinter.parse(#"{"token":"snap","salt":"SALT","userAgent":"WebKit"}"#)
        #expect(token == AttestationToken(snapshot: "snap", salt: "SALT", userAgent: "WebKit"))
    }

    @Test func surfacesScriptError() {
        #expect(throws: BotGuardMinterError.scriptFailed("timed out")) {
            try BotGuardMinter.parse(#"{"error":"timed out"}"#)
        }
    }

    @Test(arguments: [nil, "", "[]", "{}", #"{"token":"","salt":"S","userAgent":"U"}"#])
    func rejectsUnusableResults(json: String?) {
        #expect(throws: BotGuardMinterError.self) {
            try BotGuardMinter.parse(json)
        }
    }

    @Test func attestationBecomesRetryToken() {
        let token = LibGMBackend.botGuardToken(
            from: AttestationToken(snapshot: "snap", salt: "SALT", userAgent: "WebKit")
        )
        #expect(token.isRetry)
        #expect(token.snapshot == "snap")
        #expect(token.salt == "SALT")
        #expect(token.userAgent == "WebKit")
        #expect(token.secCHUA == nil)
    }
}
