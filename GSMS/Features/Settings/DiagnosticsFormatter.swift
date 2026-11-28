import Foundation
import GSMSDomain

enum DiagnosticsFormatter {
    static func statusLabel(for health: ConnectionHealth) -> String {
        switch health {
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .phoneUnreachable:
            return "Phone Unreachable"
        case .reconnecting:
            return "Reconnecting"
        case .sessionExpired:
            return "Session Expired"
        }
    }

    static func redactedSummary(
        health: ConnectionHealth,
        simCards: [SIMInfo],
        conversationCount: Int,
        messageCount: Int,
        errorMessage: String? = nil
    ) -> String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let carriers = simCards.map { card in
            Redaction.scrub(card.carrierName.isEmpty ? "Carrier" : card.carrierName)
        }
        let simLine = simCards.isEmpty
            ? "SIM Cards: 0"
            : "SIM Cards: \(simCards.count) (\(carriers.joined(separator: ", ")))"

        var lines = [
            "GSMS Diagnostics (Redacted)",
            "App Version: \(shortVersion) (\(buildNumber))",
            "OS Version: \(osVersion)",
            "Connection Status: \(statusLabel(for: health))",
            simLine,
            "Cached Threads: \(conversationCount)",
            "Cached Messages: \(messageCount)",
        ]

        if let errorMessage, !errorMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Last Error: \(Redaction.scrub(errorMessage))")
        }

        return Redaction.scrub(lines.joined(separator: "\n"))
    }
}
