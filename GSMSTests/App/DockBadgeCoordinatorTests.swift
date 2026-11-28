import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct DockBadgeCoordinatorTests {
    private static func makeConversation(
        id: String,
        title: String,
        unread: Int,
        lastMessageAt: TimeInterval,
        isMuted: Bool = false,
        isArchived: Bool = false
    ) -> Conversation {
        Conversation(
            id: ConversationID(rawValue: id),
            title: title,
            snippet: "Latest",
            lastMessageAt: Date(timeIntervalSince1970: lastMessageAt),
            unreadCount: unread,
            isMuted: isMuted,
            isArchived: isArchived,
            isRCS: true,
            isGroup: false
        )
    }

    @Test func badgeLabelFormatsZeroNormalAndOverflowCounts() {
        #expect(DockBadgeCoordinator.badgeLabel(for: 0) == nil)
        #expect(DockBadgeCoordinator.badgeLabel(for: -2) == nil)
        #expect(DockBadgeCoordinator.badgeLabel(for: 3) == "3")
        #expect(DockBadgeCoordinator.badgeLabel(for: 99) == "99")
        #expect(DockBadgeCoordinator.badgeLabel(for: 150) == "99+")
    }

    @Test func buildDockMenuModelExcludesMutedArchivedOrdersRecentAndCapsAtFive() {
        let conversations = [
            Self.makeConversation(
                id: "arch",
                title: "Archived Unread",
                unread: 4,
                lastMessageAt: 900,
                isArchived: true
            ),
            Self.makeConversation(id: "muted", title: "Muted Unread", unread: 2, lastMessageAt: 800, isMuted: true),
            Self.makeConversation(id: "read", title: "Read Thread", unread: 0, lastMessageAt: 700),
            Self.makeConversation(id: "u1", title: "One\nLine", unread: 1, lastMessageAt: 100),
            Self.makeConversation(id: "u2", title: "Two", unread: 2, lastMessageAt: 200),
            Self.makeConversation(id: "u3", title: "Three", unread: 1, lastMessageAt: 300),
            Self.makeConversation(id: "u4", title: "Four", unread: 3, lastMessageAt: 400),
            Self.makeConversation(id: "u5", title: "Five", unread: 1, lastMessageAt: 500),
            Self.makeConversation(id: "u6", title: "Six", unread: 5, lastMessageAt: 600),
        ]

        let items = DockBadgeCoordinator.buildDockMenuModel(from: conversations)
        #expect(items.count == 5)
        #expect(items.map(\.id.rawValue) == ["u6", "u5", "u4", "u3", "u2"])
        #expect(items.first?.unreadCount == 5)

        let overlayItems = DockBadgeCoordinator.buildDockMenuModel(
            from: [Self.makeConversation(id: "u1", title: "One\nLine", unread: 0, lastMessageAt: 100)],
            unreadOverlayIDs: [ConversationID(rawValue: "u1")]
        )
        #expect(overlayItems.count == 1)
        #expect(overlayItems.first?.title == "One Line")
        #expect(overlayItems.first?.unreadCount == 1)
    }

    @Test @MainActor func startNewConversationSelectsCreatedThreadWithoutContactsAccess() async {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, contactsResolver: nil)
        await store.start()

        let created = await store.startNewConversation(
            numbers: ["+1 (555) 867-5309"],
            rcsGroupName: nil,
            createRCSGroup: false
        )

        #expect(created != nil)
        #expect(store.selectedConversationID == created?.id)
        #expect(store.conversationsModel.all.contains { $0.id == created?.id })
    }
}
