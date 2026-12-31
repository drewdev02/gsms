import Foundation

public protocol PairingBackend: Sendable {
    /// Throws `PairingFailure.attestationRequired` when Google wants an `attestation` for this account.
    func startGaiaPairing(
        cookies: [SessionCookie],
        deviceIndex: Int?,
        attestation: AttestationToken?
    ) async throws -> String
    func finishGaiaPairing() async throws -> String
    func cancelGaiaPairing() async throws
    func startQRPairing() async throws -> String
    func unpair() async throws
}

public protocol ConnectionBackend: Sendable {
    var events: AsyncStream<ChatEvent> { get }
    var isPaired: Bool { get async }
    func connect() async throws
    func disconnect() async
    func reconnect() async throws
    func listConversations(count: Int) async throws -> [Conversation]
}

public struct SendMessageRequest: Hashable, Sendable {
    public let conversationID: ConversationID
    public let text: String
    public let temporaryID: String
    public let participantID: String
    public let simNumber: Int32?
    public let forceRCS: Bool
    public let replyToMessageID: String?
    public let attachments: [OutgoingAttachment]

    public init(
        conversationID: ConversationID,
        text: String,
        temporaryID: String,
        participantID: String = "",
        simNumber: Int32? = nil,
        forceRCS: Bool = false,
        replyToMessageID: String? = nil,
        attachments: [OutgoingAttachment] = []
    ) {
        self.conversationID = conversationID
        self.text = text
        self.temporaryID = temporaryID
        self.participantID = participantID
        self.simNumber = simNumber
        self.forceRCS = forceRCS
        self.replyToMessageID = replyToMessageID
        self.attachments = attachments
    }
}

public protocol TimelineBackend: Sendable {
    func listConversations(count: Int, folder: ConversationFolder) async throws -> [Conversation]
    func fetchMessagesPage(
        conversationID: ConversationID,
        count: Int,
        cursor: MessageCursor?
    ) async throws -> MessagesPage
    func sendMessage(_ request: SendMessageRequest) async throws
    func markRead(conversationID: ConversationID, messageID: MessageID) async throws
    func setTyping(conversationID: ConversationID, isTyping: Bool, simNumber: Int32?) async throws
}

public protocol ConversationBackend: Sendable {
    func setConversationMuted(conversationID: ConversationID, isMuted: Bool) async throws
    func setConversationArchived(conversationID: ConversationID, archived: Bool) async throws
    func deleteConversation(conversationID: ConversationID) async throws
}

public protocol ContactsBackend: Sendable {
    func listContacts() async throws -> [Contact]
    func getOrCreateConversation(
        numbers: [String],
        rcsGroupName: String?,
        createRCSGroup: Bool
    ) async throws -> Conversation
}

public protocol MediaBackend: Sendable {
    func downloadMedia(mediaID: String, decryptionKey: Data) async throws -> Data
    func requestFullSizeImage(messageID: String, actionMessageID: String) async throws
    func sendReaction(messageID: MessageID, emoji: String, action: ReactionAction) async throws
    func deleteMessage(messageID: MessageID) async throws
}

public typealias MessagesBackend = ConnectionBackend
    & PairingBackend
    & TimelineBackend
    & ConversationBackend
    & ContactsBackend
    & MediaBackend
