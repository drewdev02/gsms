import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class StubSignInBrowser: SignInBrowser {
    var presented = false
    var cookiesToReturn: [SessionCookie] = [
        SessionCookie(name: "SID", value: "s", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil),
        SessionCookie(
            name: "__Secure-1PAPISID",
            value: "p",
            domain: ".google.com",
            path: "/",
            isSecure: true,
            expiresAt: nil
        ),
    ]

    func start() async throws { presented = true }
    func close() { presented = false }
    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] { cookiesToReturn }
    func forget() async { close() }
}

struct ChatStoreSpikeTests {
    @Test @MainActor func unpairedLaunchStaysIdle() async {
        let backend = FakeBackend(initiallyPaired: false)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())

        await store.start()
        #expect(store.pairingPhase == .idle)
        #expect(store.connectionHealth == .disconnected)
        #expect(store.conversations.isEmpty)
    }

    @Test @MainActor func gaiaPairingConnectsAndPopulatesConversations() async throws {
        let backend = FakeBackend(initiallyPaired: false)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())
        store.signInFlow.deviceIndex = 2

        await store.start()
        await store.signInFlow.startGoogleSignIn()
        #expect(store.signInFlow.phase == .pairingEmoji(emoji: "🚀", deviceIndex: 2))
        #expect(await backend.lastDeviceIndex == 2)

        await store.signInFlow.finishEmojiConfirmation()
        try await Task.sleep(for: .milliseconds(30))

        #expect(store.pairingPhase == .paired(phoneID: "fake-pixel-9"))
        #expect(store.connectionHealth == .connected(sessionID: "fake-session"))
        #expect(!store.conversations.isEmpty)
    }

    @Test @MainActor func qrPairingCompletionLoadsConversations() async throws {
        let backend = FakeBackend(initiallyPaired: false)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())

        await store.start()
        await store.signInFlow.startQRPairing()
        await backend.emit(.pairing(.paired(phoneID: "qr-phone")))
        try await Task.sleep(for: .milliseconds(40))

        #expect(store.pairingPhase == .paired(phoneID: "qr-phone"))
        #expect(!store.conversations.isEmpty)
    }

    @Test @MainActor func startIsIdempotentAcrossDuplicateWindowCalls() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())

        await store.start()
        await store.start()
        try await Task.sleep(for: .milliseconds(25))

        #expect(await backend.connectCallCount == 1)
    }

    @Test @MainActor func healthEventsUpdateAndClearPhoneUnreachableBanner() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())

        await store.start()
        try await Task.sleep(for: .milliseconds(25))
        #expect(store.connectionHealth == .connected(sessionID: "fake-session"))

        await backend.emit(.health(.phoneUnreachable))
        try await Task.sleep(for: .milliseconds(25))
        #expect(store.connectionHealth == .phoneUnreachable)

        await backend.emit(.health(.connected(sessionID: "fake-session")))
        try await Task.sleep(for: .milliseconds(25))
        #expect(store.connectionHealth == .connected(sessionID: "fake-session"))
    }

    @Test @MainActor func signOutClearsConversationsAndResetsPhase() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, browser: StubSignInBrowser())

        await store.start()
        try await Task.sleep(for: .milliseconds(25))
        #expect(!store.conversations.isEmpty)

        await store.signOut()
        #expect(store.conversations.isEmpty)
        #expect(store.pairingPhase == .idle)
        #expect(store.connectionHealth == .disconnected)
    }
}
