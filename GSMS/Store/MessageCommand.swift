import Foundation
import GSMSDomain

enum MessageCommand: CaseIterable, Sendable {
    case reply
    case react
    case forward
    case copy
    case retry
    case delete

    func isAvailable(for message: Message) -> Bool {
        guard !message.isTombstone else { return false }
        let isPendingOrFailed = message.status == .sending || message.status == .failed
        switch self {
        case .reply, .delete:
            return true
        case .react, .forward:
            return !isPendingOrFailed
        case .copy:
            return !message.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .retry:
            return message.status == .failed
        }
    }
}

struct MessageCommandRequest: Equatable, Sendable {
    let command: MessageCommand
    let messageID: MessageID
}

extension ChatStore {
    /// The focused message, if it belongs to the open conversation.
    var focusedMessage: Message? {
        guard let focusedMessageID, let selectedConversationID else { return nil }
        return timelineModel.messages(for: selectedConversationID).first { $0.id == focusedMessageID }
    }

    func canPerform(_ command: MessageCommand) -> Bool {
        guard let focusedMessage else { return false }
        return command.isAvailable(for: focusedMessage)
    }

    func perform(_ command: MessageCommand) {
        guard let focusedMessage, command.isAvailable(for: focusedMessage) else { return }
        messageCommandRequest = MessageCommandRequest(command: command, messageID: focusedMessage.id)
    }
}
