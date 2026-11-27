import Foundation

public enum ConnectionHealth: Equatable, Sendable {
    case disconnected
    case connecting
    case connected(sessionID: String)
    case phoneUnreachable
    case reconnecting
    case sessionExpired
}

public enum ChatEvent: Equatable, Sendable {
    case pairing(PairingPhase)
    case health(ConnectionHealth)
    case conversation(Conversation)
    case message(Message, isOld: Bool)
}
