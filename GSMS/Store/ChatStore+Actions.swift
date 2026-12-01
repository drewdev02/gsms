import Foundation
import GSMSData
import GSMSDomain

extension ChatStore {
    func selectConversation(_ id: ConversationID?) async {
        if let previousID = selectedConversationID, previousID != id, lastTypingSentAt != .distantPast {
            notifyTypingIfNeeded(for: previousID, isTyping: false)
        }
        updateSelectedConversationID(id)
        scheduleSnapshotSave()
        guard let id else { return }
        let loaded = await loadInitialMessagesIfNeeded(for: id)
        if loaded {
            await markConversationReadIfNeeded(id)
        }
    }

    @discardableResult
    func loadInitialMessagesIfNeeded(for conversationID: ConversationID) async -> Bool {
        guard !conversationID.rawValue.isEmpty, !timelineModel.isLoading(for: conversationID) else { return false }
        timelineModel.setLoading(true, for: conversationID)
        defer { timelineModel.setLoading(false, for: conversationID) }
        do {
            let page = try await backend.fetchMessagesPage(
                conversationID: conversationID,
                count: 35,
                cursor: nil
            )
            timelineModel.replaceFirstPage(page, for: conversationID)
            scheduleSnapshotSave()
            return true
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
            return false
        }
    }

