import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct MessagePresentationTests {
    private static let sentAt = Date(timeIntervalSince1970: 1_767_225_120)

    private static func makeMessage(
        id: String = "m-1",
        temporaryID: String? = nil,
        senderName: String = "Ana",
        isOutgoing: Bool = false,
        body: String = "See you at 8",
        status: MessageStatus = .sent,
        transport: MessageTransport? = nil,
        failureReason: String? = nil,
        attachments: [GSMSDomain.Attachment] = [],
        reactions: [MessageReaction] = []
    ) -> Message {
        Message(
            id: MessageID(rawValue: id),
            temporaryID: temporaryID,
            conversationID: ConversationID(rawValue: "c-1"),
            senderName: senderName,
            participantID: "p-ana",
            isOutgoing: isOutgoing,
            body: body,
            sentAt: sentAt,
            status: status,
            failureReason: failureReason,
            attachments: attachments,
            reactions: reactions,
            transport: transport
        )
    }

    private static var time: String {
        sentAt.formatted(date: .omitted, time: .shortened)
    }

    @Test func sentTextComesFromTransport() {
        #expect(MessagePresentation.sentText(transport: .rcs) == "Sent (RCS)")
        #expect(MessagePresentation.sentText(transport: .sms) == "Sent (SMS)")
        #expect(MessagePresentation.sentText(transport: .mms) == "Sent (SMS)")
        #expect(MessagePresentation.sentText(transport: nil) == "Sent")
    }

    @Test func outgoingStatusTextCoversEveryStatus() {
        #expect(MessagePresentation.outgoingStatusText(for: Self.makeMessage(status: .sending)) == "Sending…")
        #expect(MessagePresentation.outgoingStatusText(for: Self.makeMessage(status: .delivered)) == "Delivered")
        #expect(MessagePresentation.outgoingStatusText(for: Self.makeMessage(status: .read)) == "Read")
        #expect(MessagePresentation.outgoingStatusText(for: Self.makeMessage(status: .failed)) == "Not delivered")
        #expect(
            MessagePresentation.outgoingStatusText(
                for: Self.makeMessage(status: .failed, failureReason: "No signal")
            ) == "No signal"
        )
    }

    @Test func bubbleColourUsesTransportAndFallsBackToConversationOnlyWhenUnknown() {
        #expect(MessagePresentation.usesRCSColor(transport: .rcs, conversationIsRCS: false))
        #expect(!MessagePresentation.usesRCSColor(transport: .sms, conversationIsRCS: true))
        #expect(!MessagePresentation.usesRCSColor(transport: .mms, conversationIsRCS: true))
        #expect(MessagePresentation.usesRCSColor(transport: nil, conversationIsRCS: true))
        #expect(!MessagePresentation.usesRCSColor(transport: nil, conversationIsRCS: false))
    }

    @Test func localOnlyMessagesAreUnsentOrPlaceholders() {
        #expect(MessagePresentation.isLocalOnly(Self.makeMessage(status: .sending)))
        #expect(MessagePresentation.isLocalOnly(Self.makeMessage(status: .failed)))
        #expect(MessagePresentation.isLocalOnly(Self.makeMessage(id: "tmp-1", temporaryID: "tmp-1")))
        #expect(!MessagePresentation.isLocalOnly(Self.makeMessage(temporaryID: "tmp-9")))
        #expect(!MessagePresentation.isLocalOnly(Self.makeMessage(status: .delivered)))
    }

    @Test func deleteDetailSaysWhereTheMessageLives() {
        let synced = MessagePresentation.deleteConfirmationDetail(for: Self.makeMessage(isOutgoing: true))
        #expect(synced.contains("Android phone"))
        #expect(synced.contains("keep their copy"))

        let local = MessagePresentation.deleteConfirmationDetail(
            for: Self.makeMessage(isOutgoing: true, status: .failed)
        )
        #expect(local.contains("only exists on this Mac"))
    }

    @Test func incomingBubbleLabelNamesSenderContentAndTime() {
        #expect(MessagePresentation.bubbleLabel(for: Self.makeMessage(), myParticipantID: "me")
            == "Ana: See you at 8, \(Self.time)")
    }

    @Test func outgoingBubbleLabelIncludesStatus() {
        let message = Self.makeMessage(
            senderName: "Me",
            isOutgoing: true,
            body: "OK",
            status: .delivered
        )
        #expect(MessagePresentation.bubbleLabel(for: message, myParticipantID: "me")
            == "You: OK, \(Self.time), Delivered")
    }

    @Test func bubbleLabelDescribesAttachmentsAndReactions() {
        let photo = GSMSDomain.Attachment(
            id: "a1",
            kind: .image,
            fileName: "x.jpg",
            mimeType: "image/jpeg",
            source: .unavailable
        )
        let message = Self.makeMessage(
            body: "",
            attachments: [photo],
            reactions: [
                MessageReaction(emoji: "👍", participantIDs: ["me", "p-ana"]),
                MessageReaction(emoji: "❤️", participantIDs: ["p-ana"]),
            ]
        )
        #expect(MessagePresentation.bubbleLabel(for: message, myParticipantID: "me")
            == "Ana: Photo, \(Self.time). Reactions: 👍 2 (you reacted), ❤️")
    }

    @Test func reactionLabelReadsEmojiCountAndOwnReaction() {
        let mine = MessageReaction(emoji: "👍", participantIDs: ["me", "p-ana"])
        #expect(MessagePresentation.reactionLabel(for: mine, myParticipantID: "me")
            == "👍, 2 reactions, you reacted")

        let theirs = MessageReaction(emoji: "❤️", participantIDs: ["p-ana"])
        #expect(MessagePresentation.reactionLabel(for: theirs, myParticipantID: "me") == "❤️, 1 reaction")
    }

    @Test func attachmentLabelsNameKindAndSender() {
        #expect(MessagePresentation.attachmentLabel(kind: .image, senderName: "Ana", isOutgoing: false)
            == "Photo from Ana")
        #expect(MessagePresentation.attachmentLabel(kind: .image, senderName: "Me", isOutgoing: true)
            == "Photo you sent")
        #expect(MessagePresentation.loadFailureText(for: .image) == "Couldn't load photo")
        #expect(MessagePresentation.loadFailureText(for: .audio) == "Couldn't load audio message")
    }

    @Test func pickedEmojiKeepsOnlyTheEmoji() {
        #expect(MessagePresentation.pickedEmoji(from: "😀") == "😀")
        #expect(MessagePresentation.pickedEmoji(from: "  👍 ") == "👍")
        #expect(MessagePresentation.pickedEmoji(from: "❤️") == "❤️")
        #expect(MessagePresentation.pickedEmoji(from: "🇺🇸") == "🇺🇸")
        #expect(MessagePresentation.pickedEmoji(from: "1") == nil)
        #expect(MessagePresentation.pickedEmoji(from: "abc") == nil)
        #expect(MessagePresentation.pickedEmoji(from: "") == nil)
    }
}
