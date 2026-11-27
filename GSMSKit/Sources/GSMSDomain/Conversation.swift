import Foundation

public struct Conversation: Identifiable, Hashable, Sendable, Codable {
    public let id: ConversationID
    public let title: String
    public let snippet: String
    public let lastMessageAt: Date
    public let unreadCount: Int
    public let isMuted: Bool
    public let isRCS: Bool
    public let isGroup: Bool

    public init(
        id: ConversationID,
        title: String,
        snippet: String,
        lastMessageAt: Date,
        unreadCount: Int,
        isMuted: Bool,
        isRCS: Bool,
        isGroup: Bool
    ) {
        self.id = id
        self.title = title
        self.snippet = snippet
        self.lastMessageAt = lastMessageAt
        self.unreadCount = unreadCount
        self.isMuted = isMuted
        self.isRCS = isRCS
        self.isGroup = isGroup
    }
}
