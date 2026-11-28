import Foundation

public enum ConversationFolder: String, Hashable, Sendable, Codable {
    case inbox
    case archived
}

public struct Participant: Identifiable, Hashable, Sendable, Codable {
    public let id: ParticipantID
    public let name: String
    public let formattedNumber: String
    public let normalizedNumber: String
    public let isMe: Bool
    public let isVisible: Bool
    public let avatarHexColor: String?
    public let simNumber: Int32?

    public init(
        id: ParticipantID,
        name: String,
        formattedNumber: String,
        normalizedNumber: String,
        isMe: Bool,
        isVisible: Bool,
        avatarHexColor: String? = nil,
        simNumber: Int32? = nil
    ) {
        self.id = id
        self.name = name
        self.formattedNumber = formattedNumber
        self.normalizedNumber = normalizedNumber
        self.isMe = isMe
        self.isVisible = isVisible
        self.avatarHexColor = avatarHexColor
        self.simNumber = simNumber
    }
}

public struct Conversation: Identifiable, Hashable, Sendable, Codable {
    public let id: ConversationID
    public let stableID: String
    public let title: String
    public let snippet: String
    public let lastMessageAt: Date
    public let unreadCount: Int
    public let isMuted: Bool
    public let isArchived: Bool
    public let isRCS: Bool
    public let isGroup: Bool
    public let avatarHexColor: String?
    public let defaultOutgoingParticipantID: String?
    public let latestMessageID: MessageID?
    public let participants: [Participant]
    public let simNumber: Int32?

    public init(
        id: ConversationID,
        stableID: String = "",
        title: String,
        snippet: String,
        lastMessageAt: Date,
        unreadCount: Int,
        isMuted: Bool,
        isArchived: Bool = false,
        isRCS: Bool,
        isGroup: Bool,
        avatarHexColor: String? = nil,
        defaultOutgoingParticipantID: String? = nil,
        latestMessageID: MessageID? = nil,
        participants: [Participant] = [],
        simNumber: Int32? = nil
    ) {
        self.id = id
        self.stableID = stableID
        self.title = title
        self.snippet = snippet
        self.lastMessageAt = lastMessageAt
        self.unreadCount = unreadCount
        self.isMuted = isMuted
        self.isArchived = isArchived
        self.isRCS = isRCS
        self.isGroup = isGroup
        self.avatarHexColor = avatarHexColor
        self.defaultOutgoingParticipantID = defaultOutgoingParticipantID
        self.latestMessageID = latestMessageID
        self.participants = participants
        self.simNumber = simNumber
    }
}
