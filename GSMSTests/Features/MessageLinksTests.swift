import Foundation
import SwiftUI
import Testing
@testable import GSMS

struct MessageLinksTests {
    @Test func detectsHTTPSLinkAndStripsTrailingPunctuation() {
        let links = MessageLinks.detect(in: "Read https://developer.apple.com/macos! Thanks")
        #expect(links.map { $0.url.absoluteString } == ["https://developer.apple.com/macos"])
    }

    @Test func bareDomainBecomesAWebLink() {
        let url = MessageLinks.firstWebURL(in: "see apple.com/macos")
        #expect(url?.host == "apple.com")
        #expect(url.map(MessageLinks.isWebURL) == true)
    }

    @Test func phoneNumberBecomesTelLink() {
        let links = MessageLinks.detect(in: "Call +1 (415) 555-0100 today")
        #expect(links.count == 1)
        #expect(links.first?.url.absoluteString == "tel:+14155550100")
    }

    @Test func emailBecomesMailtoLink() {
        let links = MessageLinks.detect(in: "Mail ana@example.com please")
        #expect(links.first?.url.absoluteString == "mailto:ana@example.com")
    }

    @Test func rejectsFileAndCustomSchemes() {
        #expect(MessageLinks.detect(in: "Open file:///etc/hosts now").isEmpty)
        let schemes = MessageLinks.detect(in: "Try myapp://open or x-custom:thing").compactMap { $0.url.scheme }
        #expect(schemes.allSatisfy { ["http", "https", "mailto", "tel"].contains($0) })
    }

    @Test func plainTextHasNoLinks() {
        #expect(MessageLinks.detect(in: "See you at 8").isEmpty)
        #expect(MessageLinks.detect(in: "").isEmpty)
    }

    @Test func emojiBeforeLinkKeepsTheLinkRange() {
        let body = "😀 https://apple.com"
        let links = MessageLinks.detect(in: body)
        #expect(links.first.map { String(body[$0.range]) } == "https://apple.com")

        let attributed = MessageLinks.attributed(body, links: links, linkColor: .white)
        let linkedText = attributed.runs
            .filter { $0.link != nil }
            .map { String(attributed[$0.range].characters) }
        #expect(linkedText == ["https://apple.com"])
    }

    @Test func multiScalarEmojiBeforeLinkKeepsTheLinkRange() {
        let body = "👍🏽 ana@example.com"
        let attributed = MessageLinks.attributed(body, links: MessageLinks.detect(in: body), linkColor: .white)
        let linkedText = attributed.runs
            .filter { $0.link != nil }
            .map { String(attributed[$0.range].characters) }
        #expect(linkedText == ["ana@example.com"])
    }

    @Test func firstWebURLIgnoresMailAndPhoneLinks() {
        #expect(MessageLinks.firstWebURL(in: "ana@example.com or +1 415 555 0100") == nil)
        #expect(MessageLinks.firstWebURL(in: "ana@example.com then https://example.org").map(\.absoluteString)
            == "https://example.org")
    }
}
