import Foundation
import GSMSDomain
import LibGM

public enum LibGMEventMapper {
    public static func map(_ event: GMEvent, deviceIndex: Int, sessionID: String) -> ChatEvent? {
        if let pairingEvent = mapPairingEvent(event, deviceIndex: deviceIndex) {
            return pairingEvent
        }
        if let healthEvent = mapHealthEvent(event, sessionID: sessionID) {
            return healthEvent
        }
        switch event {
        case .conversation(let conversation):
            return .conversation(mapConversation(conversation))
        case .message(let message, let isOld):
            return .message(mapMessage(message), isOld: isOld)
        case .typing(let typing):
            return .typing(mapTyping(typing))
        case .settings(let settings):
            return .simCards(mapSettings(settings))
        default:
            return nil
        }
    }

    private static func mapHealthEvent(_ event: GMEvent, sessionID: String) -> ChatEvent? {
        switch event {
        case .gaiaLoggedOut, .listenFatalError:
            return .health(.sessionExpired)
        case .listenTemporaryError:
            return .health(.reconnecting)
        case .listenRecovered, .phoneRespondingAgain:
            return .health(.connected(sessionID: sessionID))
        case .phoneNotResponding:
            return .health(.phoneUnreachable)
        case .browserActive(let activeSessionID):
            return .health(.connected(sessionID: activeSessionID))
        default:
            return nil
        }
    }

    private static func mapPairingEvent(_ event: GMEvent, deviceIndex: Int) -> ChatEvent? {
        switch event {
        case .qrCode(let url):
            return .pairing(.awaitingQRScan(url: url))
        case .gaiaPairingEmoji(let emoji):
            return .pairing(.awaitingEmojiConfirmation(emoji: emoji, deviceIndex: deviceIndex))
        case .pairSuccessful(let phoneID, _):
            return .pairing(.paired(phoneID: phoneID))
        default:
            return nil
        }
    }

    public static func mapConversation(_ conv: Conversations_Conversation) -> Conversation {
        let conv = GMIDNormalization.normalized(conv)
        let identity = GMStableConversationIdentity.make(conversation: conv)
        let participants = conv.participants.map(mapParticipant)
        let fallbackTitle = participants.first(where: { !$0.isMe && !$0.name.isEmpty })?.name
            ?? participants.first(where: { !$0.name.isEmpty })?.name
            ?? conv.conversationID
        let title = conv.name.isEmpty ? fallbackTitle : conv.name
        let seconds = TimeInterval(conv.lastMessageTimestamp) / 1_000_000
        let lastDate = conv.lastMessageTimestamp > 0 ? Date(timeIntervalSince1970: seconds) : Date.distantPast
        let simNumber: Int32? = (conv.hasSimCard && conv.simCard.hasSimdata && conv.simCard.simdata.hasSimpayload)
            ? conv.simCard.simdata.simpayload.simnumber
            : nil
        let latestID = conv.latestMessageID.isEmpty ? nil : MessageID(rawValue: conv.latestMessageID)

        return Conversation(
            id: ConversationID(rawValue: conv.conversationID),
            stableID: identity.stableID,
            title: title,
            snippet: conv.latestMessage.displayContent,
            lastMessageAt: lastDate,
            unreadCount: conv.unread ? 1 : 0,
            isMuted: false,
            isArchived: conv.status == .archived || conv.status == .keepArchived,
            isRCS: conv.type == .rcs,
            isGroup: conv.isGroupChat,
            avatarHexColor: conv.avatarHexColor.isEmpty ? nil : conv.avatarHexColor,
            defaultOutgoingParticipantID: conv.defaultOutgoingID.isEmpty ? nil : conv.defaultOutgoingID,
            latestMessageID: latestID,
            participants: participants,
            simNumber: simNumber
        )
    }

    public static func mapParticipant(_ participant: Conversations_Participant) -> Participant {
        let number = participant.id.number
        let formatted = participant.formattedNumber.isEmpty ? number : participant.formattedNumber
        let fullName = participant.fullName.isEmpty ? participant.firstName : participant.fullName
        let name = fullName.isEmpty ? formatted : fullName
        let simNum: Int32? = participant.hasSimPayload ? participant.simPayload.simnumber : nil

        return Participant(
            id: ParticipantID(rawValue: participant.id.participantID),
            name: name,
            formattedNumber: formatted,
            normalizedNumber: PhoneNormalization.normalize(number),
            isMe: participant.isMe,
            isVisible: participant.isVisible,
            avatarHexColor: participant.avatarHexColor.isEmpty ? nil : participant.avatarHexColor,
            simNumber: simNum
        )
    }

