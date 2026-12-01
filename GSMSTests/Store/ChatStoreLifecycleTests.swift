import Foundation
import GSMSData
import GSMSDomain
import Testing

@testable import GSMS

@MainActor
private final class SlowRenewBrowser: SignInBrowser, SessionRenewing {
    var presented = false

    func start() async throws { presented = true }
    func close() { presented = false }
    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] { [] }
    func forget() async { close() }

    func renewGoogleCookies(timeout: Duration) async throws -> [SessionCookie] {
        try await Task.sleep(for: .milliseconds(120))
        throw SignInBrowserError.notAuthenticated
    }
}

struct ChatStoreLifecycleTests {
    @Test @MainActor func backgroundFocusAllowsNotificationAndForegroundFocusAutoMarksRead() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        var notifiedIDs: [MessageID] = []
        let store = ChatStore(
            backend: backend,
            browser: SlowRenewBrowser(),
            onIncomingNotification: { msg in notifiedIDs.append(msg.id) }
        )

        await store.start()
        await store.selectConversation(ConversationID(rawValue: "demo-1"))
        store.windowVisibilityChanged(true)
        store.appFocusChanged(false)
        try await Task.sleep(for: .milliseconds(25))

        let bgMsg = Message(
            id: MessageID(rawValue: "bg-1"),
            conversationID: ConversationID(rawValue: "demo-1"),
            senderName: "Alex Rivera",
            isOutgoing: false,
            body: "Background ping",
            sentAt: Date(),
            status: .delivered
        )
        await backend.emit(.message(bgMsg, isOld: false))
        try await Task.sleep(for: .milliseconds(30))
        #expect(notifiedIDs == [bgMsg.id])

        store.appFocusChanged(true)
        let fgMsg = Message(
            id: MessageID(rawValue: "fg-1"),
            conversationID: ConversationID(rawValue: "demo-1"),
            senderName: "Alex Rivera",
            isOutgoing: false,
            body: "Foreground active",
            sentAt: Date().addingTimeInterval(1),
            status: .delivered
        )
        await backend.emit(.message(fgMsg, isOld: false))
        try await Task.sleep(for: .milliseconds(35))

