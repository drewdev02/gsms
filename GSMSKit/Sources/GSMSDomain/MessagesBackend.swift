import Foundation

public protocol PairingBackend: Sendable {
    func startGaiaPairing(cookies: [SessionCookie], deviceIndex: Int?) async throws -> String
    func finishGaiaPairing() async throws -> String
    func cancelGaiaPairing() async throws
    func startQRPairing() async throws -> String
    func unpair() async throws
}

public protocol ConnectionBackend: Sendable {
    var events: AsyncStream<ChatEvent> { get }
    var isPaired: Bool { get async }
    func connect() async throws
    func disconnect() async
    func reconnect() async throws
    func listConversations(count: Int) async throws -> [Conversation]
}

public typealias MessagesBackend = ConnectionBackend & PairingBackend