    public static func mapMessage(_ msg: Conversations_Message) -> Message {
        let msg = GMIDNormalization.normalized(msg)
        let attachments = extractAttachments(from: msg)
        let reactions = extractReactions(from: msg)
        let body = extractBody(from: msg)
        let statusType = msg.messageStatus.status
        let raw = statusType.rawValue
        let isOutgoing = raw >= 1 && raw < 100
        let isTombstone = (raw >= 200 && raw < 300)
            || statusType == .messageDeleted
            || statusType == .outgoingDeleted
            || statusType == .incomingDeleted
        let seconds = TimeInterval(msg.timestamp) / 1_000_000
        let sentAt = msg.timestamp > 0 ? Date(timeIntervalSince1970: seconds) : Date()
        let sender = resolveSenderName(for: msg)
        let replyID = (msg.hasReplyMessage && !msg.replyMessage.messageID.isEmpty)
            ? msg.replyMessage.messageID
            : nil

        return Message(
            id: MessageID(rawValue: msg.messageID),
            temporaryID: msg.tmpID.isEmpty ? nil : msg.tmpID,
            conversationID: ConversationID(rawValue: msg.conversationID),
            senderName: sender,
            participantID: msg.participantID,
            isOutgoing: isOutgoing,
            body: body,
            sentAt: sentAt,
            status: mapStatus(statusType),
            replyToMessageID: replyID,
            isTombstone: isTombstone,
            failureReason: statusType.sendFailureDescription,
            attachments: attachments,
            reactions: reactions,
            transport: mapTransport(msg.type)
        )
    }

    /// Maps the phone's message `type`: 1 SMS, 2 downloaded MMS, 3 undownloaded MMS, 4 RCS.
    static func mapTransport(_ type: Int64) -> MessageTransport? {
        switch type {
        case 1:
            return .sms
        case 2, 3:
            return .mms
        case 4:
            return .rcs
        default:
            return nil
        }
    }

    public static func mapTyping(_ typing: Events_TypingData) -> TypingEvent {
        let typing = GMIDNormalization.normalized(typing)
        return TypingEvent(
            conversationID: ConversationID(rawValue: typing.conversationID),
            participantNumber: typing.user.number,
            isTyping: typing.type == .startedTyping
        )
    }

    public static func mapSettings(_ settings: Settings_Settings) -> [SIMInfo] {
        settings.simcards.compactMap { card in
            guard card.hasSimdata else { return nil }
            let data = card.simdata
            guard data.hasSimpayload else { return nil }
            let formatted = !data.formattedPhoneNumber.isEmpty
                ? data.formattedPhoneNumber
                : data.internationalPhoneNumber
            return SIMInfo(
                simNumber: data.simpayload.simnumber,
                carrierName: data.carrierName,
                formattedNumber: formatted,
                isDefault: data.bool1,
                colorHex: data.colorHex.isEmpty ? nil : data.colorHex
            )
        }
    }

    public static func mapContact(_ contact: Conversations_Contact) -> Contact {
        let rawNumber = contact.number.number
        let formatted = contact.number.hasFormattedNumber ? contact.number.formattedNumber : nil
        let displayName = contact.name.isEmpty ? (formatted ?? rawNumber) : contact.name
        return Contact(
            id: contact.contactID.isEmpty ? contact.participantID : contact.contactID,
            participantID: contact.participantID,
            name: displayName,
            phoneNumber: rawNumber,
            formattedNumber: formatted,
            avatarHexColor: contact.avatarHexColor.isEmpty ? nil : contact.avatarHexColor
        )
    }

    private static func extractBody(from msg: Conversations_Message) -> String {
        let textParts = msg.messageInfo.compactMap { info -> String? in
            guard case .messageContent(let content) = info.data else { return nil }
            return content.content.isEmpty ? nil : content.content
        }
        return textParts.joined(separator: "\n")
    }

    private static func resolveSenderName(for msg: Conversations_Message) -> String {
        if msg.hasSenderParticipant {
            let mapped = mapParticipant(msg.senderParticipant)
            if !mapped.name.isEmpty {
                return mapped.name
            }
            if !mapped.formattedNumber.isEmpty {
                return mapped.formattedNumber
            }
        }
        return msg.participantID
    }

    private static func mapStatus(_ status: Conversations_MessageStatusType) -> MessageStatus {
        switch status {
        case .outgoingSending, .outgoingResending, .outgoingYetToSend,
             .outgoingSendAfterProcessing, .outgoingValidating, .outgoingAwaitingRetry:
            return .sending
        case .outgoingComplete, .outgoingNotDeliveredYet:
            return .sent
        case .outgoingDisplayed:
            return .read
        case .outgoingFailedGeneric, .outgoingFailedEmergencyNumber, .outgoingCanceled,
             .outgoingFailedTooLarge, .outgoingFailedRecipientLostRcs,
             .outgoingFailedNoRetryNoFallback, .outgoingFailedRecipientDidNotDecrypt,
             .outgoingFailedRecipientLostEncryption,
             .outgoingFailedRecipientDidNotDecryptNoMoreRetry,
             .outgoingFailedRecipientNegativeDelivery, .outgoingRestricted,
             .outgoingFailedToEncrypt,
             .messageStatusOutgoingFailedEmergencyProtocolDeterminationMessage:
            return .failed
        default:
            return .delivered
        }
    }
}

