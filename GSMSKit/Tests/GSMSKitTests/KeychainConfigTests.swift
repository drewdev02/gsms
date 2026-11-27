import Foundation
import Testing
@testable import GSMSData

struct KeychainConfigTests {
    @Test func isolatesDebugAndReleaseServices() {
        let debugSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: "com.gsms.mac.debug")
        let releaseSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: "com.gsms.mac")
        let fallbackSvc = KeychainConfig.serviceIdentifier(bundleIdentifier: nil)
        #expect(debugSvc == "com.gsms.mac.debug.auth")
        #expect(releaseSvc == "com.gsms.mac.auth")
        #expect(debugSvc != releaseSvc)
        #expect(fallbackSvc == "com.gsms.mac.auth")
    }
}
