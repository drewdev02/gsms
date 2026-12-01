import Foundation
import GMProto
import GSMSDomain
import LibGM
import OSLog

extension LibGMBackend {
    public func listConversations(count: Int, folder: ConversationFolder) async throws -> [Conversation] {
        let client = try await ensureClient()
        do {
            let conversations = try await client.listConversations(
                count: count,
                folder: Self.protoFolder(for: folder)
            )
            let emptyIDCount = conversations.reduce(into: 0) { partial, conv in
                if conv.conversationID.isEmpty { partial += 1 }
            }
            if emptyIDCount > 0 {
                libGMLog.notice(
                    "listConversations missing conversationID count=\(emptyIDCount, privacy: .public)"
                )
            }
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
        guard !conversationID.rawValue.isEmpty else {
            libGMLog.notice("fetchMessagesPage skipped for empty conversationID")
            return MessagesPage(messages: [], nextCursor: nil)
        }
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
            let nextCursor = Self.nextCursor(from: response, mappedCount: mapped.count)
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
            let response: Client_SendMessageResponse
            if request.attachments.isEmpty {
                response = try await client.sendMessage(
                    conversationID: request.conversationID.rawValue,
                    text: request.text,
                    options: options
                )
            } else {
                var infos: [Conversations_MessageInfo] = []
                for attachment in request.attachments {
                    let uploaded = try await client.uploadMedia(
                        data: attachment.data,
                        fileName: attachment.fileName,
                        mimeType: attachment.mimeType
                    )
                    var mediaInfo = Conversations_MessageInfo()
                    mediaInfo.mediaContent = uploaded
                    infos.append(mediaInfo)
                }
                let trimmedText = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedText.isEmpty {
                    var textInfo = Conversations_MessageInfo()
                    textInfo.messageContent.content = request.text
                    infos.append(textInfo)
                }
                let rawRequest = Self.makeRawSendRequest(
                    conversationID: request.conversationID.rawValue,
                    messageInfo: infos,
                    options: options
                )
                response = try await client.sendMessage(rawRequest)
            }
            try Self.validateSendResponse(response)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            libGMLog.error("sendMessage failed: \(safe, privacy: .public)")
            throw error
        }
    }

    public func downloadMedia(mediaID: String, decryptionKey: Data) async throws -> Data {
        let client = try await ensureClient()
        return try await client.downloadMedia(mediaID: mediaID, decryptionKey: decryptionKey)
    }

    public func requestFullSizeImage(messageID: String, actionMessageID: String) async throws {
        let client = try await ensureClient()
        _ = try await client.getFullSizeImage(messageID: messageID, actionMessageID: actionMessageID)
    }

    public func sendReaction(messageID: MessageID, emoji: String, action: ReactionAction) async throws {
        let client = try await ensureClient()
        let protoAction: Client_SendReactionRequest.Action = (action == .add) ? .add : .remove
        try await client.sendReaction(messageID: messageID.rawValue, emoji: emoji, action: protoAction)
    }

    public func deleteMessage(messageID: MessageID) async throws {
        let client = try await ensureClient()
        let deleted = try await client.deleteMessage(messageID: messageID.rawValue)
        guard deleted else {
            throw PairingFailure.transport("Phone declined message deletion.")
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
        let normalized = GMIDNormalization.normalized(response.conversation)
        guard !normalized.conversationID.isEmpty else {
            throw PairingFailure.transport("Phone did not return a conversation for the selected recipient.")
        }
        return LibGMEventMapper.mapConversation(normalized)
    }

    static func nextCursor(from response: Client_ListMessagesResponse, mappedCount: Int) -> MessageCursor? {
        guard mappedCount > 0, response.hasCursor else { return nil }
        let id = response.cursor.lastItemID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return nil }
        return MessageCursor(lastItemID: id, lastItemTimestamp: response.cursor.lastItemTimestamp)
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

    static func makeRawSendRequest(
        conversationID: String,
        messageInfo: [Conversations_MessageInfo],
        options: GMSendMessageOptions
    ) -> Client_SendMessageRequest {
        let tempID = (options.temporaryID ?? UUID().uuidString).lowercased()
        var payload = Client_MessagePayload()
        payload.tmpID = tempID
        payload.tmpID2 = tempID
        payload.conversationID = conversationID
        payload.participantID = options.participantID
        payload.messageInfo = messageInfo

        var request = Client_SendMessageRequest()
        request.conversationID = conversationID
        request.messagePayload = payload
        request.tmpID = tempID
        request.forceRcs = options.forceRCS
        if let sim = options.simPayload {
            request.simpayload = sim
        }
        if let replyID = options.replyToMessageID {
            var reply = Client_ReplyPayload()
            reply.messageID = replyID
            request.reply = reply
        }
        return request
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
