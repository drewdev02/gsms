import Foundation
import SwiftUI

/// Finds the links in a message body: web, mail and phone links only.
enum MessageLinks {
    struct Link: Equatable {
        /// The link text, as a range of the body.
        let range: Range<String.Index>
        let url: URL
    }

    private static let allowedSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    nonisolated static func detect(in text: String) -> [Link] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.link.rawValue
                      | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
              )
        else {
            return []
        }

        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var links: [Link] = []
        var coveredRanges: [NSRange] = []
        for match in detector.matches(in: text, options: [], range: fullRange) {
            // A phone number can also be reported as a link; keep only the first result for the same text.
            guard !coveredRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }),
                  let url = url(for: match),
                  let range = Range(match.range, in: text)
            else {
                continue
            }
            coveredRanges.append(match.range)
            links.append(Link(range: range, url: url))
        }
        return links
    }

    /// The first http or https link with a host, used for the link preview card.
    nonisolated static func firstWebURL(in text: String) -> URL? {
        detect(in: text).first { isWebURL($0.url) }?.url
    }

    nonisolated static func isWebURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return (scheme == "http" || scheme == "https") && !(url.host ?? "").isEmpty
    }

    /// The body with each link marked as a link, underlined and drawn in `linkColor`.
    static func attributed(_ text: String, links: [Link], linkColor: Color) -> AttributedString {
        var result = AttributedString(text)
        for link in links {
            guard let lower = AttributedString.Index(link.range.lowerBound, within: result),
                  let upper = AttributedString.Index(link.range.upperBound, within: result)
            else {
                continue
            }
            result[lower..<upper].link = link.url
            result[lower..<upper].foregroundColor = linkColor
            result[lower..<upper].underlineStyle = .single
        }
        return result
    }

    private nonisolated static func url(for match: NSTextCheckingResult) -> URL? {
        if let url = match.url {
            return allowedSchemes.contains(url.scheme?.lowercased() ?? "") ? url : nil
        }
        if let phone = match.phoneNumber {
            let digits = phone.filter { $0.isNumber || $0 == "+" }
            guard digits.contains(where: \.isNumber) else { return nil }
            return URL(string: "tel:\(digits)")
        }
        return nil
    }
}
