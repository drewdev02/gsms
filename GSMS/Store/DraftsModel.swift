import Foundation
import GSMSDomain
import Observation

@MainActor
@Observable
final class DraftsModel {
    private(set) var draftsByConversation: [ConversationID: Draft] = [:]

    func draft(for conversationID: ConversationID) -> Draft {
        draftsByConversation[conversationID] ?? Draft(conversationID: conversationID, text: "")
    }

    func hydrate(_ drafts: [ConversationID: Draft]) {
        draftsByConversation = drafts
    }

    func setText(_ text: String, for conversationID: ConversationID) {
        let current = draft(for: conversationID)
        draftsByConversation[conversationID] = Draft(
            conversationID: conversationID,
            text: text,
            replyToMessageID: current.replyToMessageID,
            selectedSIMNumber: current.selectedSIMNumber,
            updatedAt: Date()
        )
    }

    func setReply(_ replyToMessageID: MessageID?, for conversationID: ConversationID) {
        let current = draft(for: conversationID)
        draftsByConversation[conversationID] = Draft(
            conversationID: conversationID,
            text: current.text,
            replyToMessageID: replyToMessageID,
            selectedSIMNumber: current.selectedSIMNumber,
            updatedAt: Date()
        )
    }

    func setSIM(_ simNumber: Int32?, for conversationID: ConversationID) {
        let current = draft(for: conversationID)
        draftsByConversation[conversationID] = Draft(
            conversationID: conversationID,
            text: current.text,
            replyToMessageID: current.replyToMessageID,
            selectedSIMNumber: simNumber,
            updatedAt: Date()
        )
    }

    func clearSentDraft(for conversationID: ConversationID) {
        let current = draft(for: conversationID)
        draftsByConversation[conversationID] = Draft(
            conversationID: conversationID,
            text: "",
            replyToMessageID: nil,
            selectedSIMNumber: current.selectedSIMNumber,
            updatedAt: Date()
        )
    }

    func removeDraft(for conversationID: ConversationID) {
        draftsByConversation.removeValue(forKey: conversationID)
    }

    func reset() {
        draftsByConversation.removeAll()
    }
}
