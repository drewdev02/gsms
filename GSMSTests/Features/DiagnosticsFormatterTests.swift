import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct DiagnosticsFormatterTests {
    @Test func redactedSummaryIncludesMetricsAndStripsSensitiveData() {
        let sim = SIMInfo(
            simNumber: 1,
            carrierName: "T-Mobile",
            formattedNumber: "+15558675309",
            isDefault: true
        )
        let rawError = "Failed dialing +15551234567 with SAPISID=secretcookie123 and Bearer topsecret99"

        let summary = DiagnosticsFormatter.redactedSummary(
            health: .connected(sessionID: "sess-abc-secret-id"),
            simCards: [sim],
            conversationCount: 12,
            messageCount: 340,
            errorMessage: rawError
        )

        #expect(summary.contains("Connected"))
        #expect(summary.contains("SIM Cards: 1"))
        #expect(summary.contains("T-Mobile"))
        #expect(summary.contains("Cached Threads: 12"))
        #expect(summary.contains("Cached Messages: 340"))
        #expect(summary.contains("macOS") || summary.contains("Version"))

        #expect(!summary.contains("+15558675309"))
        #expect(!summary.contains("+15551234567"))
        #expect(!summary.contains("secretcookie123"))
        #expect(!summary.contains("topsecret99"))
        #expect(!summary.contains("sess-abc-secret-id"))
    }
}
