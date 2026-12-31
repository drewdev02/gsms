import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

/// A sign-in window that Google hands off to Messages only once `handedOff` is set.
@MainActor
private final class ReauthBrowser: SignInBrowser {
    var presented = false
    var handedOff = false
    var cookies: [SessionCookie] = [
        SessionCookie(
            name: "SAPISID", value: "sapisid", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil
        )
    ]
    private(set) var startCount = 0

    func start() async throws {
        startCount += 1
        presented = true
    }

    func close() { presented = false }

    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] {
        guard presented else { throw SignInBrowserError.notPresented }
        guard handedOff else { throw SignInBrowserError.notAuthenticated }
        return cookies
    }

    func forget() async { close() }
}

@MainActor
struct ChatStoreReauthenticationTests {
    private static let demo1 = ConversationID(rawValue: "demo-1")
    private static let demo2 = ConversationID(rawValue: "demo-2")

    /// A paired store with its conversations loaded, a draft in progress and a pinned conversation.
    private static func makeStoreWithLocalData(browser: ReauthBrowser) async throws -> (ChatStore, FakeBackend) {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: browser)
        await store.start()
        try await Task.sleep(for: .milliseconds(30))
        await store.selectConversation(demo1)
        store.draftsModel.setText("Unsent draft", for: demo1)
        store.togglePin(for: demo2)
        return (store, backend)
    }

    private static func assertLocalDataIntact(_ store: ChatStore, conversationCount: Int, messageCount: Int) {
        #expect(store.conversations.count == conversationCount)
        #expect(store.timelineModel.messages(for: demo1).count == messageCount)
        #expect(store.draftsModel.draft(for: demo1).text == "Unsent draft")
        #expect(store.conversationsModel.isPinned(demo2))
        if case .paired = store.pairingPhase {} else {
            Issue.record("Pairing phase should stay paired")
        }
    }

    @Test @MainActor func reauthenticateRenewsTheSessionAndKeepsLocalData() async throws {
        let browser = ReauthBrowser()
        let (store, _) = try await Self.makeStoreWithLocalData(browser: browser)
        let conversationCount = store.conversations.count
        let messageCount = store.timelineModel.messages(for: Self.demo1).count
        store.setSilentRenewalAttempted(true)
        browser.handedOff = true

        await store.reauthenticate()

        Self.assertLocalDataIntact(store, conversationCount: conversationCount, messageCount: messageCount)
        #expect(!store.isReauthenticating)
        #expect(store.errorMessage == nil)
        #expect(!store.reauthenticationFailed)
        #expect(!browser.presented)
        #expect(!store.silentRenewalAttempted)
    }

    @Test @MainActor func failedReauthenticationKeepsDataAndShowsAnError() async throws {
        let browser = ReauthBrowser()
        let (store, _) = try await Self.makeStoreWithLocalData(browser: browser)
        let conversationCount = store.conversations.count
        let messageCount = store.timelineModel.messages(for: Self.demo1).count
        browser.handedOff = true
        browser.cookies = []

        await store.reauthenticate()

        Self.assertLocalDataIntact(store, conversationCount: conversationCount, messageCount: messageCount)
        #expect(!store.isReauthenticating)
        #expect(store.reauthenticationFailed)
        #expect(store.errorMessage != nil)
        #expect(!browser.presented)
    }

    @Test @MainActor func cancellingReauthenticationLeavesNoErrorAndKeepsData() async throws {
        let browser = ReauthBrowser()
        let (store, _) = try await Self.makeStoreWithLocalData(browser: browser)
        let conversationCount = store.conversations.count
        let messageCount = store.timelineModel.messages(for: Self.demo1).count

        let pending = Task { await store.reauthenticate() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.isReauthenticating)
        #expect(browser.presented)

        store.cancelReauthentication()
        await pending.value

        Self.assertLocalDataIntact(store, conversationCount: conversationCount, messageCount: messageCount)
        #expect(!store.isReauthenticating)
        #expect(!store.reauthenticationFailed)
        #expect(store.errorMessage == nil)
        #expect(!browser.presented)
    }

    @Test @MainActor func closingTheSignInWindowEndsTheRenewalWithoutAnError() async throws {
        let browser = ReauthBrowser()
        let (store, _) = try await Self.makeStoreWithLocalData(browser: browser)

        let pending = Task { await store.reauthenticate() }
        try await Task.sleep(for: .milliseconds(30))
        browser.close()
        await pending.value

        #expect(!store.isReauthenticating)
        #expect(!store.reauthenticationFailed)
        #expect(store.errorMessage == nil)
    }

    @Test @MainActor func aSecondReauthenticateWhileOneRunsIsIgnored() async throws {
        let browser = ReauthBrowser()
        let (store, _) = try await Self.makeStoreWithLocalData(browser: browser)

        let first = Task { await store.reauthenticate() }
        try await Task.sleep(for: .milliseconds(30))
        await store.reauthenticate()
        #expect(browser.startCount == 1)

        store.cancelReauthentication()
        await first.value
        #expect(!store.isReauthenticating)
    }
}