        #expect(notifiedIDs == [bgMsg.id])
        let marked = await backend.markedReadIDs
        #expect(marked.contains { $0.0 == ConversationID(rawValue: "demo-1") && $0.1 == fgMsg.id })
    }

    @Test @MainActor func markReadUsesConversationLatestMessageIDWhenTimelineEmpty() async {
        let backend = FakeBackend(initiallyPaired: true)
        let convID = ConversationID(rawValue: "unread-unopened")
        let conv = Conversation(
            id: convID,
            title: "Unopened",
            snippet: "Latest",
            lastMessageAt: Date(),
            unreadCount: 1,
            isMuted: false,
            isRCS: false,
            isGroup: false,
            latestMessageID: MessageID(rawValue: "srv-latest-77")
        )
        await backend.emit(.conversation(conv))
        let store = ChatStore(backend: backend, browser: SlowRenewBrowser())
        await store.start()
        store.conversationsModel.merge([conv])

        await store.markConversationReadIfNeeded(convID)
        let marked = await backend.markedReadIDs
        #expect(marked.contains { $0.0 == convID && $0.1 == MessageID(rawValue: "srv-latest-77") })
    }

    @Test @MainActor func signOutCancelsPendingSilentRenewalWithoutClosingBrowserOrMarkingExpired() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let browser = SlowRenewBrowser()
        let store = ChatStore(backend: backend, browser: browser)

        await store.start()
        try await Task.sleep(for: .milliseconds(25))

        await backend.emit(.health(.sessionExpired))
        try await Task.sleep(for: .milliseconds(20))

        await store.signOut()
        try await browser.start()
        #expect(browser.presented)

        try await Task.sleep(for: .milliseconds(160))
        #expect(browser.presented)
        #expect(store.connectionHealth == .disconnected)
    }

    @Test @MainActor func offlineStartRunsFullInitialSyncAndContactsOnReconnect() async {
        let backend = FakeBackend(initiallyPaired: true)
        await backend.setNextConnectError(PairingFailure.transport("Offline"))
        let store = ChatStore(backend: backend, browser: SlowRenewBrowser())

        await store.start()
        #expect(store.conversationsModel.all.isEmpty)

        await store.reconnect()
        #expect(!store.conversationsModel.all.isEmpty)
        #expect(!store.contacts.isEmpty)
        #expect(!store.connectionModel.simCards.isEmpty)
        let connects = await backend.connectCallCount
        #expect(connects == 1)
    }

    @Test @MainActor func connectAndLoadStillListsConversationsWhenPreSeededAndConnected() async throws {
        let backend = FakeBackend(initiallyPaired: false)
        let pushedConv = Conversation(
            id: ConversationID(rawValue: "pushed-1"),
            title: "Pushed Only",
            snippet: "Latest",
            lastMessageAt: Date(),
            unreadCount: 0,
            isMuted: false,
            isRCS: false,
            isGroup: false
        )
        let store = ChatStore(backend: backend, browser: SlowRenewBrowser())
        await store.start()
        await backend.emit(.health(.connected(sessionID: "s1")))
        await backend.emit(.conversation(pushedConv))
        try await Task.sleep(for: .milliseconds(25))

        await backend.setNextConnectError(nil)
        await store.connectAndLoad()
        // FakeBackend isn't paired yet so connect() throws missingCookies;
        // verify it attempted connect/list rather than returning early.
        #expect(store.connectionModel.errorMessage != nil)

        let pairedBackend = FakeBackend(initiallyPaired: true)
        let pairedStore = ChatStore(backend: pairedBackend, browser: SlowRenewBrowser())
        await pairedBackend.emit(.health(.connected(sessionID: "s1")))
        await pairedBackend.emit(.conversation(pushedConv))
        await pairedStore.connectAndLoad()
        let listCalls = await pairedBackend.listConversationsCallCount
        #expect(listCalls >= 1)
        #expect(pairedStore.conversationsModel.all.contains { $0.id == ConversationID(rawValue: "demo-1") })
    }

    @Test @MainActor func refreshConversationsAlsoReloadsActiveConversationMessages() async {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: SlowRenewBrowser())
        await store.start()
        let demo1 = ConversationID(rawValue: "demo-1")
        await store.selectConversation(demo1)

        let beforeCount = await backend.fetchMessagesCallCount
        await store.refreshConversations()
        let afterCount = await backend.fetchMessagesCallCount
        #expect(afterCount == beforeCount + 1)
    }

    @Test @MainActor func hydrateSnapshotDropsEmptyConversationIDsAndSelection() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-lifecycle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let snapshotStore = LaunchSnapshotStore(directoryURL: dir)
        let emptyConv = Conversation(
            id: ConversationID(rawValue: ""),
            title: "Stale Empty",
            snippet: "Old",
            lastMessageAt: Date(timeIntervalSince1970: 100),
            unreadCount: 0,
            isMuted: false,
            isRCS: false,
            isGroup: false
        )
        let snapshot = LaunchSnapshot(
            conversations: [emptyConv],
            lastSelectedConversationID: ConversationID(rawValue: "")
        )
        try await snapshotStore.save(snapshot)

        let backend = FakeBackend(initiallyPaired: false)
        let store = ChatStore(
            backend: backend,
            browser: SlowRenewBrowser(),
            snapshotStore: snapshotStore
        )

        await store.start()
        #expect(store.conversationsModel.all.isEmpty)
        #expect(store.selectedConversationID == nil)
    }

    @Test @MainActor func ignoresTypingEventsWithoutAConversationID() async {
        let store = ChatStore(backend: FakeBackend(initiallyPaired: false), browser: SlowRenewBrowser())
        let emptyID = ConversationID(rawValue: "")

        store.handleEvent(
            .typing(TypingEvent(
                conversationID: emptyID,
                participantNumber: "+15551234567",
                isTyping: true
            ))
        )

        #expect(store.timelineModel.typingParticipant(for: emptyID) == nil)
    }
}