    func loadMoreHistory(for conversationID: ConversationID) async {
        guard !conversationID.rawValue.isEmpty,
            timelineModel.hasMore(for: conversationID),
            !timelineModel.isLoading(for: conversationID),
            let cursor = timelineModel.cursor(for: conversationID)
        else {
            return
        }
        timelineModel.setLoading(true, for: conversationID)
        defer { timelineModel.setLoading(false, for: conversationID) }
        do {
            let page = try await backend.fetchMessagesPage(
                conversationID: conversationID,
                count: 35,
                cursor: cursor
            )
            timelineModel.prependPage(page, for: conversationID)
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func sendCurrentDraft(forceRCS: Bool = false) async {
        guard let conversationID = selectedConversationID else { return }
        let draft = draftsModel.draft(for: conversationID)
        let attachments = draftsModel.attachments(for: conversationID)
        let body = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || !attachments.isEmpty else { return }

        draftsModel.clearSentDraft(for: conversationID)
        notifyTypingIfNeeded(for: conversationID, isTyping: false)
        await dispatchOutgoingMessage(
            text: body,
            attachments: attachments,
            to: conversationID,
            replyToMessageID: draft.replyToMessageID?.rawValue,
            forceRCS: forceRCS
        )
    }

    func retryMessage(_ message: Message) async {
        let tempID = UUID().uuidString.lowercased()
        let conv = conversationsModel.all.first { $0.id == message.conversationID }
        let draft = draftsModel.draft(for: message.conversationID)
        let defaultSIM = connectionModel.simCards.first(where: \.isDefault)?.simNumber
        let simNumber = draft.selectedSIMNumber ?? conv?.simNumber ?? defaultSIM

        var outgoingAttachments: [OutgoingAttachment] = []
        for attachment in message.attachments {
            let rawData: Data? =
                switch attachment.source {
                case .inline(let data):
                    data
                case .remote, .unavailable:
                    if let url = await loadAttachmentURL(for: attachment) {
                        try? Data(contentsOf: url)
                    } else {
                        nil
                    }
                }
            if let rawData {
                outgoingAttachments.append(
                    OutgoingAttachment(
                        fileName: attachment.fileName,
                        mimeType: attachment.mimeType,
                        data: rawData,
                        kind: attachment.kind
                    )
                )
            }
        }

        timelineModel.removeFailedMessage(id: message.id, in: message.conversationID)
        timelineModel.beginOptimisticSend(
            conversationID: message.conversationID,
            text: message.body,
            temporaryID: tempID,
            participantID: message.participantID,
            replyToMessageID: message.replyToMessageID,
            attachments: message.attachments
        )
        let request = SendMessageRequest(
            conversationID: message.conversationID,
            text: message.body,
            temporaryID: tempID,
            participantID: message.participantID,
            simNumber: simNumber,
            forceRCS: false,
            replyToMessageID: message.replyToMessageID,
            attachments: outgoingAttachments
        )
        await dispatchSend(request)
    }

    func notifyTypingIfNeeded(for conversationID: ConversationID, isTyping: Bool) {
        if isTyping {
            guard Date().timeIntervalSince(lastTypingSentAt) >= 4 else { return }
            lastTypingSentAt = Date()
        } else {
            guard lastTypingSentAt != .distantPast else { return }
            lastTypingSentAt = .distantPast
        }
        let conv = conversationsModel.all.first { $0.id == conversationID }
        let sim = draftsModel.draft(for: conversationID).selectedSIMNumber ?? conv?.simNumber
        Task {
            try? await backend.setTyping(conversationID: conversationID, isTyping: isTyping, simNumber: sim)
        }
    }

    func togglePin(for conversationID: ConversationID) {
        let next = !conversationsModel.isPinned(conversationID)
        conversationsModel.setPinned(next, for: conversationID)
        scheduleSnapshotSave()
    }

    func toggleLocalUnread(for conversationID: ConversationID) async {
        guard let conv = conversationsModel.all.first(where: { $0.id == conversationID }) else { return }
        if conversationsModel.isEffectiveUnread(conv) {
            await markConversationReadIfNeeded(conversationID)
            conversationsModel.clearUnread(for: conversationID)
        } else {
            conversationsModel.setLocalUnread(true, for: conversationID)
        }
        scheduleSnapshotSave()
    }

    func toggleMute(for conversationID: ConversationID) async {
        guard let conv = conversationsModel.all.first(where: { $0.id == conversationID }) else { return }
        let next = !conv.isMuted
        conversationsModel.updateMute(next, for: conversationID)
        scheduleSnapshotSave()
        do {
            try await backend.setConversationMuted(conversationID: conversationID, isMuted: next)
            conversationsModel.updateMute(next, for: conversationID)
        } catch {
            conversationsModel.updateMute(!next, for: conversationID)
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func toggleArchive(for conversationID: ConversationID) async {
        guard let conv = conversationsModel.all.first(where: { $0.id == conversationID }) else { return }
        let next = !conv.isArchived
        conversationsModel.updateArchived(next, for: conversationID)
        if next, selectedConversationID == conversationID {
            updateSelectedConversationID(nil)
        }
        scheduleSnapshotSave()
        do {
            try await backend.setConversationArchived(conversationID: conversationID, archived: next)
            conversationsModel.updateArchived(next, for: conversationID)
        } catch {
            conversationsModel.updateArchived(!next, for: conversationID)
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func deleteConversation(_ conversationID: ConversationID) async {
        do {
            try await backend.deleteConversation(conversationID: conversationID)
            conversationsModel.remove(id: conversationID)
            timelineModel.removeConversation(conversationID)
            draftsModel.removeDraft(for: conversationID)
            if selectedConversationID == conversationID {
                updateSelectedConversationID(nil)
            }
            scheduleSnapshotSave()
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func refreshContacts() async {
        let gmContacts = (try? await backend.listContacts()) ?? []
        let macContacts = await contactsResolver?.fetchContacts() ?? []
        updateContacts(MacContactsResolver.merge(gmContacts: gmContacts, macContacts: macContacts))
    }

    @discardableResult
    func startNewConversation(
        numbers: [String],
        rcsGroupName: String? = nil,
        createRCSGroup: Bool = false
    ) async -> Conversation? {
        let cleaned =
            numbers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }
        do {
            let conv = try await backend.getOrCreateConversation(
                numbers: cleaned,
                rcsGroupName: rcsGroupName,
                createRCSGroup: createRCSGroup || cleaned.count > 1
            )
            conversationsModel.merge([conv])
            await selectConversation(conv.id)
            return conv
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
            return nil
        }
    }

    func appFocusChanged(_ isActiveAndKey: Bool) {
        updateFrontmostKey(isActiveAndKey)
        guard isActiveAndKey, isWindowVisible, let id = selectedConversationID else { return }
        if let conv = conversationsModel.all.first(where: { $0.id == id }),
            conversationsModel.isEffectiveUnread(conv)
        {
            Task { await self.markConversationReadIfNeeded(id) }
        }
    }

    func markConversationReadIfNeeded(
        _ conversationID: ConversationID,
        explicitMessageID: MessageID? = nil
    ) async {
        guard !conversationID.rawValue.isEmpty else { return }
        conversationsModel.clearUnread(for: conversationID)
        scheduleSnapshotSave()
        await notifier?.clearDelivered(for: conversationID)

        let latestTimelineID = timelineModel.messages(for: conversationID).last { msg in
            msg.status != .sending && msg.status != .failed && msg.temporaryID != msg.id.rawValue
        }?.id
        let fallbackLatestID = conversationsModel.all.first { $0.id == conversationID }?.latestMessageID
        guard let targetID = explicitMessageID ?? latestTimelineID ?? fallbackLatestID else { return }
        try? await backend.markRead(conversationID: conversationID, messageID: targetID)
    }

    func markAllConversationsRead() async {
        let unreadIDs = conversationsModel.all.compactMap { conv in
            conversationsModel.isEffectiveUnread(conv) ? conv.id : nil
        }
        for id in unreadIDs {
            await markConversationReadIfNeeded(id)
        }
    }

    func dispatchSend(_ request: SendMessageRequest) async {
        do {
            try await backend.sendMessage(request)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            timelineModel.markSendFailed(temporaryID: request.temporaryID, in: request.conversationID, reason: safe)
            connectionModel.errorMessage = safe
            scheduleSnapshotSave()
        }
    }

    func performConnectAndLoad() async {
        setSyncing(true)
        connectionModel.errorMessage = nil
        defer { setSyncing(false) }
        do {
            try await backend.connect()
            await notifier?.requestAuthorizationIfNeeded()
            try await syncInitialData()
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func syncInitialData() async throws {
        let inbox = try await backend.listConversations(count: 50, folder: .inbox)
        conversationsModel.merge(inbox)
        let archived = (try? await backend.listConversations(count: 25, folder: .archived)) ?? []
        conversationsModel.merge(archived)
        if let selectedConversationID {
            await loadInitialMessagesIfNeeded(for: selectedConversationID)
        }
        hasCompletedInitialSync = true
        scheduleSnapshotSave()
    }

    func hydrateFromSnapshotIfAvailable() async {
        guard let snapshotStore, let snapshot = try? await snapshotStore.load() else {
            return
        }
        conversationsModel.hydrateOverlays(
            pinned: snapshot.pinnedConversationIDs,
            unreadOverlay: snapshot.unreadOverlayIDs
        )
        conversationsModel.merge(snapshot.conversations.filter { !$0.id.rawValue.isEmpty })
        timelineModel.hydrate(snapshot.messagesByConversation)
        draftsModel.hydrate(snapshot.drafts)
        connectionModel.updateSIMCards(snapshot.simCards)
        if selectedConversationID == nil,
            let lastID = snapshot.lastSelectedConversationID,
            !lastID.rawValue.isEmpty,
            conversationsModel.all.contains(where: { $0.id == lastID })
        {
            updateSelectedConversationID(lastID)
        }
    }
}
