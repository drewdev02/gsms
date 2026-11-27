import Foundation
import GSMSDomain
import Observation

@MainActor
@Observable
final class TimelineModel {
    private(set) var messagesByConversation: [ConversationID: [Message]] = [:]
    private(set) var cursors: [ConversationID: MessageCursor] = [:]
    private(set) var hasMoreHistory: [ConversationID: Bool] = [:]
    private(set) var loadingConversationIDs: Set<ConversationID> = []
    private(set) var typingParticipantByConversation: [ConversationID: String] = [:]

    @ObservationIgnored private var typingExpiryTasks: [ConversationID: Task<Void, Never>] = [:]

    func messages(for conversationID: ConversationID) -> [Message] {
        messagesByConversation[conversationID] ?? []
    }

    func hasMore(for conversationID: ConversationID) -> Bool {
        hasMoreHistory[conversationID] ?? false
    }

    func isLoading(for conversationID: ConversationID) -> Bool {
        loadingConversationIDs.contains(conversationID)
    }

    func cursor(for conversationID: ConversationID) -> MessageCursor? {
        cursors[conversationID]
    }

    func typingParticipant(for conversationID: ConversationID) -> String? {
        typingParticipantByConversation[conversationID]
    }

    func setLoading(_ loading: Bool, for conversationID: ConversationID) {
        if loading {
            loadingConversationIDs.insert(conversationID)
        } else {
            loadingConversationIDs.remove(conversationID)
        }
    }

    func hydrate(_ snapshotMessages: [ConversationID: [Message]]) {
        for (id, items) in snapshotMessages {
            messagesByConversation[id] = items.filter { !$0.isTombstone }.sorted { $0.sentAt < $1.sentAt }
        }
    }

    func replaceFirstPage(_ page: MessagesPage, for conversationID: ConversationID) {
        let existing = messagesByConversation[conversationID] ?? []
        let pending = existing.filter { $0.status == .sending || $0.status == .failed }
        var combined = page.messages.filter { !$0.isTombstone }
        for item in pending {
            let alreadyReturned = combined.contains {
                $0.temporaryID != nil && $0.temporaryID == item.temporaryID
            }
            if !alreadyReturned {
                combined.append(item)
            }
        }
        messagesByConversation[conversationID] = deduplicateAndSort(combined)
        cursors[conversationID] = page.nextCursor
        hasMoreHistory[conversationID] = page.nextCursor != nil
    }

    func prependPage(_ page: MessagesPage, for conversationID: ConversationID) {
        var existing = messagesByConversation[conversationID] ?? []
        existing.append(contentsOf: page.messages.filter { !$0.isTombstone })
        messagesByConversation[conversationID] = deduplicateAndSort(existing)
        cursors[conversationID] = page.nextCursor
        hasMoreHistory[conversationID] = page.nextCursor != nil
    }

    @discardableResult
    func beginOptimisticSend(
        conversationID: ConversationID,
        text: String,
        temporaryID: String,
        participantID: String,
        replyToMessageID: String?,
        sentAt: Date = Date()
    ) -> Message {
        let pending = Message(
            id: MessageID(rawValue: temporaryID),
            temporaryID: temporaryID,
            conversationID: conversationID,
            senderName: "Me",
            participantID: participantID,
            isOutgoing: true,
            body: text,
            sentAt: sentAt,
            status: .sending,
            replyToMessageID: replyToMessageID
        )
        var list = messagesByConversation[conversationID] ?? []
        list.append(pending)
        messagesByConversation[conversationID] = deduplicateAndSort(list)
        return pending
    }

    func removeFailedMessage(id: MessageID, in conversationID: ConversationID) {
        messagesByConversation[conversationID]?.removeAll { $0.id == id }
    }

    func reconcileIncomingMessage(_ message: Message) {
        guard !message.isTombstone else { return }
        var list = messagesByConversation[message.conversationID] ?? []
        if let tempID = message.temporaryID,
           let matchIndex = list.firstIndex(where: {
               $0.id.rawValue == tempID || ($0.temporaryID != nil && $0.temporaryID == tempID)
           }) {
            list[matchIndex] = message
        } else if let idIndex = list.firstIndex(where: { $0.id == message.id }) {
            list[idIndex] = message
        } else {
            list.append(message)
        }
        messagesByConversation[message.conversationID] = deduplicateAndSort(list)
    }

    func markSendFailed(temporaryID: String, in conversationID: ConversationID, reason: String) {
        var list = messagesByConversation[conversationID] ?? []
        guard let idx = list.firstIndex(where: {
            $0.temporaryID == temporaryID || $0.id.rawValue == temporaryID
        }) else {
            return
        }
        let old = list[idx]
        list[idx] = Message(
            id: old.id,
            temporaryID: old.temporaryID ?? temporaryID,
            conversationID: old.conversationID,
            senderName: old.senderName,
            participantID: old.participantID,
            isOutgoing: old.isOutgoing,
            body: old.body,
            sentAt: old.sentAt,
            status: .failed,
            replyToMessageID: old.replyToMessageID,
            isTombstone: old.isTombstone,
            failureReason: reason
        )
        messagesByConversation[conversationID] = list
    }

    func recordTyping(_ event: TypingEvent, ttl: Duration = .seconds(8)) {
        typingExpiryTasks[event.conversationID]?.cancel()
        typingExpiryTasks[event.conversationID] = nil

        guard event.isTyping else {
            typingParticipantByConversation.removeValue(forKey: event.conversationID)
            return
        }

        typingParticipantByConversation[event.conversationID] = event.participantNumber
        typingExpiryTasks[event.conversationID] = Task { [weak self] in
            try? await Task.sleep(for: ttl)
            guard !Task.isCancelled else { return }
            self?.clearTypingIfExpired(for: event.conversationID)
        }
    }

    func clearTypingIfExpired(for conversationID: ConversationID) {
        typingExpiryTasks[conversationID] = nil
        typingParticipantByConversation.removeValue(forKey: conversationID)
    }

    func removeConversation(_ id: ConversationID) {
        typingExpiryTasks[id]?.cancel()
        typingExpiryTasks.removeValue(forKey: id)
        typingParticipantByConversation.removeValue(forKey: id)
        messagesByConversation.removeValue(forKey: id)
        cursors.removeValue(forKey: id)
        hasMoreHistory.removeValue(forKey: id)
    }

    func reset() {
        for task in typingExpiryTasks.values { task.cancel() }
        typingExpiryTasks.removeAll()
        typingParticipantByConversation.removeAll()
        messagesByConversation.removeAll()
        cursors.removeAll()
        hasMoreHistory.removeAll()
        loadingConversationIDs.removeAll()
    }

    private func deduplicateAndSort(_ items: [Message]) -> [Message] {
        var result: [Message] = []
        var seenIDs = Set<MessageID>()
        var seenTemps = Set<String>()

        for msg in items {
            if let temp = msg.temporaryID, !temp.isEmpty {
                if seenTemps.contains(temp) {
                    if let idx = result.firstIndex(where: { $0.temporaryID == temp || $0.id.rawValue == temp }) {
                        result[idx] = msg
                    }
                    continue
                }
                seenTemps.insert(temp)
            }
            if seenIDs.contains(msg.id) {
                if let idx = result.firstIndex(where: { $0.id == msg.id }) {
                    result[idx] = msg
                }
                continue
            }
            seenIDs.insert(msg.id)
            result.append(msg)
        }

        return result.sorted { $0.sentAt < $1.sentAt }
    }
}
