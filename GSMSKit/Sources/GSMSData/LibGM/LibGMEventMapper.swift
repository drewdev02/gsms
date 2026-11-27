import Foundation
import GSMSDomain
import LibGM

public enum LibGMEventMapper {
    public static func map(_ event: GMEvent, deviceIndex: Int, sessionID: String) -> ChatEvent? {
        if let pairingEvent = mapPairingEvent(event, deviceIndex: deviceIndex) {
            return pairingEvent
        }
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
        case .conversation(let conversation):
            return .conversation(mapConversation(conversation))
        case .message(let message, let isOld):
            return .message(mapMessage(message), isOld: isOld)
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
        let title = conv.name.isEmpty ? conv.conversationID : conv.name
        let seconds = TimeInterval(conv.lastMessageTimestamp) / 1_000_000
        let lastDate = conv.lastMessageTimestamp > 0 ? Date(timeIntervalSince1970: seconds) : Date.distantPast
        return Conversation(
            id: ConversationID(rawValue: conv.conversationID),
            title: title,
            snippet: conv.latestMessage.displayContent,
            lastMessageAt: lastDate,
            unreadCount: conv.unread ? 1 : 0,
            isMuted: false,
            isRCS: conv.type == .rcs,
            isGroup: conv.isGroupChat
        )
    }

    public static func mapMessage(_ msg: Conversations_Message) -> Message {
        let body = msg.messageInfo.compactMap { info -> String? in
            guard case .messageContent(let content) = info.data else { return nil }
            return content.content.isEmpty ? nil : content.content
        }.joined(separator: "\n")

        let statusType = msg.messageStatus.status
        let raw = statusType.rawValue
        let isOutgoing = raw >= 1 && raw < 100
        let seconds = TimeInterval(msg.timestamp) / 1_000_000
        let sentAt = msg.timestamp > 0 ? Date(timeIntervalSince1970: seconds) : Date()

        return Message(
            id: MessageID(rawValue: msg.messageID),
            conversationID: ConversationID(rawValue: msg.conversationID),
            senderName: msg.participantID,
            isOutgoing: isOutgoing,
            body: body,
            sentAt: sentAt,
            status: mapStatus(statusType)
        )
    }

    private static func mapStatus(_ status: Conversations_MessageStatusType) -> MessageStatus {
        switch status {
        case .outgoingSending, .outgoingResending, .outgoingYetToSend,
             .outgoingSendAfterProcessing, .outgoingValidating:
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
