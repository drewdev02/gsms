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

    @Test func avatarInitialsExtractLettersAndPhoneFallback() {
        #expect(AvatarInitials.initials(for: "Alex Rivera") == "AR")
        #expect(AvatarInitials.initials(for: "Maya") == "M")
        #expect(AvatarInitials.initials(for: "+1 (555) 123-4567") == "#")
        #expect(AvatarInitials.color(fromHex: "#2563EB") != nil)
        #expect(AvatarInitials.color(fromHex: "invalid") == nil)
    }

    @Test @MainActor func storeRowActionsTogglePinUnreadMuteAndArchive() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)
        let demo1 = ConversationID(rawValue: "demo-1")

        await store.start()
        try await Task.sleep(for: .milliseconds(25))

        store.togglePin(for: demo1)
        #expect(store.conversationsModel.isPinned(demo1))

        await store.toggleMute(for: demo1)
        #expect(store.conversationsModel.all.first { $0.id == demo1 }?.isMuted == true)

        await store.toggleLocalUnread(for: demo1)
        #expect(store.conversationsModel.all.first { $0.id == demo1 }?.unreadCount == 0)

        await store.toggleArchive(for: demo1)
        #expect(store.conversationsModel.all.first { $0.id == demo1 }?.isArchived == true)
    }

    @Test @MainActor func mergeIgnoresAndPurgesEmptyConversationIDs() {
        let model = ConversationsModel()
        let empty = Self.makeThread(id: "", title: "Broken", time: 50, unread: 0)
        let first = Self.makeThread(id: "c-1", title: "Alice", time: 200, unread: 0)
        let second = Self.makeThread(id: "c-2", title: "Bob", time: 100, unread: 0)

        model.merge([empty, first, second])
        #expect(model.all.map(\.id) == [first.id, second.id])
    }

    @Test @MainActor func archivedConversationsAreFoundOnlyWhileSearching() {
        let model = ConversationsModel()
        let inbox = Self.makeThread(id: "c-1", title: "Dana Lee", time: 100, unread: 0)
        let archived = Self.makeThread(id: "c-2", title: "Dana Park", time: 200, unread: 0, archived: true)
        model.merge([inbox, archived])

        // Without a query the folder decides what is listed, so ⌘1–⌘9 keep their order.
        #expect(model.filtered.map(\.id) == [inbox.id])
        model.selectedFolder = .archived
        #expect(model.filtered.map(\.id) == [archived.id])

        model.selectedFolder = .inbox
        model.searchQuery = "dana"
        #expect(model.filtered.map(\.id) == [archived.id, inbox.id])

        model.searchQuery = "  "
        #expect(model.filtered.map(\.id) == [inbox.id])
    }
}
