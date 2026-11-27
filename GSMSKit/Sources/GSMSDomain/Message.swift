import Foundation

public enum MessageStatus: String, Hashable, Sendable, Codable {
    case sending
    case sent
    case delivered
    case read
    case failed
}

public struct Message: Identifiable, Hashable, Sendable, Codable {
    public let id: MessageID
    public let conversationID: ConversationID
    public let senderName: String
    public let isOutgoing: Bool
    public let body: String
    public let sentAt: Date
    public let status: MessageStatus

    public init(
        id: MessageID,
        conversationID: ConversationID,
        senderName: String,
        isOutgoing: Bool,
        body: String,
        sentAt: Date,
        status: MessageStatus
    ) {
        self.id = id
        self.conversationID = conversationID
        self.senderName = senderName
        self.isOutgoing = isOutgoing
        self.body = body
        self.sentAt = sentAt
        self.status = status
    }
}
