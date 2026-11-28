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
    public let temporaryID: String?
    public let conversationID: ConversationID
    public let senderName: String
    public let participantID: String
    public let isOutgoing: Bool
    public let body: String
    public let sentAt: Date
    public let status: MessageStatus
    public let replyToMessageID: String?
    public let isTombstone: Bool
    public let failureReason: String?
    public let attachments: [Attachment]
    public let reactions: [MessageReaction]

    public init(
        id: MessageID,
        temporaryID: String? = nil,
        conversationID: ConversationID,
        senderName: String,
        participantID: String = "",
        isOutgoing: Bool,
        body: String,
        sentAt: Date,
        status: MessageStatus,
        replyToMessageID: String? = nil,
        isTombstone: Bool = false,
        failureReason: String? = nil,
        attachments: [Attachment] = [],
        reactions: [MessageReaction] = []
    ) {
        self.id = id
        self.temporaryID = temporaryID
        self.conversationID = conversationID
        self.senderName = senderName
        self.participantID = participantID
        self.isOutgoing = isOutgoing
        self.body = body
        self.sentAt = sentAt
        self.status = status
        self.replyToMessageID = replyToMessageID
        self.isTombstone = isTombstone
        self.failureReason = failureReason
        self.attachments = attachments
        self.reactions = reactions
    }
}

public struct MessageCursor: Hashable, Sendable, Codable {
    public let lastItemID: String
    public let lastItemTimestamp: Int64

    public init(lastItemID: String, lastItemTimestamp: Int64) {
        self.lastItemID = lastItemID
        self.lastItemTimestamp = lastItemTimestamp
    }
}

public struct MessagesPage: Hashable, Sendable, Codable {
    public let messages: [Message]
    public let nextCursor: MessageCursor?

    public init(messages: [Message], nextCursor: MessageCursor?) {
        self.messages = messages
        self.nextCursor = nextCursor
    }
}
