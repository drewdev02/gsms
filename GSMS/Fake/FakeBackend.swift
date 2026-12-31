import Foundation
import GSMSDomain

struct RecordedReaction: Equatable, Sendable {
    let messageID: MessageID
    let emoji: String
    let action: ReactionAction
}

actor FakeBackend: MessagesBackend, SessionRefreshingBackend {
    nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation

    private var paired: Bool
    private(set) var lastDeviceIndex: Int?
    private(set) var connectCallCount = 0
    private(set) var listConversationsCallCount = 0
    private(set) var fetchMessagesCallCount = 0
    private(set) var sentRequests: [SendMessageRequest] = []
    private(set) var markedReadIDs: [(ConversationID, MessageID)] = []
    private(set) var recordedReactions: [RecordedReaction] = []
    private(set) var deletedMessageIDs: [MessageID] = []

    private var storedConversations: [Conversation]
    private var storedMessages: [ConversationID: [Message]]
    private var storedContacts: [Contact]
    private var storedSIMs: [SIMInfo]
    private var storedBlobs: [String: Data]
    private var failNextConnectError: Error?
    private var failNextSendError: Error?
    private var failNextArchiveError: Error?
    private(set) var lastCreateRCSGroupFlag: Bool?

    init(
        initiallyPaired: Bool = false,
        longHistory: Bool = false
    ) {
        self.paired = initiallyPaired
        self.storedConversations = Self.demoConversations
        self.storedMessages = Self.makeDemoMessages(longHistory: longHistory)
        self.storedContacts = Self.demoContacts
        self.storedSIMs = Self.demoSIMs
        self.storedBlobs = Self.demoMediaBlobs
        var captured: AsyncStream<ChatEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
    }

    var isPaired: Bool { paired }

    func setNextConnectError(_ error: Error?) {
        failNextConnectError = error
    }

    func setNextSendError(_ error: Error?) {
        failNextSendError = error
    }

    func setNextArchiveError(_ error: Error?) {
        failNextArchiveError = error
    }

    func emit(_ event: ChatEvent) {
        if case .pairing(.paired) = event {
            paired = true
        }
        continuation.yield(event)
    }

    func connect() async throws {
        guard paired else { throw PairingFailure.missingCookies }
        if let failNextConnectError {
            self.failNextConnectError = nil
            throw failNextConnectError
        }
        connectCallCount += 1
        continuation.yield(.health(.connected(sessionID: "fake-session")))
        continuation.yield(.simCards(storedSIMs))
        for conv in storedConversations {
            continuation.yield(.conversation(conv))
        }
    }

    func disconnect() async {
        continuation.yield(.health(.disconnected))
    }

    func reconnect() async throws {
        try await connect()
    }

    func refreshCookiesAndReconnect(cookies: [SessionCookie]) async throws {
        guard !cookies.isEmpty else { throw PairingFailure.missingCookies }
        try await reconnect()
    }

    func listConversations(count: Int) async throws -> [Conversation] {
        try await listConversations(count: count, folder: .inbox)
    }

    func listConversations(count: Int, folder: ConversationFolder) async throws -> [Conversation] {
        listConversationsCallCount += 1
        let filtered = storedConversations.filter { conv in
            folder == .archived ? conv.isArchived : !conv.isArchived
        }
        return Array(filtered.prefix(count))
    }

    func fetchMessagesPage(
        conversationID: ConversationID,
        count: Int,
        cursor: MessageCursor?
    ) async throws -> MessagesPage {
        fetchMessagesCallCount += 1
        let all = (storedMessages[conversationID] ?? []).sorted { $0.sentAt < $1.sentAt }
        let eligible: [Message]
        if let cursor {
            eligible = all.filter { $0.sentAt.timeIntervalSince1970 < Double(cursor.lastItemTimestamp) }
        } else {
            eligible = all
        }
        let slice = Array(eligible.suffix(count))
        let hasEarlier = eligible.count > slice.count
        let nextCursor: MessageCursor? =
            hasEarlier
            ? slice.first.map { msg in
                MessageCursor(lastItemID: msg.id.rawValue, lastItemTimestamp: Int64(msg.sentAt.timeIntervalSince1970))
            } : nil
        return MessagesPage(messages: slice, nextCursor: nextCursor)
    }

    func sendMessage(_ request: SendMessageRequest) async throws {
        sentRequests.append(request)
        if let failNextSendError {
            self.failNextSendError = nil
            throw failNextSendError
        }
        let mappedAttachments = makeEchoedAttachments(from: request)
        let isRCSThread = storedConversations.first { $0.id == request.conversationID }?.isRCS == true
        let echoed = Message(
            id: MessageID(rawValue: "srv-\(request.temporaryID)"),
            temporaryID: request.temporaryID,
            conversationID: request.conversationID,
            senderName: "Me",
            participantID: request.participantID,
            isOutgoing: true,
            body: request.text,
            sentAt: Date(),
            status: .sent,
            replyToMessageID: request.replyToMessageID,
            attachments: mappedAttachments,
            transport: isRCSThread ? .rcs : .sms
        )
        var list = storedMessages[request.conversationID] ?? []
        list.append(echoed)
        storedMessages[request.conversationID] = list
        updateConversationSnippetAfterSend(for: request, echoed: echoed, attachments: mappedAttachments)
        continuation.yield(.message(echoed, isOld: false))
    }

    private func makeEchoedAttachments(from request: SendMessageRequest) -> [Attachment] {
        request.attachments.enumerated().map { idx, item -> Attachment in
            let mediaID = "fake-media-\(request.temporaryID)-\(idx)"
            storedBlobs[mediaID] = item.data
            let fakeKey = Data(repeating: 0x11, count: 32)
            return Attachment(
                id: mediaID,
                kind: item.kind,
                fileName: item.fileName,
                mimeType: item.mimeType,
                byteSize: Int64(item.data.count),
                source: .remote(mediaID: mediaID, decryptionKey: fakeKey, needsFullSizeRequest: false)
            )
        }
    }

    private func updateConversationSnippetAfterSend(
        for request: SendMessageRequest,
        echoed: Message,
        attachments: [Attachment]
    ) {
        guard let idx = storedConversations.firstIndex(where: { $0.id == request.conversationID }) else { return }
        let conv = storedConversations[idx]
        let preview = request.text.isEmpty ? (attachments.first?.fileName ?? "Attachment") : request.text
        storedConversations[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: preview,
            lastMessageAt: echoed.sentAt,
            unreadCount: 0,
            isMuted: conv.isMuted,
            isArchived: conv.isArchived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            latestMessageID: echoed.id,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
        continuation.yield(.conversation(storedConversations[idx]))
    }

    func markRead(conversationID: ConversationID, messageID: MessageID) async throws {
        markedReadIDs.append((conversationID, messageID))
        if let idx = storedConversations.firstIndex(where: { $0.id == conversationID }) {
            let conv = storedConversations[idx]
            storedConversations[idx] = Conversation(
                id: conv.id,
                stableID: conv.stableID,
                title: conv.title,
                snippet: conv.snippet,
                lastMessageAt: conv.lastMessageAt,
                unreadCount: 0,
                isMuted: conv.isMuted,
                isArchived: conv.isArchived,
                isRCS: conv.isRCS,
                isGroup: conv.isGroup,
                avatarHexColor: conv.avatarHexColor,
                defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
                participants: conv.participants,
                simNumber: conv.simNumber
            )
            continuation.yield(.conversation(storedConversations[idx]))
        }
    }

    func setTyping(conversationID: ConversationID, isTyping: Bool, simNumber: Int32?) async throws {}
}

extension FakeBackend {
    func setConversationMuted(conversationID: ConversationID, isMuted: Bool) async throws {
        guard let idx = storedConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        let conv = storedConversations[idx]
        storedConversations[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: conv.snippet,
            lastMessageAt: conv.lastMessageAt,
            unreadCount: conv.unreadCount,
            isMuted: isMuted,
            isArchived: conv.isArchived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
        continuation.yield(.conversation(storedConversations[idx]))
    }

    func setConversationArchived(conversationID: ConversationID, archived: Bool) async throws {
        if let failNextArchiveError {
            self.failNextArchiveError = nil
            throw failNextArchiveError
        }
        guard let idx = storedConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        let conv = storedConversations[idx]
        storedConversations[idx] = Conversation(
            id: conv.id,
            stableID: conv.stableID,
            title: conv.title,
            snippet: conv.snippet,
            lastMessageAt: conv.lastMessageAt,
            unreadCount: conv.unreadCount,
            isMuted: conv.isMuted,
            isArchived: archived,
            isRCS: conv.isRCS,
            isGroup: conv.isGroup,
            avatarHexColor: conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingParticipantID,
            participants: conv.participants,
            simNumber: conv.simNumber
        )
        continuation.yield(.conversation(storedConversations[idx]))
    }

    func deleteConversation(conversationID: ConversationID) async throws {
        storedConversations.removeAll { $0.id == conversationID }
        storedMessages[conversationID] = nil
    }

    func listContacts() async throws -> [Contact] {
        storedContacts
    }

    func getOrCreateConversation(
        numbers: [String],
        rcsGroupName: String?,
        createRCSGroup: Bool
    ) async throws -> Conversation {
        lastCreateRCSGroupFlag = createRCSGroup
        let joined = numbers.joined(separator: ", ")
        let title = (rcsGroupName?.isEmpty == false) ? rcsGroupName! : joined
        let id = ConversationID(rawValue: "demo-\(UUID().uuidString.prefix(6))")
        let created = Conversation(
            id: id,
            title: title,
            snippet: "",
            lastMessageAt: Date(),
            unreadCount: 0,
            isMuted: false,
            isRCS: createRCSGroup,
            isGroup: numbers.count > 1
        )
        storedConversations.insert(created, at: 0)
        storedMessages[id] = []
        continuation.yield(.conversation(created))
        return created
    }

    func startGaiaPairing(
        cookies: [SessionCookie],
        deviceIndex: Int?,
        attestation: AttestationToken?
    ) async throws -> String {
        guard !cookies.isEmpty else { throw PairingFailure.missingCookies }
        let idx = deviceIndex ?? 0
        lastDeviceIndex = idx
        continuation.yield(.pairing(.awaitingEmojiConfirmation(emoji: "🚀", deviceIndex: idx)))
        return "🚀"
    }

    func finishGaiaPairing() async throws -> String {
        paired = true
        let phoneID = "fake-pixel-9"
        continuation.yield(.pairing(.paired(phoneID: phoneID)))
        return phoneID
    }

    func cancelGaiaPairing() async throws {
        continuation.yield(.pairing(.idle))
    }

    func startQRPairing() async throws -> String {
        let url = "https://messages.google.com/web/pair?demo=gsms"
        continuation.yield(.pairing(.awaitingQRScan(url: url)))
        return url
    }

    func unpair() async throws {
        paired = false
        continuation.yield(.pairing(.idle))
        continuation.yield(.health(.disconnected))
    }

    func downloadMedia(mediaID: String, decryptionKey: Data) async throws -> Data {
        if let data = storedBlobs[mediaID] {
            return data
        }
        throw PairingFailure.transport("Missing fake media blob.")
    }

    func requestFullSizeImage(messageID: String, actionMessageID: String) async throws {}

    func sendReaction(messageID: MessageID, emoji: String, action: ReactionAction) async throws {
        recordedReactions.append(RecordedReaction(messageID: messageID, emoji: emoji, action: action))
        for (convID, messages) in storedMessages {
            guard let idx = messages.firstIndex(where: { $0.id == messageID }) else { continue }
            var list = messages
            let target = list[idx]
            let updatedReactions = Self.updatedReactions(
                target.reactions,
                emoji: emoji,
                action: action,
                participantID: "me-1"
            )
            let replaced = Message(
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
                reactions: updatedReactions,
                transport: target.transport
            )
            list[idx] = replaced
            storedMessages[convID] = list
            continuation.yield(.message(replaced, isOld: false))
            return
        }
    }

    func deleteMessage(messageID: MessageID) async throws {
        deletedMessageIDs.append(messageID)
        for (convID, messages) in storedMessages {
            guard let idx = messages.firstIndex(where: { $0.id == messageID }) else { continue }
            var list = messages
            let removed = list.remove(at: idx)
            storedMessages[convID] = list
            let tombstone = Message(
                id: removed.id,
                conversationID: removed.conversationID,
                senderName: removed.senderName,
                isOutgoing: removed.isOutgoing,
                body: "",
                sentAt: removed.sentAt,
                status: removed.status,
                isTombstone: true
            )
            continuation.yield(.message(tombstone, isOld: false))
            return
        }
    }
}
