import Foundation
import Testing
@testable import GSMSDomain

struct DomainModelsTests {
    @Test func draftAndSnapshotModelsRoundTripThroughJSON() throws {
        let convID = ConversationID(rawValue: "conv-1")
        let draft = Draft(
            conversationID: convID,
            text: "On my way",
            replyToMessageID: MessageID(rawValue: "msg-9"),
            selectedSIMNumber: 2,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let data = try JSONEncoder().encode(draft)
        let decoded = try JSONDecoder().decode(Draft.self, from: data)
        #expect(decoded == draft)
    }

    @Test func conversationAndMessageModelsPreserveExtendedFields() {
        let participant = Participant(
            id: ParticipantID(rawValue: "part-1"),
            name: "Alex Rivera",
            formattedNumber: "+1 (555) 123-4567",
            normalizedNumber: "+15551234567",
            isMe: false,
            isVisible: true,
            avatarHexColor: "#3B82F6",
            simNumber: 1
        )
        let conversation = Conversation(
            id: ConversationID(rawValue: "conv-1"),
            stableID: "dm:abc",
            title: "Alex Rivera",
            snippet: "Hello",
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            unreadCount: 1,
            isMuted: false,
            isArchived: true,
            isRCS: true,
            isGroup: false,
            avatarHexColor: "#3B82F6",
            defaultOutgoingParticipantID: "me-1",
            participants: [participant],
            simNumber: 1
        )
        let message = Message(
            id: MessageID(rawValue: "msg-1"),
            temporaryID: "tmp-1",
            conversationID: conversation.id,
            senderName: "Alex Rivera",
            participantID: "part-1",
            isOutgoing: true,
            body: "Hello back",
            sentAt: Date(timeIntervalSince1970: 1_700_000_005),
            status: .failed,
            replyToMessageID: "msg-0",
            isTombstone: false,
            failureReason: "Message is too large"
        )

        #expect(conversation.stableID == "dm:abc")
        #expect(conversation.isArchived)
        #expect(message.temporaryID == "tmp-1")
        #expect(message.failureReason == "Message is too large")
    }

    @Test func simContactAndSendRequestModelsStoreMetadata() {
        let sim = SIMInfo(
            simNumber: 1,
            carrierName: "T-Mobile",
            formattedNumber: "+1 555-123-4567",
            isDefault: true,
            colorHex: "#E20074"
        )
        let contact = Contact(
            id: "c-1",
            participantID: "part-1",
            name: "Alex Rivera",
            phoneNumber: "+15551234567",
            formattedNumber: "+1 (555) 123-4567",
            avatarHexColor: "#3B82F6"
        )
        let sendReq = SendMessageRequest(
            conversationID: ConversationID(rawValue: "conv-1"),
            text: "Hi",
            temporaryID: "tmp-9",
            participantID: "me-1",
            simNumber: 1,
            forceRCS: true,
            replyToMessageID: "msg-0"
        )

        #expect(sim.carrierName == "T-Mobile")
        #expect(contact.participantID == "part-1")
        #expect(sendReq.forceRCS)
        #expect(sendReq.replyToMessageID == "msg-0")
    }

    @Test func normalizesPhoneNumbersConsistentlyAcrossFormatting() {
        #expect(PhoneNormalization.normalize("+1 (555) 123-4567") == "+15551234567")
        #expect(PhoneNormalization.normalize("555-123-4567") == "5551234567")
        #expect(PhoneNormalization.normalize("Alice@Example.COM") == "alice@example.com")
        #expect(PhoneNormalization.matchingKey("+1 (555) 123-4567") == "15551234567")
        #expect(PhoneNormalization.matchingKey("555-123-4567") == "5551234567")
        #expect(PhoneNormalization.hasEquivalentDigits("+1 (555) 123-4567", "555-123-4567"))
        #expect(!PhoneNormalization.hasEquivalentDigits("+15551234567", "+15559990000"))
    }

    @Test func attachmentAndReactionModelsPreserveMediaAndReactions() throws {
        let key = Data(repeating: 0xAB, count: 32)
        let attachment = Attachment(
            id: "att-1",
            actionMessageID: "act-1",
            kind: .image,
            fileName: "photo.jpg",
            mimeType: "image/jpeg",
            byteSize: 2048,
            width: 1200,
            height: 800,
            source: .remote(mediaID: "media-9", decryptionKey: key, needsFullSizeRequest: false),
            thumbnailSource: .remote(mediaID: "thumb-9", decryptionKey: key, needsFullSizeRequest: true)
        )
        let reaction = MessageReaction(emoji: "❤️", participantIDs: ["me-1", "p-alex"])
        let outgoing = OutgoingAttachment(
            fileName: "voice.m4a",
            mimeType: "audio/mp4",
            data: Data([0x01, 0x02]),
            kind: .audio
        )
        let message = Message(
            id: MessageID(rawValue: "m-media"),
            conversationID: ConversationID(rawValue: "c-1"),
            senderName: "Alex",
            isOutgoing: false,
            body: "",
            sentAt: Date(timeIntervalSince1970: 1_700_000_000),
            status: .delivered,
            attachments: [attachment],
            reactions: [reaction]
        )
        let req = SendMessageRequest(
            conversationID: ConversationID(rawValue: "c-1"),
            text: "",
            temporaryID: "tmp-att",
            attachments: [outgoing]
        )

        #expect(attachment.preferredExtension == "jpg")
        #expect(reaction.count == 2)
        #expect(reaction.includes(participantID: "me-1"))
        #expect(message.attachments.count == 1)
        #expect(message.reactions.first?.emoji == "❤️")
        #expect(req.attachments.first?.kind == .audio)

        let data = try JSONEncoder().encode(message)
        let decoded = try JSONDecoder().decode(Message.self, from: data)
        #expect(decoded == message)
    }
}
