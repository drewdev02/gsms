import Foundation
import GSMSDomain

actor FakeBackend: MessagesBackend {
    nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation

    private var paired: Bool
    private(set) var lastDeviceIndex: Int?
    private(set) var connectCallCount = 0
    private var storedConversations: [Conversation]

    init(initiallyPaired: Bool = false) {
        self.paired = initiallyPaired
        self.storedConversations = Self.demoConversations
        var captured: AsyncStream<ChatEvent>.Continuation!
        self.events = AsyncStream { captured = $0 }
        self.continuation = captured
    }

    var isPaired: Bool { paired }

    func emit(_ event: ChatEvent) {
        if case .pairing(.paired) = event {
            paired = true
        }
        continuation.yield(event)
    }

    func connect() async throws {
        guard paired else { throw PairingFailure.missingCookies }
        connectCallCount += 1
        continuation.yield(.health(.connected(sessionID: "fake-session")))
        for conv in storedConversations {
            continuation.yield(.conversation(conv))
        }
    }

    func disconnect() async {
        continuation.yield(.health(.disconnected))
    }

    func reconnect() async throws {
        try await connect()
    }

    func listConversations(count: Int) async throws -> [Conversation] {
        Array(storedConversations.prefix(count))
    }

    func startGaiaPairing(cookies: [SessionCookie], deviceIndex: Int?) async throws -> String {
        guard !cookies.isEmpty else { throw PairingFailure.missingCookies }
        let idx = deviceIndex ?? 0
        lastDeviceIndex = idx
        continuation.yield(.pairing(.awaitingEmojiConfirmation(emoji: "🚀", deviceIndex: idx)))
        return "🚀"
    }

    func finishGaiaPairing() async throws -> String {
        paired = true
        let phoneID = "fake-pixel-9"
        continuation.yield(.pairing(.paired(phoneID: phoneID)))
        return phoneID
    }

    func cancelGaiaPairing() async throws {
        continuation.yield(.pairing(.idle))
    }

    func startQRPairing() async throws -> String {
        let url = "https://messages.google.com/web/pair?demo=gsms"
        continuation.yield(.pairing(.awaitingQRScan(url: url)))
        return url
    }

    func unpair() async throws {
        paired = false
        continuation.yield(.pairing(.idle))
        continuation.yield(.health(.disconnected))
    }

    private static let demoConversations: [Conversation] = [
        Conversation(
            id: ConversationID(rawValue: "demo-1"),
            title: "Alex Rivera",
            snippet: "See you at 5pm for coffee?",
            lastMessageAt: Date().addingTimeInterval(-120),
            unreadCount: 1,
            isMuted: false,
            isRCS: true,
            isGroup: false
        ),
        Conversation(
            id: ConversationID(rawValue: "demo-2"),
            title: "Bank Alert",
            snippet: "Your verification code is 482910.",
            lastMessageAt: Date().addingTimeInterval(-600),
            unreadCount: 0,
            isMuted: false,
            isRCS: false,
            isGroup: false
        ),
        Conversation(
            id: ConversationID(rawValue: "demo-3"),
            title: "Design Team",
            snippet: "Uploaded the native macOS icons",
            lastMessageAt: Date().addingTimeInterval(-3600),
            unreadCount: 2,
            isMuted: true,
            isRCS: true,
            isGroup: true
        ),
    ]
}
