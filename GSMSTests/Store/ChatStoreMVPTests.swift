import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class StubSignInAndRenewBrowser: SignInBrowser, SessionRenewing {
    var presented = false
    var renewCalls = 0
    var renewError: Error? = SignInBrowserError.notAuthenticated
    var renewCookies: [SessionCookie] = []

    func start() async throws { presented = true }
    func close() { presented = false }
    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] { renewCookies }
    func forget() async { close() }

    func renewGoogleCookies(timeout: Duration) async throws -> [SessionCookie] {
        renewCalls += 1
        if let renewError { throw renewError }
        return renewCookies
    }
}

private struct StubContactsResolver: ContactsResolving {
    let items: [Contact]
    func fetchContacts() async -> [Contact] { items }
}

struct ChatStoreMVPTests {
    private static func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-mvp-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test @MainActor func startHydratesFromLaunchSnapshotBeforeConnectAndPersists() async throws {
        let dir = Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let snapshotStore = LaunchSnapshotStore(directoryURL: dir)
        let convID = ConversationID(rawValue: "cached-1")
        let cachedConv = Conversation(
            id: convID,
            title: "Cached Thread",
            snippet: "Cached snippet",
            lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
            unreadCount: 0,
            isMuted: false,
            isRCS: true,
            isGroup: false
        )
        let snapshot = LaunchSnapshot(
            conversations: [cachedConv],
            drafts: [convID: Draft(conversationID: convID, text: "Unsent draft")],
            lastSelectedConversationID: convID
        )
        try await snapshotStore.save(snapshot)

        let backend = FakeBackend(initiallyPaired: false)
        let store = ChatStore(
            backend: backend,
            browser: StubSignInAndRenewBrowser(),
            snapshotStore: snapshotStore
        )

        await store.start()
        #expect(store.conversationsModel.all.first?.id == convID)
        #expect(store.selectedConversationID == convID)
        #expect(store.draftsModel.draft(for: convID).text == "Unsent draft")
    }

    @Test @MainActor func selectConversationLoadsMessagesAndMarksRead() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: StubSignInAndRenewBrowser())

        await store.start()
        try await Task.sleep(for: .milliseconds(30))

        let demo1 = ConversationID(rawValue: "demo-1")
        await store.selectConversation(demo1)

        #expect(store.selectedConversationID == demo1)
        #expect(!store.timelineModel.messages(for: demo1).isEmpty)
        let marked = await backend.markedReadIDs
        #expect(marked.first?.0 == demo1)
    }

    @Test @MainActor func sendDraftReconcilesOptimisticallyAndHandlesFailure() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: StubSignInAndRenewBrowser())
        let demo1 = ConversationID(rawValue: "demo-1")

        await store.start()
        await store.selectConversation(demo1)

        store.draftsModel.setText("Hello native world", for: demo1)
        await store.sendCurrentDraft()
        try await Task.sleep(for: .milliseconds(25))

        #expect(store.draftsModel.draft(for: demo1).text.isEmpty)
        let sentCount = store.timelineModel.messages(for: demo1).filter { $0.body == "Hello native world" }.count
        #expect(sentCount == 1)

        await backend.setNextSendError(SendMessageError.rejected(statusCode: 4, isDefaultSMSIssue: true))
        store.draftsModel.setText("Should fail cleanly", for: demo1)
        await store.sendCurrentDraft()
        try await Task.sleep(for: .milliseconds(25))

        let failedMsg = store.timelineModel.messages(for: demo1).first { $0.body == "Should fail cleanly" }
        #expect(failedMsg?.status == .failed)
    }

    @Test @MainActor func sessionExpiredTriggersAtMostOneSilentRenewal() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let browser = StubSignInAndRenewBrowser()
        let store = ChatStore(backend: backend, browser: browser)

        await store.start()
        try await Task.sleep(for: .milliseconds(25))

        await backend.emit(.health(.sessionExpired))
        try await Task.sleep(for: .milliseconds(35))
        await backend.emit(.health(.sessionExpired))
        try await Task.sleep(for: .milliseconds(35))

        #expect(browser.renewCalls == 1)
        #expect(store.connectionHealth == .sessionExpired)
    }

    private static func makeIncomingMessage(id: String, convID: String, body: String) -> Message {
        Message(
            id: MessageID(rawValue: id),
            conversationID: ConversationID(rawValue: convID),
            senderName: "Sender",
            isOutgoing: false,
            body: body,
            sentAt: Date(),
            status: .delivered
        )
    }

    @Test @MainActor func notificationsFilterBacklogMutedAndActiveFrontmost() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        var notifiedIDs: [MessageID] = []
        let store = ChatStore(
            backend: backend,
            browser: StubSignInAndRenewBrowser(),
            contactsResolver: StubContactsResolver(items: []),
            onIncomingNotification: { candidate in
                notifiedIDs.append(candidate.id)
            }
        )

        await store.start()
        store.windowVisibilityChanged(true)
        await store.selectConversation(ConversationID(rawValue: "demo-1"))
        try await Task.sleep(for: .milliseconds(25))

        let oldMsg = Self.makeIncomingMessage(id: "old-1", convID: "demo-2", body: "Old alert")
        let mutedMsg = Self.makeIncomingMessage(id: "muted-1", convID: "demo-3", body: "Muted ping")
        let activeMsg = Self.makeIncomingMessage(id: "active-1", convID: "demo-1", body: "Active focus")
        let liveMsg = Self.makeIncomingMessage(id: "live-1", convID: "demo-2", body: "Your OTP is 123456")

        await backend.emit(.message(oldMsg, isOld: true))
        await backend.emit(.message(mutedMsg, isOld: false))
        await backend.emit(.message(activeMsg, isOld: false))
        await backend.emit(.message(liveMsg, isOld: false))
        try await Task.sleep(for: .milliseconds(40))

        #expect(notifiedIDs == [liveMsg.id])
    }
}
