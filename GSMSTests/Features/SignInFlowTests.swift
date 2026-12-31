import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class MockSignInBrowser: SignInBrowser, AttestationMinting {
    static let token = AttestationToken(snapshot: "snap", salt: "SALT", userAgent: "WebKit")

    var mintCallCount = 0
    var mintError: Error?

    func mintAttestation() async throws -> AttestationToken {
        mintCallCount += 1
        if let mintError { throw mintError }
        return Self.token
    }

    var presented = false
    var forgot = false
    var cookiesToReturn: [SessionCookie] = []
    var captureError: Error?
    var lastBypassFlag: Bool?

    func start() async throws {
        presented = true
    }

    func close() {
        presented = false
    }

    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] {
        lastBypassFlag = bypassHandOffCheck
        if let captureError { throw captureError }
        return cookiesToReturn
    }

    func forget() async {
        forgot = true
        close()
    }
}

private actor MockPairingBackend: MessagesBackend {
    nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation
    var paired = false
    var capturedCookies: [SessionCookie] = []
    var startGaiaCallCount = 0
    var finishGaiaCallCount = 0
    var cancelGaiaCallCount = 0
    var disconnectCallCount = 0
    var lastDeviceIndex: Int?
    var emojiToReturn = "🦊"
    var qrToReturn = "https://messages.google.com/web/pair?stub"
    var unpaired = false
    var holdFinishUntilCancelled = false
    var finishError: Error?
    var attestations: [AttestationToken?] = []
    var requiresAttestation = false
    var rejectsAttestation = false

    init() {
        var cont: AsyncStream<ChatEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    var isPaired: Bool { paired }

    func connect() async throws {}
    func disconnect() async { disconnectCallCount += 1 }
    func reconnect() async throws {}
    func listConversations(count: Int) async throws -> [Conversation] { [] }
    func listConversations(count: Int, folder: ConversationFolder) async throws -> [Conversation] { [] }
    func fetchMessagesPage(
        conversationID: ConversationID,
        count: Int,
        cursor: MessageCursor?
    ) async throws -> MessagesPage {
        MessagesPage(messages: [], nextCursor: nil)
    }
    func sendMessage(_ request: SendMessageRequest) async throws {}
    func markRead(conversationID: ConversationID, messageID: MessageID) async throws {}
    func setTyping(conversationID: ConversationID, isTyping: Bool, simNumber: Int32?) async throws {}
    func setConversationMuted(conversationID: ConversationID, isMuted: Bool) async throws {}
    func setConversationArchived(conversationID: ConversationID, archived: Bool) async throws {}
    func deleteConversation(conversationID: ConversationID) async throws {}
    func downloadMedia(mediaID: String, decryptionKey: Data) async throws -> Data { Data() }
    func requestFullSizeImage(messageID: String, actionMessageID: String) async throws {}
    func sendReaction(messageID: MessageID, emoji: String, action: ReactionAction) async throws {}
    func deleteMessage(messageID: MessageID) async throws {}
    func listContacts() async throws -> [Contact] { [] }
    func getOrCreateConversation(
        numbers: [String],
        rcsGroupName: String?,
        createRCSGroup: Bool
    ) async throws -> Conversation {
        Conversation(
            id: ConversationID(rawValue: "stub"),
            title: numbers.joined(separator: ", "),
            snippet: "",
            lastMessageAt: Date(),
            unreadCount: 0,
            isMuted: false,
            isRCS: false,
            isGroup: false
        )
    }

    func startGaiaPairing(
        cookies: [SessionCookie],
        deviceIndex: Int?,
        attestation: AttestationToken?
    ) async throws -> String {
        startGaiaCallCount += 1
        lastDeviceIndex = deviceIndex
        capturedCookies = cookies
        attestations.append(attestation)
        if rejectsAttestation || (requiresAttestation && attestation == nil) {
            throw PairingFailure.attestationRequired
        }
        return emojiToReturn
    }

    func setAttestation(required: Bool, rejected: Bool = false) {
        requiresAttestation = required
        rejectsAttestation = rejected
    }

    func finishGaiaPairing() async throws -> String {
        finishGaiaCallCount += 1
        if holdFinishUntilCancelled {
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(20))
            }
            throw CancellationError()
        }
        if let finishError {
            throw finishError
        }
        paired = true
        return "phone/1"
    }

    func cancelGaiaPairing() async throws {
        cancelGaiaCallCount += 1
    }

    func startQRPairing() async throws -> String {
        qrToReturn
    }

    func unpair() async throws {
        unpaired = true
        paired = false
    }

    func setCaptureHold(_ hold: Bool) {
        holdFinishUntilCancelled = hold
    }

    func setFinishError(_ error: Error?) {
        finishError = error
    }
}

struct SignInFlowTests {
    private static let sampleCookies = [
        SessionCookie(name: "SID", value: "s1", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil),
        SessionCookie(
            name: "__Secure-1PAPISID", value: "p1", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil
        ),
    ]

    @Test @MainActor func googleSignInStartsGaiaPairingAndFinishesWithEmoji() async {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        var pairedPhone: String?
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { phoneID in
            pairedPhone = phoneID
        }

        await flow.startGoogleSignIn()
        #expect(flow.phase == .pairingEmoji(emoji: "🦊", deviceIndex: 0))
        #expect(!browser.presented)
        #expect(await backend.capturedCookies.count == 2)

        await flow.finishEmojiConfirmation()
        #expect(flow.phase == .connected(phoneID: "phone/1"))
        #expect(pairedPhone == "phone/1")
    }

