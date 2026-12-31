import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct QuickSwitcherTests {
    @Test func rankPrioritizesConversationTitlesAndDeduplicatesExistingThreads() {
        let aliceParticipant = Participant(
            id: ParticipantID(rawValue: "p-alice"),
            name: "Alice Johnson",
            formattedNumber: "+1 555-010-2000",
            normalizedNumber: "+15550102000",
            isMe: false,
            isVisible: true
        )
        let aliceConv = Conversation(
            id: ConversationID(rawValue: "c-alice"),
            title: "Alice Johnson",
            snippet: "See you soon",
            lastMessageAt: Date(timeIntervalSince1970: 200),
            unreadCount: 0,
            isMuted: false,
            isArchived: false,
            isRCS: true,
            isGroup: false,
            participants: [aliceParticipant]
        )
        let bobConv = Conversation(
            id: ConversationID(rawValue: "c-bob"),
            title: "Bob Smith",
            snippet: "Hey 555010",
            lastMessageAt: Date(timeIntervalSince1970: 300),
            unreadCount: 1,
            isMuted: false,
            isArchived: false,
            isRCS: true,
            isGroup: false
        )
        let aliceContact = Contact(id: "ct-alice", name: "Alice Johnson", phoneNumber: "555-010-2000")
        let charlieContact = Contact(id: "ct-charlie", name: "Charlie Vance", phoneNumber: "+15550102999")

        let numberResults = QuickSwitcherFilter.rank(
            conversations: [aliceConv, bobConv],
            contacts: [aliceContact, charlieContact],
            query: "5550102"
        )
        #expect(numberResults.contains(.conversation(aliceConv)))
        #expect(!numberResults.contains(.contact(aliceContact)))
        #expect(numberResults.contains(.contact(charlieContact)))

        let titleResults = QuickSwitcherFilter.rank(
            conversations: [bobConv, aliceConv],
            contacts: [aliceContact, charlieContact],
            query: "alice"
        )
        #expect(titleResults.first == .conversation(aliceConv))
    }

    @Test func timelineSearchMatchesBodyAndAttachmentFilenameChronologically() {
        let m1 = Message(
            id: MessageID(rawValue: "m1"),
            conversationID: ConversationID(rawValue: "c1"),
            senderName: "Alice",
            isOutgoing: false,
            body: "Quarterly INVOICE attached",
            sentAt: Date(timeIntervalSince1970: 10),
            status: .delivered
        )
        let m2 = Message(
            id: MessageID(rawValue: "m2"),
            conversationID: ConversationID(rawValue: "c1"),
            senderName: "Me",
            isOutgoing: true,
            body: "",
            sentAt: Date(timeIntervalSince1970: 20),
            status: .sent,
            attachments: [
                Attachment(
                    id: "a1",
                    kind: .document,
                    fileName: "May_Invoice_Final.pdf",
                    mimeType: "application/pdf",
                    source: .unavailable
                ),
            ]
        )
        let deleted = Message(
            id: MessageID(rawValue: "m3"),
            conversationID: ConversationID(rawValue: "c1"),
            senderName: "Alice",
            isOutgoing: false,
            body: "invoice removed",
            sentAt: Date(timeIntervalSince1970: 30),
            status: .delivered,
            isTombstone: true
        )

        let hits = TimelineSearch.matchingMessageIDs(in: [m1, m2, deleted], query: "invoice")
        #expect(hits == [m1.id, m2.id])
    }

    @Test func rowAccessibilityLabelCombinesNameUnreadCountAndLastMessage() {
        let unread = Conversation(
            id: ConversationID(rawValue: "c-ana"),
            title: "Ana García",
            snippet: "Nos vemos mañana",
            lastMessageAt: Date(timeIntervalSince1970: 100),
            unreadCount: 2,
            isMuted: false,
            isArchived: false,
            isRCS: false,
            isGroup: false
        )
        #expect(
            QuickSwitcherDestination.conversation(unread).accessibilityLabel
                == "Ana García, 2 unread, Nos vemos mañana"
        )

        let quietArchived = Conversation(
            id: ConversationID(rawValue: "c-bob"),
            title: "Bob Smith",
            snippet: "",
            lastMessageAt: Date(timeIntervalSince1970: 100),
            unreadCount: 0,
            isMuted: false,
            isArchived: true,
            isRCS: false,
            isGroup: false
        )
        #expect(
            QuickSwitcherDestination.conversation(quietArchived).accessibilityLabel
                == "Bob Smith, Archived"
        )

        let contact = Contact(id: "ct-charlie", name: "Charlie Vance", phoneNumber: "+15550102999")
        #expect(
            QuickSwitcherDestination.contact(contact).accessibilityLabel
                == "Charlie Vance, +15550102999, Start chat"
        )
    }
}
