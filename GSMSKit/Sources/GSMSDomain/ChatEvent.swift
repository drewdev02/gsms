import Foundation

public struct SIMInfo: Identifiable, Hashable, Sendable, Codable {
    public var id: Int32 { simNumber }
    public let simNumber: Int32
    public let carrierName: String
    public let formattedNumber: String
    public let isDefault: Bool
    public let colorHex: String?

    public init(
        simNumber: Int32,
        carrierName: String,
        formattedNumber: String,
        isDefault: Bool,
        colorHex: String? = nil
    ) {
        self.simNumber = simNumber
        self.carrierName = carrierName
        self.formattedNumber = formattedNumber
        self.isDefault = isDefault
        self.colorHex = colorHex
    }
}

public struct Contact: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let participantID: String
    public let name: String
    public let phoneNumber: String
    public let formattedNumber: String?
    public let avatarHexColor: String?
    /// Thumbnail from the Mac's address book.
    public let imageData: Data?

    public init(
        id: String,
        participantID: String = "",
        name: String,
        phoneNumber: String,
        formattedNumber: String? = nil,
        avatarHexColor: String? = nil,
        imageData: Data? = nil
    ) {
        self.id = id
        self.participantID = participantID
        self.name = name
        self.phoneNumber = phoneNumber
        self.formattedNumber = formattedNumber
        self.avatarHexColor = avatarHexColor
        self.imageData = imageData
    }
}

public struct TypingEvent: Hashable, Sendable {
    public let conversationID: ConversationID
    public let participantNumber: String
    public let isTyping: Bool

    public init(conversationID: ConversationID, participantNumber: String, isTyping: Bool) {
        self.conversationID = conversationID
        self.participantNumber = participantNumber
        self.isTyping = isTyping
    }
}

public enum ConnectionHealth: Equatable, Sendable {
    case disconnected
    case connecting
    case connected(sessionID: String)
    case phoneUnreachable
    case reconnecting
    case sessionExpired
}

public enum ChatEvent: Equatable, Sendable {
    case pairing(PairingPhase)
    case health(ConnectionHealth)
    case conversation(Conversation)
    case message(Message, isOld: Bool)
    case typing(TypingEvent)
    case simCards([SIMInfo])
}
