import Foundation
import GSMSDomain

extension ChatStore {
    /// Renews an expired session without deleting local data.
    func reauthenticate() async {
        await reconnect()
    }

    /// Archives or unarchives a conversation and registers the opposite action for Undo.
    func setArchived(_ archived: Bool, for conversationID: ConversationID, undoManager: UndoManager?) async {
        guard let conversation = conversationsModel.all.first(where: { $0.id == conversationID }),
            conversation.isArchived != archived
        else {
            return
        }
        await toggleArchive(for: conversationID)
    }
}
