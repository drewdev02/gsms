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
    private(set) var attachmentURLsByKey: [String: URL] = [:]

    @ObservationIgnored private var typingExpiryTasks: [ConversationID: Task<Void, Never>] = [:]
    @ObservationIgnored private var typingGenerationByConversation: [ConversationID: UUID] = [:]

    func messages(for conversationID: ConversationID) -> [Message] {
        messagesByConversation[conversationID] ?? []
    }

    func cachedAttachmentURL(forKey key: String) -> URL? {
        attachmentURLsByKey[key]
    }

    func setCachedAttachmentURL(_ url: URL, forKey key: String) {
        attachmentURLsByKey[key] = url
    }

    func removeCachedAttachmentURL(forKey key: String) {
        attachmentURLsByKey.removeValue(forKey: key)
    }

    func clearAttachmentURLCache() {
        attachmentURLsByKey.removeAll()
    }

    func replaceMessages(_ messages: [Message], for conversationID: ConversationID) {
        messagesByConversation[conversationID] = messages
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
            let cleaned = items.filter { !$0.isTombstone }.map { message -> Message in
                guard message.status == .sending else { return message }
                return Message(
                    id: message.id,
                    temporaryID: message.temporaryID,
                    conversationID: message.conversationID,
                    senderName: message.senderName,
                    participantID: message.participantID,
                    isOutgoing: message.isOutgoing,
                    body: message.body,
                    sentAt: message.sentAt,
                    status: .failed,
                    replyToMessageID: message.replyToMessageID,
                    isTombstone: message.isTombstone,
                    failureReason: message.failureReason ?? "Send interrupted before completion",
                    attachments: message.attachments,
                    reactions: message.reactions,
                    transport: message.transport
                )
            }
            messagesByConversation[id] = deduplicateAndSort(cleaned)
        }
    }

    func replaceFirstPage(_ page: MessagesPage, for conversationID: ConversationID) {
        let existing = (messagesByConversation[conversationID] ?? []).filter { !$0.isTombstone }
        let knownTransports = Dictionary(
            existing.compactMap { item in item.transport.map { (item.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let incoming = page.messages.filter { !$0.isTombstone }.map { message in
            message.keepingTransport(from: knownTransports[message.id])
        }
        let earliestPageDate = incoming.map(\.sentAt).min()
        let preserved = existing.filter { item in
            if item.status == .sending || item.status == .failed {
                return true
            }
            guard let earliestPageDate else { return true }
            return item.sentAt < earliestPageDate
        }
        let hadLoadedOlderHistory = cursors[conversationID] != nil || hasMoreHistory[conversationID] == true
        messagesByConversation[conversationID] = deduplicateAndSort(preserved + incoming)
        if !hadLoadedOlderHistory {
            cursors[conversationID] = page.nextCursor
            hasMoreHistory[conversationID] = page.nextCursor != nil
        }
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
        attachments: [Attachment] = [],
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
            replyToMessageID: replyToMessageID,
            attachments: attachments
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
        var list = messagesByConversation[message.conversationID] ?? []
        if message.isTombstone {
            list.removeAll {
                $0.id == message.id
                    || (message.temporaryID != nil && $0.temporaryID == message.temporaryID)
            }
            messagesByConversation[message.conversationID] = list
            return
        }
        if let tempID = message.temporaryID,
           let matchIndex = list.firstIndex(where: {
               $0.id.rawValue == tempID || ($0.temporaryID != nil && $0.temporaryID == tempID)
           }) {
            list[matchIndex] = message.keepingTransport(from: list[matchIndex].transport)
        } else if let idIndex = list.firstIndex(where: { $0.id == message.id }) {
            list[idIndex] = message.keepingTransport(from: list[idIndex].transport)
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
            failureReason: reason,
            attachments: old.attachments,
            reactions: old.reactions,
            transport: old.transport
        )
        messagesByConversation[conversationID] = list
    }

    func recordTyping(_ event: TypingEvent, ttl: Duration = .seconds(8)) {
        typingExpiryTasks[event.conversationID]?.cancel()
        typingExpiryTasks[event.conversationID] = nil

        guard event.isTyping else {
            typingGenerationByConversation.removeValue(forKey: event.conversationID)
            typingParticipantByConversation.removeValue(forKey: event.conversationID)
            return
        }

        let token = UUID()
        typingGenerationByConversation[event.conversationID] = token
        typingParticipantByConversation[event.conversationID] = event.participantNumber
        typingExpiryTasks[event.conversationID] = Task { [weak self] in
            try? await Task.sleep(for: ttl)
            guard !Task.isCancelled else { return }
            self?.clearTypingIfExpired(for: event.conversationID, matching: token)
        }
    }

    func clearTypingIfExpired(for conversationID: ConversationID) {
        typingExpiryTasks[conversationID]?.cancel()
        typingExpiryTasks[conversationID] = nil
        typingGenerationByConversation.removeValue(forKey: conversationID)
        typingParticipantByConversation.removeValue(forKey: conversationID)
    }

    private func clearTypingIfExpired(for conversationID: ConversationID, matching token: UUID) {
        guard typingGenerationByConversation[conversationID] == token else { return }
        clearTypingIfExpired(for: conversationID)
    }

    func removeConversation(_ id: ConversationID) {
        typingExpiryTasks[id]?.cancel()
        typingExpiryTasks.removeValue(forKey: id)
        typingGenerationByConversation.removeValue(forKey: id)
        typingParticipantByConversation.removeValue(forKey: id)
        messagesByConversation.removeValue(forKey: id)
        cursors.removeValue(forKey: id)
        hasMoreHistory.removeValue(forKey: id)
    }

    func reset() {
        for task in typingExpiryTasks.values { task.cancel() }
        typingExpiryTasks.removeAll()
        typingGenerationByConversation.removeAll()
        typingParticipantByConversation.removeAll()
        attachmentURLsByKey.removeAll()
        messagesByConversation.removeAll()
        cursors.removeAll()
        hasMoreHistory.removeAll()
        loadingConversationIDs.removeAll()
    }

    private func deduplicateAndSort(_ items: [Message]) -> [Message] {
        var byID: [MessageID: Message] = [:]
        var idByTemp: [String: MessageID] = [:]

        for msg in items {
            if let temp = msg.temporaryID, !temp.isEmpty {
                if let priorID = idByTemp[temp], priorID != msg.id {
                    byID.removeValue(forKey: priorID)
                }
                let tempKeyID = MessageID(rawValue: temp)
                if tempKeyID != msg.id,
                   let placeholder = byID[tempKeyID],
                   placeholder.status == .sending || placeholder.temporaryID == temp {
                    byID.removeValue(forKey: tempKeyID)
                }
                idByTemp[temp] = msg.id
            }
            byID[msg.id] = msg.keepingTransport(from: byID[msg.id]?.transport)
        }

        return byID.values.sorted { $0.sentAt < $1.sentAt }
    }
}

extension TimelineModel {
    func applyReaction(
        _ emoji: String,
        action: ReactionAction,
        participantID: String,
        to messageID: MessageID,
        in conversationID: ConversationID
    ) {
        var list = messages(for: conversationID)
        guard let idx = list.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        let target = list[idx]
        let updated = FakeBackend.updatedReactions(
            target.reactions,
            emoji: emoji,
            action: action,
            participantID: participantID
        )
        list[idx] = Message(
            id: target.id,
            temporaryID: target.temporaryID,
            conversationID: target.conversationID,
            senderName: target.senderName,
            participantID: target.participantID,
            isOutgoing: target.isOutgoing,
            body: target.body,
            sentAt: target.sentAt,
            status: target.status,
            replyToMessageID: target.replyToMessageID,
            isTombstone: target.isTombstone,
            failureReason: target.failureReason,
            attachments: target.attachments,
            reactions: updated,
            transport: target.transport
        )
        replaceMessages(list, for: conversationID)
    }

    func searchMatches(in conversationID: ConversationID, query: String) -> [MessageID] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return messages(for: conversationID).compactMap { msg in
            guard !msg.isTombstone else { return nil }
            if msg.body.localizedStandardContains(trimmed)
                || msg.attachments.contains(where: { $0.fileName.localizedStandardContains(trimmed) }) {
                return msg.id
            }
            return nil
        }
    }
}