    @Test @MainActor func cancelClosesBrowserAndResetsToIdle() async throws {
        let browser = MockSignInBrowser()
        browser.captureError = SignInBrowserError.notAuthenticated
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        flow.beginGoogleSignInSession()
        try await Task.sleep(for: .milliseconds(25))
        #expect(browser.presented)
        #expect(flow.phase == .waitingForAuth)

        await flow.cancel()
        #expect(!browser.presented)
        #expect(flow.phase == .idle)
        #expect(flow.errorMessage == nil)
    }

    @Test @MainActor func manualConfirmCancelsPollingAndRunsSinglePairingWithoutRace() async throws {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        browser.captureError = SignInBrowserError.notAuthenticated
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(10)) { _ in }

        flow.beginGoogleSignInSession()
        try await Task.sleep(for: .milliseconds(20))

        browser.captureError = nil
        flow.confirmSignInNow()
        try await Task.sleep(for: .milliseconds(50))

        #expect(browser.lastBypassFlag == true)
        #expect(await backend.startGaiaCallCount == 1)
        #expect(await backend.finishGaiaCallCount == 1)
        #expect(flow.phase == .connected(phoneID: "phone/1"))
    }

    @Test @MainActor func cancelDuringEmojiCallsCancelGaiaPairingAndClearsError() async throws {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        await backend.setCaptureHold(true)
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        flow.beginGoogleSignInSession()
        try await Task.sleep(for: .milliseconds(40))
        #expect(flow.phase == .pairingEmoji(emoji: "🦊", deviceIndex: 0))

        await flow.cancel()
        #expect(await backend.cancelGaiaCallCount == 1)
        #expect(flow.phase == .idle)
        #expect(flow.errorMessage == nil)
    }

    @Test @MainActor func cancelDuringQRPairingDisconnectsBackend() async {
        let browser = MockSignInBrowser()
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.startQRPairing()
        #expect(flow.phase == .qrCode(url: "https://messages.google.com/web/pair?stub"))

        await flow.cancel()
        #expect(await backend.disconnectCallCount == 1)
        #expect(flow.phase == .idle)
    }

    @Test @MainActor func tryNextDeviceReusesCapturedCookiesWithoutReopeningBrowser() async throws {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        await backend.setCaptureHold(true)
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        flow.beginGoogleSignInSession()
        try await Task.sleep(for: .milliseconds(40))
        #expect(flow.phase == .pairingEmoji(emoji: "🦊", deviceIndex: 0))

        flow.tryNextDevice()
        try await Task.sleep(for: .milliseconds(40))
        #expect(await backend.cancelGaiaCallCount == 1)
        #expect(await backend.lastDeviceIndex == 1)
        #expect(flow.phase == .pairingEmoji(emoji: "🦊", deviceIndex: 1))
        #expect(!browser.presented)
    }

    @Test @MainActor func manualConfirmSurfacesErrorWhenCookiesIncomplete() async {
        let browser = MockSignInBrowser()
        browser.captureError = SignInBrowserError.notAuthenticated
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNowAndWait()
        #expect(flow.errorMessage != nil)
    }

    @Test @MainActor func signOutUnpairsAndClearsBrowserData() async throws {
        let browser = MockSignInBrowser()
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        try await flow.signOut()
        #expect(browser.forgot)
        #expect(await backend.unpaired)
        #expect(flow.phase == .idle)
    }

    @Test @MainActor func retriesOnceWithAttestationWhenGoogleRequiresIt() async {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        await backend.setAttestation(required: true)
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNowAndWait()
        #expect(flow.phase == .connected(phoneID: "phone/1"))
        #expect(browser.mintCallCount == 1)
        #expect(await backend.attestations == [nil, MockSignInBrowser.token])
    }

    @Test @MainActor func doesNotMintAttestationWhenNotRequired() async {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNowAndWait()
        #expect(browser.mintCallCount == 0)
        #expect(await backend.attestations == [nil])
    }

    @Test(arguments: [true, false])
    @MainActor func attestationFailureStopsAndSuggestsAlternatives(mintFails: Bool) async {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        browser.mintError = mintFails ? SignInBrowserError.notAuthenticated : nil
        let backend = MockPairingBackend()
        await backend.setAttestation(required: true, rejected: true)
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNowAndWait()
        #expect(flow.phase == .idle)
        #expect(flow.errorMessage == PairingFailure.attestationRequired.errorDescription)
        #expect(await backend.startGaiaCallCount == (mintFails ? 1 : 2))
    }

    @Test @MainActor func finishFailurePreservesDetailedTransportErrorMessage() async {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = Self.sampleCookies
        let backend = MockPairingBackend()
        await backend.setFinishError(
            PairingFailure.transport("Gaia pairing failed (type 1, code CLIENT_ATTESTATION_MISSING)")
        )
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNowAndWait()
        #expect(flow.phase == .idle)
        #expect(flow.errorMessage == "Gaia pairing failed (type 1, code CLIENT_ATTESTATION_MISSING)")
    }
}
