import Foundation
import GSMSDomain
import Testing
@testable import GSMS

private let alexID = ConversationID(rawValue: "c-1")
private let cafeID = ConversationID(rawValue: "c-2")

private func makeConversation(_ id: ConversationID, title: String, archived: Bool = false) -> Conversation {
    Conversation(
        id: id,
        title: title,
        snippet: "",
        lastMessageAt: Date(timeIntervalSince1970: 0),
        unreadCount: 0,
        isMuted: false,
        isArchived: archived,
        isRCS: true,
        isGroup: false
    )
}

private func makeMessage(
    _ id: String,
    in conversationID: ConversationID,
    body: String,
    at time: TimeInterval,
    tombstone: Bool = false
) -> Message {
    Message(
        id: MessageID(rawValue: id),
        conversationID: conversationID,
        senderName: "Alex",
        isOutgoing: false,
        body: body,
        sentAt: Date(timeIntervalSince1970: time),
        status: .delivered,
        isTombstone: tombstone
    )
}

private let testConversations = [
    makeConversation(alexID, title: "Alex Rivera"),
    makeConversation(cafeID, title: "Café Club", archived: true),
]

struct MessageSearchTests {
    @Test func matchesIgnoreCaseAndAccents() {
        let messages = [
            alexID: [makeMessage("m-1", in: alexID, body: "Lunch at the CAFÉ?", at: 10)],
            cafeID: [makeMessage("m-2", in: cafeID, body: "cafe tomorrow", at: 20)],
        ]

        let accentless = MessageSearch.hits(matching: "cafe", in: messages, conversations: testConversations)
        #expect(accentless.map(\.messageID.rawValue) == ["m-2", "m-1"])

        let accented = MessageSearch.hits(matching: "Café", in: messages, conversations: testConversations)
        #expect(accented.map(\.messageID.rawValue) == ["m-2", "m-1"])
    }

    @Test func hitsAreNewestFirstAndLimited() {
        let messages = [
            alexID: [
                makeMessage("m-1", in: alexID, body: "pizza", at: 10),
                makeMessage("m-2", in: alexID, body: "pizza later", at: 30),
                makeMessage("m-3", in: alexID, body: "no match", at: 40),
            ],
            cafeID: [
                makeMessage("m-4", in: cafeID, body: "pizza again", at: 20),
            ],
        ]

        let all = MessageSearch.hits(matching: "pizza", in: messages, conversations: testConversations)
        #expect(all.map(\.messageID.rawValue) == ["m-2", "m-4", "m-1"])
        #expect(all.map(\.conversationTitle) == ["Alex Rivera", "Café Club", "Alex Rivera"])
        #expect(all.map(\.conversationID) == [alexID, cafeID, alexID])

        let limited = MessageSearch.hits(
            matching: "pizza",
            in: messages,
            conversations: testConversations,
            limit: 2
        )
        #expect(limited.map(\.messageID.rawValue) == ["m-2", "m-4"])
    }

    @Test func skipsTombstonesEmptyBodiesAndUnknownConversations() {
        let orphanID = ConversationID(rawValue: "gone")
        let messages = [
            alexID: [
                makeMessage("m-1", in: alexID, body: "hello", at: 10, tombstone: true),
                makeMessage("m-2", in: alexID, body: "", at: 20),
                makeMessage("m-3", in: alexID, body: "hello there", at: 30),
            ],
            orphanID: [makeMessage("m-4", in: orphanID, body: "hello", at: 40)],
        ]

        let found = MessageSearch.hits(matching: "hello", in: messages, conversations: testConversations)
        #expect(found.map(\.messageID.rawValue) == ["m-3"])
    }

    @Test func blankQueryAndZeroLimitFindNothing() {
        let messages = [
            alexID: [makeMessage("m-1", in: alexID, body: "hello", at: 10)],
        ]
        let blank = MessageSearch.hits(matching: "   ", in: messages, conversations: testConversations)
        #expect(blank.isEmpty)

        let none = MessageSearch.hits(matching: "hello", in: messages, conversations: testConversations, limit: 0)
        #expect(none.isEmpty)
    }

    @Test func excerptShowsContextAndMarksCutText() {
        let body = String(repeating: "a", count: 60) + " needle " + String(repeating: "b", count: 60)
        let messages = [
            alexID: [makeMessage("m-1", in: alexID, body: body, at: 10)],
        ]

        let hit = MessageSearch.hits(matching: "needle", in: messages, conversations: testConversations).first
        #expect(hit?.excerpt.hasPrefix("…") == true)
        #expect(hit?.excerpt.hasSuffix("…") == true)
        #expect(hit?.excerpt.contains("needle") == true)

        let multiline = makeMessage("m-2", in: alexID, body: "a\nneedle\n b", at: 10)
        let short = MessageSearch.hits(
            matching: "needle",
            in: [alexID: [multiline]],
            conversations: testConversations
        ).first
        #expect(short?.excerpt == "a needle b")
    }
}
