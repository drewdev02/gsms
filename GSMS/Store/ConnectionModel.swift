import Foundation
import GSMSDomain
import Observation

@MainActor
@Observable
final class ConnectionModel {
    private(set) var health: ConnectionHealth = .disconnected
    private(set) var simCards: [SIMInfo] = []
    private(set) var reconnectAttempt = 0
    var errorMessage: String?

    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundActivity: NSObjectProtocol?

    var shouldAutoReconnect: Bool {
        switch health {
        case .disconnected, .phoneUnreachable:
            return true
        case .connecting, .connected, .reconnecting, .sessionExpired:
            return false
        }
    }

    func backoffDelay(forAttempt attempt: Int) -> Duration {
        let clamped = min(max(attempt, 0), 5)
        let seconds = min(1 << clamped, 30)
        return .seconds(seconds)
    }

    func updateHealth(_ newHealth: ConnectionHealth) {
        health = newHealth
        if case .connected = newHealth {
            reconnectAttempt = 0
            errorMessage = nil
        }
    }

    func updateSIMCards(_ cards: [SIMInfo]) {
        simCards = cards
    }

    func scheduleReconnect(action: @escaping @MainActor () async -> Void) {
        guard shouldAutoReconnect, reconnectTask == nil else { return }
        let delay = backoffDelay(forAttempt: reconnectAttempt)
        reconnectAttempt += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.reconnectTask = nil
            await action()
        }
    }

    func cancelReconnect() {
        reconnectTask?.cancel()
        reconnectTask = nil
    }

    func updateActivityAssertion(windowVisible: Bool) {
        if !windowVisible, case .connected = health {
            if backgroundActivity == nil {
                backgroundActivity = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep,
                    reason: "Maintain live Google Messages sync while window is hidden"
                )
            }
        } else if let activity = backgroundActivity {
            ProcessInfo.processInfo.endActivity(activity)
            backgroundActivity = nil
        }
    }

    func reset() {
        cancelReconnect()
        updateActivityAssertion(windowVisible: true)
        health = .disconnected
        simCards = []
        reconnectAttempt = 0
        errorMessage = nil
    }
}
