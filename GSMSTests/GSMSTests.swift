import Foundation
import Testing

struct SmokeTests {
    @Test func bundleIsolationConfigMatchesBuildConfiguration() {
        #if DEBUG
        #expect(Bundle.main.bundleIdentifier == "com.gsms.mac.debug")
        let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        let schemes = urlTypes?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } ?? []
        #expect(schemes.contains("gsms-debug"))
        #else
        #expect(Bundle.main.bundleIdentifier == "com.gsms.mac")
        #endif
    }
}
