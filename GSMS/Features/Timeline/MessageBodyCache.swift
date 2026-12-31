import SwiftUI

/// Remembers the linked text and preview URL for each message body, so scrolling
/// doesn't run link detection again for rows that were already drawn.
@MainActor
enum MessageBodyCache {
    final class Entry {
        let text: AttributedString
        let previewURL: URL?

        init(text: AttributedString, previewURL: URL?) {
            self.text = text
            self.previewURL = previewURL
        }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 500
        return cache
    }()

    static func entry(for body: String, outgoing: Bool) -> Entry {
        let key = "\(outgoing ? "out" : "in")\u{1F}\(body)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let links = MessageLinks.detect(in: body)
        let entry = Entry(
            text: MessageLinks.attributed(
                body,
                links: links,
                linkColor: outgoing ? .white : .accentColor
            ),
            previewURL: links.first { MessageLinks.isWebURL($0.url) }?.url
        )
        cache.setObject(entry, forKey: key)
        return entry
    }
}
