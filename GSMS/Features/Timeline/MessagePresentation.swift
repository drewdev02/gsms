import Foundation
import GSMSDomain

/// Wording and colour choices for messages, kept free of views so they can be tested.
enum MessagePresentation {
    /// Status shown under an outgoing message. The text comes from the message's own transport.
    static func outgoingStatusText(for message: Message) -> String {
        switch message.status {
        case .sending:
            return "Sending…"
        case .sent:
            return sentText(transport: message.transport)
        case .delivered:
            return "Delivered"
        case .read:
            return "Read"
        case .failed:
            return message.failureReason ?? "Not delivered"
        }
    }

    /// Short verb for a command, used as the VoiceOver action name.
    static func commandTitle(_ command: MessageCommand) -> String {
        switch command {
        case .reply:
            return "Reply"
        case .react:
            return "React"
        case .forward:
            return "Forward"
        case .copy:
            return "Copy"
        case .retry:
            return "Retry"
        case .delete:
            return "Delete"
        }
    }

    static func sentText(transport: MessageTransport?) -> String {
        switch transport {
        case .rcs:
            return "Sent (RCS)"
        case .sms, .mms:
            return "Sent (SMS)"
        case nil:
            return "Sent"
        }
    }

    /// Whether the bubble uses the RCS colour. The conversation type is used only when the transport is unknown.
    static func usesRCSColor(transport: MessageTransport?, conversationIsRCS: Bool) -> Bool {
        guard let transport else { return conversationIsRCS }
        return transport == .rcs
    }

    /// Mirrors the store's rule: a message that exists only on this Mac, never confirmed by the phone.
    static func isLocalOnly(_ message: Message) -> Bool {
        message.status == .sending
            || message.status == .failed
            || message.temporaryID == message.id.rawValue
    }

    static func deleteConfirmationDetail(for message: Message) -> String {
        if isLocalOnly(message) {
            return "This message only exists on this Mac, so deleting it removes it here."
        }
        return "It is also deleted from your Android phone. Other people in the conversation keep their copy."
    }

    static func attachmentKindName(_ kind: MediaKind) -> String {
        switch kind {
        case .image:
            return "Photo"
        case .video:
            return "Video"
        case .audio:
            return "Audio message"
        case .document:
            return "File"
        case .other:
            return "Attachment"
        }
    }

    static func attachmentLabel(kind: MediaKind, senderName: String, isOutgoing: Bool) -> String {
        let name = attachmentKindName(kind)
        return isOutgoing ? "\(name) you sent" : "\(name) from \(senderName)"
    }

    static func loadFailureText(for kind: MediaKind) -> String {
        "Couldn't load \(attachmentKindName(kind).lowercased())"
    }

    /// For VoiceOver: "Ana: See you at 8, 7:32 PM", or "You: OK, 7:33 PM, Delivered", plus any reactions.
    static func bubbleLabel(for message: Message, myParticipantID: String) -> String {
        let sender = message.isOutgoing ? "You" : message.senderName
        var parts: [String] = [contentSummary(for: message)]
        parts.append(message.sentAt.formatted(date: .omitted, time: .shortened))
        if message.isOutgoing, !message.isTombstone {
            parts.append(outgoingStatusText(for: message))
        }
        var label = "\(sender): \(parts.joined(separator: ", "))"
        let reactions = reactionSummary(for: message.reactions, myParticipantID: myParticipantID)
        if !reactions.isEmpty {
            label += ". \(reactions)"
        }
        return label
    }

    static func reactionLabel(for reaction: MessageReaction, myParticipantID: String) -> String {
        let count = reaction.count
        var label = "\(reaction.emoji), \(count) \(count == 1 ? "reaction" : "reactions")"
        if reaction.includes(participantID: myParticipantID) {
            label += ", you reacted"
        }
        return label
    }

    /// The first emoji in `text`, ignoring whitespace. Digits and letters are not emoji.
    static func pickedEmoji(from text: String) -> String? {
        guard let first = text.first(where: { !$0.isWhitespace }),
              let scalar = first.unicodeScalars.first
        else {
            return nil
        }
        let isEmoji = scalar.properties.isEmojiPresentation
            || (first.unicodeScalars.count > 1 && scalar.properties.isEmoji)
        return isEmoji ? String(first) : nil
    }

    private static func contentSummary(for message: Message) -> String {
        if message.isTombstone {
            return "Message removed"
        }
        var parts: [String] = []
        let body = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            parts.append(body)
        }
        parts += message.attachments.map { attachmentKindName($0.kind) }
        return parts.isEmpty ? "Empty message" : parts.joined(separator: ", ")
    }

    private static func reactionSummary(for reactions: [MessageReaction], myParticipantID: String) -> String {
        guard !reactions.isEmpty else { return "" }
        let items = reactions.map { reaction -> String in
            var item = reaction.emoji
            if reaction.count > 1 {
                item += " \(reaction.count)"
            }
            if reaction.includes(participantID: myParticipantID) {
                item += " (you reacted)"
            }
            return item
        }
        return "Reactions: \(items.joined(separator: ", "))"
    }
}
