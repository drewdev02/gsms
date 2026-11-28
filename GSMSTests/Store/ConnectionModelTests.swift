import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ConnectionModelTests {
    @Test @MainActor func exponentialBackoffCapsAtThirtySecondsAndStopsWhenExpired() {
        let model = ConnectionModel()

        #expect(model.backoffDelay(forAttempt: 0) == .seconds(1))
        #expect(model.backoffDelay(forAttempt: 1) == .seconds(2))
        #expect(model.backoffDelay(forAttempt: 2) == .seconds(4))
        #expect(model.backoffDelay(forAttempt: 10) == .seconds(30))

        model.updateHealth(.phoneUnreachable)
        #expect(!model.shouldAutoReconnect)

        model.updateHealth(.disconnected)
        #expect(model.shouldAutoReconnect)

        model.updateHealth(.sessionExpired)
        #expect(!model.shouldAutoReconnect)

        model.updateHealth(.connected(sessionID: "sess-1"))
        #expect(!model.shouldAutoReconnect)
        #expect(model.reconnectAttempt == 0)
    }
}
