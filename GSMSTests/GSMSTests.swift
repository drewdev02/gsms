import Foundation
import Testing

struct SmokeTests {
    @Test func bundleIsolationConfigExists() {
        let bundleID = Bundle.main.bundleIdentifier
        #expect(bundleID != nil)
    }
}
