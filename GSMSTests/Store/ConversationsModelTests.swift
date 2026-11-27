import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ConversationsModelTests {
    private static func makeThread(
        id: String,
        title: String,
        time: TimeInterval,
        unread: Int,
        muted: Bool = false,
        archived: Bool = false,
        participants: [Participant] = []
    ) -> Conversation {
        Conversation(
            id: ConversationID(rawValue: id),
            title: title,
            snippet: "Latest",
            lastMessageAt: Date(timeIntervalSince1970: time),
            unreadCount: unread,
            isMuted: muted,
            isArchived: archived,
            isRCS: true,
            isGroup: !participants.isEmpty,
            participants: participants
        )
    }

    @Test @MainActor func pinsSortFirstAndLocalUnreadUpdatesBadgeCount() {
        let model = ConversationsModel()
        let alex = Participant(
            id: ParticipantID(rawValue: "p-1"),
            name: "Alex Rivera",
            formattedNumber: "+1 555-111-2222",
            normalizedNumber: "+15551112222",
            isMe: false,
            isVisible: true
        )
        let c1 = Self.makeThread(id: "c-1", title: "Alex Rivera", time: 100, unread: 0, participants: [alex])
        let c2 = Self.makeThread(id: "c-2", title: "Bank Alert", time: 200, unread: 1)
        let c3 = Self.makeThread(id: "c-3", title: "Muted Thread", time: 300, unread: 2, muted: true)
        let archived = Self.makeThread(id: "c-4", title: "Old Thread", time: 400, unread: 1, archived: true)

        model.merge([c1, c2, c3, archived])
        model.setPinned(true, for: c1.id)
        model.setLocalUnread(true, for: c1.id)

        #expect(model.filtered.map(\.id) == [c1.id, c3.id, c2.id])
        #expect(model.isEffectiveUnread(c1))
        #expect(model.totalUnreadCount == 2)

        model.searchQuery = "5551112222"
        #expect(model.filtered.map(\.id) == [c1.id])

        model.searchQuery = ""
        model.selectedFolder = .archived
        #expect(model.filtered.map(\.id) == [archived.id])
    }
}