private extension LibGMEventMapper {
    static func extractAttachments(from msg: Conversations_Message) -> [Attachment] {
        msg.messageInfo.enumerated().compactMap { idx, info in
            guard case .mediaContent(let media) = info.data else { return nil }
            let actionID = (info.hasActionMessageID && !info.actionMessageID.isEmpty)
                ? info.actionMessageID
                : nil
            let attID = !media.mediaID.isEmpty
                ? media.mediaID
                : (!media.thumbnailMediaID.isEmpty ? media.thumbnailMediaID : "\(msg.messageID)-\(idx)")
            let kind = mediaKind(for: media.format, mimeType: media.mimeType)
            let name = media.mediaName.isEmpty ? "attachment" : media.mediaName
            let mime = media.mimeType.isEmpty ? "application/octet-stream" : media.mimeType

            return Attachment(
                id: attID,
                actionMessageID: actionID,
                kind: kind,
                fileName: name,
                mimeType: mime,
                byteSize: media.size > 0 ? media.size : nil,
                width: media.hasDimensions && media.dimensions.width > 0 ? Int(media.dimensions.width) : nil,
                height: media.hasDimensions && media.dimensions.height > 0 ? Int(media.dimensions.height) : nil,
                source: mapMediaSource(media.incomingSource),
                thumbnailSource: mapThumbnailSource(from: media)
            )
        }
    }

    static func mapMediaSource(_ incoming: GMIncomingMediaSource) -> MediaLoadSource {
        switch incoming {
        case .inline(let data):
            return .inline(data)
        case .full(let mediaID, let key):
            return .remote(mediaID: mediaID, decryptionKey: key, needsFullSizeRequest: false)
        case .thumbnail(let mediaID, let key, let needsFullSize):
            return .remote(mediaID: mediaID, decryptionKey: key, needsFullSizeRequest: needsFullSize)
        case .unavailable:
            return .unavailable
        }
    }

    static func mapThumbnailSource(from media: Conversations_MediaContent) -> MediaLoadSource? {
        guard !media.thumbnailMediaID.isEmpty, !media.thumbnailDecryptionKey.isEmpty else {
            return nil
        }
        return .remote(
            mediaID: media.thumbnailMediaID,
            decryptionKey: media.thumbnailDecryptionKey,
            needsFullSizeRequest: false
        )
    }

    static func mediaKind(for format: Conversations_MediaFormats, mimeType: String) -> MediaKind {
        let lowerMime = mimeType.lowercased()
        if lowerMime.hasPrefix("image/") { return .image }
        if lowerMime.hasPrefix("video/") { return .video }
        if lowerMime.hasPrefix("audio/") { return .audio }
        if lowerMime == "application/pdf" || lowerMime.hasPrefix("text/") { return .document }

        switch format {
        case .imageJpeg, .imageJpg, .imagePng, .imageGif, .imageXMsBmp, .imageUnspecified:
            return .image
        case .videoMp4, .video3Gpp, .videoWebm, .videoUnspecified:
            return .video
        case .audioAac, .audioAmr, .audioMp3, .audioMpeg, .audioOgg, .audioMp4, .audioUnspecified:
            return .audio
        case .appPdf, .appTxt, .textVcard:
            return .document
        default:
            return .other
        }
    }

    static func extractReactions(from msg: Conversations_Message) -> [MessageReaction] {
        msg.reactions.compactMap { entry -> MessageReaction? in
            let emoji = emojiString(from: entry.data)
            guard !emoji.isEmpty, !entry.participantIds.isEmpty else { return nil }
            return MessageReaction(emoji: emoji, participantIDs: entry.participantIds)
        }
    }

    private static let emojiByType: [Conversations_EmojiType: String] = [
        .like: "👍",
        .love: "❤️",
        .redHeart: "❤️",
        .laugh: "😂",
        .surprised: "😮",
        .sad: "😢",
        .angry: "😡",
        .poutingFace: "😡",
        .dislike: "👎",
        .questioning: "🤔",
        .cryingFace: "😭",
    ]

    static func emojiString(from data: Conversations_ReactionData) -> String {
        if !data.unicode.isEmpty {
            return data.unicode
        }
        return emojiByType[data.type] ?? ""
    }
}
