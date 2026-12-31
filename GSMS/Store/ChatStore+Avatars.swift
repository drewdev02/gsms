import Foundation
import GSMSDomain

extension ChatStore {
    /// The contact photo for a one-to-one conversation, if the Mac has one.
    func avatarImageData(for conversation: Conversation) -> Data? {
        guard !conversation.isGroup,
            let participant = conversation.participants.first(where: { !$0.isMe })
        else {
            return nil
        }
        return contacts.first {
            PhoneNormalization.hasEquivalentDigits($0.phoneNumber, participant.normalizedNumber)
        }?.imageData
    }
}
