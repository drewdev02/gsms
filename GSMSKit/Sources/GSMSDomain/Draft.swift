import Foundation

public struct Draft: Hashable, Sendable, Codable {
    public let conversationID: ConversationID
    public let text: String
    public let replyToMessageID: MessageID?
    public let selectedSIMNumber: Int32?
    public let updatedAt: Date

    public init(
        conversationID: ConversationID,
        text: String,
        replyToMessageID: MessageID? = nil,
        selectedSIMNumber: Int32? = nil,
        updatedAt: Date = Date()
    ) {
        self.conversationID = conversationID
        self.text = text
        self.replyToMessageID = replyToMessageID
        self.selectedSIMNumber = selectedSIMNumber
        self.updatedAt = updatedAt
    }
}
