import Foundation
import GMProto
import GSMSDomain
import LibGM
import OSLog

extension LibGMBackend: TimelineBackend, ConversationBackend, ContactsBackend {
    public func listConversations(count: Int, folder: ConversationFolder) async throws -> [Conversation] {
        let client = try await ensureClient()
        do {
            let conversations = try await client.listConversations(
                count: count,
                folder: Self.protoFolder(for: folder)
            )
            return conversations.map(LibGMEventMapper.mapConversation)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            libGMLog.error("listConversations failed: \(safe, privacy: .public)")
            throw error
        }
    }

    public func fetchMessagesPage(
        conversationID: ConversationID,
        count: Int,
        cursor: MessageCursor?
    ) async throws -> MessagesPage {
        let client = try await ensureClient()
        let protoCursor = cursor.map { item -> Client_Cursor in
            var cur = Client_Cursor()
            cur.lastItemID = item.lastItemID
            cur.lastItemTimestamp = item.lastItemTimestamp
            return cur
        }
        do {
            let response = try await client.fetchMessagesPage(
                conversationID: conversationID.rawValue,
                count: count,
                cursor: protoCursor
            )
            let mapped = response.messages.map(LibGMEventMapper.mapMessage)
            let nextCursor: MessageCursor? = response.hasCursor
                ? MessageCursor(
                    lastItemID: response.cursor.lastItemID,
                    lastItemTimestamp: response.cursor.lastItemTimestamp
                )
                : nil
            return MessagesPage(messages: mapped, nextCursor: nextCursor)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            libGMLog.error("fetchMessagesPage failed: \(safe, privacy: .public)")
            throw error
        }
    }

    public func sendMessage(_ request: SendMessageRequest) async throws {
        let client = try await ensureClient()
        let options = Self.makeSendOptions(from: request)
        do {
            let response = try await client.sendMessage(
                conversationID: request.conversationID.rawValue,
                text: request.text,
                options: options
            )
            try Self.validateSendResponse(response)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            libGMLog.error("sendMessage failed: \(safe, privacy: .public)")
            throw error
        }
    }

    public func markRead(conversationID: ConversationID, messageID: MessageID) async throws {
        let client = try await ensureClient()
        try await client.markRead(
            conversationID: conversationID.rawValue,
            messageID: messageID.rawValue
        )
    }

    public func setTyping(conversationID: ConversationID, isTyping: Bool, simNumber: Int32?) async throws {
        let client = try await ensureClient()
        let simPayload: Settings_SIMPayload? = simNumber.map { num in
            var payload = Settings_SIMPayload()
            payload.simnumber = num
            return payload
        }
        try await client.setTyping(
            conversationID: conversationID.rawValue,
            isTyping: isTyping,
            simPayload: simPayload
        )
    }

    public func setConversationMuted(conversationID: ConversationID, isMuted: Bool) async throws {
        let client = try await ensureClient()
        try await client.setConversationMuted(
            conversationID: conversationID.rawValue,
            isMuted: isMuted
        )
    }

    public func setConversationArchived(conversationID: ConversationID, archived: Bool) async throws {
        let client = try await ensureClient()
        try await client.updateConversationStatus(
            conversationID: conversationID.rawValue,
            status: archived ? .archived : .active
        )
    }

    public func deleteConversation(conversationID: ConversationID) async throws {
        let client = try await ensureClient()
        _ = try await client.deleteConversation(conversationID: conversationID.rawValue)
    }

    public func listContacts() async throws -> [Contact] {
        let client = try await ensureClient()
        let contacts = try await client.listContacts()
        return contacts.map(LibGMEventMapper.mapContact)
    }

    public func getOrCreateConversation(
        numbers: [String],
        rcsGroupName: String?,
        createRCSGroup: Bool
    ) async throws -> Conversation {
        let client = try await ensureClient()
        let response = try await client.getOrCreateConversation(
            numbers: numbers,
            rcsGroupName: rcsGroupName,
            createRCSGroup: createRCSGroup
        )
        guard !response.conversation.conversationID.isEmpty else {
            throw PairingFailure.transport("Phone did not return a conversation for the selected recipient.")
        }
        return LibGMEventMapper.mapConversation(response.conversation)
    }

    static func protoFolder(for folder: ConversationFolder) -> Client_ListConversationsRequest.Folder {
        switch folder {
        case .inbox:
            return .inbox
        case .archived:
            return .archive
        }
    }

    static func makeSendOptions(from request: SendMessageRequest) -> GMSendMessageOptions {
        let simPayload: Settings_SIMPayload? = request.simNumber.map { num in
            var payload = Settings_SIMPayload()
            payload.simnumber = num
            return payload
        }
        return GMSendMessageOptions(
            temporaryID: request.temporaryID,
            participantID: request.participantID,
            simPayload: simPayload,
            forceRCS: request.forceRCS,
            replyToMessageID: request.replyToMessageID
        )
    }

    static func validateSendResponse(_ response: Client_SendMessageResponse) throws {
        switch response.status {
        case .success, .unknown:
            return
        case .failure4:
            throw SendMessageError.rejected(statusCode: response.status.rawValue, isDefaultSMSIssue: true)
        default:
            throw SendMessageError.rejected(statusCode: response.status.rawValue, isDefaultSMSIssue: false)
        }
    }
}
