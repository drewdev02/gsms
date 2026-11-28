import Foundation
import Testing
@testable import GSMS

struct LinkExtractorTests {
    @Test func extractsHTTPSURLAndStripsTrailingPunctuation() {
        let url = LinkMetadataStore.extractFirstHTTPSURL(
            from: "Check https://developer.apple.com/macos! Thanks"
        )
        #expect(url?.absoluteString == "https://developer.apple.com/macos")
    }

    @Test func rejectsUnsafeSchemesAndRespectsDisabledFlag() {
        #expect(LinkMetadataStore.extractFirstHTTPSURL(from: "Open file:///etc/passwd now") == nil)
        #expect(LinkMetadataStore.extractFirstHTTPSURL(from: "Run javascript:alert(1) here") == nil)
        #expect(
            LinkMetadataStore.extractFirstHTTPSURL(
                from: "Visit https://example.com/docs",
                enabled: false
            ) == nil
        )
    }
}
