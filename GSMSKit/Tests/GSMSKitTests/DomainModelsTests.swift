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
}
