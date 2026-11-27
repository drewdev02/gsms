import Foundation
import Testing
@testable import GSMSData

struct KeychainConfigTests {
    @Test func isolatesDebugAndReleaseServices() {
        let debugSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: "com.gsms.mac.debug")
        let releaseSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: "com.gsms.mac")
        #expect(debugSvc == "com.gsms.mac.debug.auth")
        #expect(releaseSvc == "com.gsms.mac.auth")
        #expect(debugSvc != releaseSvc)
    }

    @Test func nilFallbackMatchesBuildConfiguration() {
        let fallbackSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: nil)
        #if DEBUG
        #expect(fallbackSvc == "com.gsms.mac.debug.auth")
        #else
        #expect(fallbackSvc == "com.gsms.mac.auth")
        #endif
    }
}
