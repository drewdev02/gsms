import Foundation

public enum MessageStatus: String, Hashable, Sendable, Codable {
    case sending
    case sent
    case delivered
    case read
    case failed
}

public enum MessageTransport: String, Hashable, Sendable, Codable {
    case sms
    case mms
    case rcs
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
    /// How the message was sent, or nil when the phone has not reported it.
    public let transport: MessageTransport?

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
        reactions: [MessageReaction] = [],
        transport: MessageTransport? = nil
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
        self.transport = transport
    }
}

extension Message {
    /// Returns this message, or a copy carrying `known` when this copy does not report a transport.
    /// Use it wherever a newer copy of a message replaces an older one, so a missing value never erases a known one.
    public func keepingTransport(from known: MessageTransport?) -> Message {
        guard transport == nil, let known else { return self }
        return Message(
            id: id,
            temporaryID: temporaryID,
            conversationID: conversationID,
            senderName: senderName,
            participantID: participantID,
            isOutgoing: isOutgoing,
            body: body,
            sentAt: sentAt,
            status: status,
            replyToMessageID: replyToMessageID,
            isTombstone: isTombstone,
            failureReason: failureReason,
            attachments: attachments,
            reactions: reactions,
            transport: known
        )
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
