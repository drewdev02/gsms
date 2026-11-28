import Foundation
import GSMSDomain

actor FakeBackend: MessagesBackend, SessionRefreshingBackend {
    nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation

    private var paired: Bool
    private(set) var lastDeviceIndex: Int?
    private(set) var connectCallCount = 0
    private(set) var sentRequests: [SendMessageRequest] = []
    private(set) var markedReadIDs: [(ConversationID, MessageID)] = []

    private var storedConversations: [Conversation]
    private var storedMessages: [ConversationID: [Message]]
    private var storedContacts: [Contact]
    private var storedSIMs: [SIMInfo]
    private var failNextConnectError: Error?
    private var failNextSendError: Error?

    init(
        initiallyPaired: Bool = false,
        longHistory: Bool = false
    ) {
        self.paired = initiallyPaired
        self.storedConversations = Self.demoConversations
        self.storedMessages = Self.makeDemoMessages(longHistory: longHistory)
        self.storedContacts = Self.demoContacts
        self.storedSIMs = Self.demoSIMs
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
        let all = (storedMessages[conversationID] ?? []).sorted { $0.sentAt < $1.sentAt }
        let eligible: [Message]
        if let cursor {
            eligible = all.filter { $0.sentAt.timeIntervalSince1970 < Double(cursor.lastItemTimestamp) }
        } else {
            eligible = all
        }
        let slice = Array(eligible.suffix(count))
        let hasEarlier = eligible.count > slice.count
        let nextCursor: MessageCursor? = hasEarlier ? slice.first.map { msg in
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
            replyToMessageID: request.replyToMessageID
        )
        var list = storedMessages[request.conversationID] ?? []
        list.append(echoed)
        storedMessages[request.conversationID] = list
        if let idx = storedConversations.firstIndex(where: { $0.id == request.conversationID }) {
            let conv = storedConversations[idx]
            storedConversations[idx] = Conversation(
                id: conv.id,
                stableID: conv.stableID,
                title: conv.title,
                snippet: request.text,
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
        continuation.yield(.message(echoed, isOld: false))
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
            isRCS: createRCSGroup || numbers.count > 1,
            isGroup: createRCSGroup || numbers.count > 1
        )
        storedConversations.insert(created, at: 0)
        storedMessages[id] = []
        continuation.yield(.conversation(created))
        return created
    }
}

extension FakeBackend {
    func startGaiaPairing(cookies: [SessionCookie], deviceIndex: Int?) async throws -> String {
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
}
