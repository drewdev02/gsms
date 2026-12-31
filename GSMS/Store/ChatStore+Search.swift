import Foundation
import GSMSDomain

/// A message loaded on this Mac whose text matches a sidebar search.
struct MessageSearchHit: Identifiable, Hashable, Sendable {
    let messageID: MessageID
    let conversationID: ConversationID
    let conversationTitle: String
    let excerpt: String
    let sentAt: Date

    var id: MessageID { messageID }
}

enum MessageSearch {
    static let defaultLimit = 50
    /// Characters of context shown on each side of the match.
    static let excerptRadius = 40

    /// Finds messages whose text contains `query`, ignoring case and accents. Newest first, at most `limit`.
    /// Only messages in `messagesByConversation` are searched; deleted messages and empty bodies are skipped.
    static func hits(
        matching query: String,
        in messagesByConversation: [ConversationID: [Message]],
        conversations: [Conversation],
        limit: Int = defaultLimit
    ) -> [MessageSearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, limit > 0 else { return [] }

        var titles: [ConversationID: String] = [:]
        for conversation in conversations where titles[conversation.id] == nil {
            titles[conversation.id] = conversation.title
        }

        var matches: [MessageSearchHit] = []
        for (conversationID, messages) in messagesByConversation {
            guard let title = titles[conversationID] else { continue }
            for message in messages where !message.isTombstone && !message.body.isEmpty {
                guard let range = message.body.range(
                    of: needle,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) else {
                    continue
                }
                matches.append(
                    MessageSearchHit(
                        messageID: message.id,
                        conversationID: conversationID,
                        conversationTitle: title,
                        excerpt: excerpt(for: message.body, around: range),
                        sentAt: message.sentAt
                    )
                )
            }
        }

        matches.sort { lhs, rhs in
            if lhs.sentAt != rhs.sentAt { return lhs.sentAt > rhs.sentAt }
            return lhs.messageID.rawValue < rhs.messageID.rawValue
        }
        return Array(matches.prefix(limit))
    }

    /// A single-line snippet around the match, with ellipses where text was cut.
    static func excerpt(for body: String, around range: Range<String.Index>) -> String {
        let start =
            body.index(range.lowerBound, offsetBy: -excerptRadius, limitedBy: body.startIndex) ?? body.startIndex
        let end = body.index(range.upperBound, offsetBy: excerptRadius, limitedBy: body.endIndex) ?? body.endIndex
        var text = body[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if start > body.startIndex { text = "…" + text }
        if end < body.endIndex { text += "…" }
        return text
    }
}

extension ChatStore {
    /// Messages loaded on this Mac whose text contains `query`, newest first.
    func messageSearchHits(matching query: String, limit: Int = MessageSearch.defaultLimit) -> [MessageSearchHit] {
        MessageSearch.hits(
            matching: query,
            in: timelineModel.messagesByConversation,
            conversations: conversationsModel.all,
            limit: limit
        )
    }

    /// Opens a search hit: selects its conversation and asks the timeline to scroll to the message.
    func openMessageSearchHit(_ hit: MessageSearchHit) async {
        if conversationsModel.all.first(where: { $0.id == hit.conversationID })?.isArchived == true {
            conversationsModel.selectedFolder = .archived
        }
        await selectConversation(hit.conversationID)
        timelineScrollTargetID = hit.messageID
    }
}
