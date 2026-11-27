import Foundation

public enum PairingPhase: Equatable, Sendable {
    case idle
    case awaitingSignIn
    case awaitingEmojiConfirmation(emoji: String, deviceIndex: Int)
    case awaitingQRScan(url: String)
    case paired(phoneID: String)
    case failed(String)
}

public enum PairingFailure: Error, LocalizedError, Equatable, Sendable {
    case missingCookies
    case noDevicesFound
    case incorrectEmoji
    case cancelled
    case timedOut
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .missingCookies:
            return "Google authentication cookies are incomplete."
        case .noDevicesFound:
            return "No compatible Android device was found on this Google account."
        case .incorrectEmoji:
            return "The wrong verification emoji was selected on your phone."
        case .cancelled:
            return "Pairing was cancelled."
        case .timedOut:
            return "Pairing timed out before confirmation on your phone."
        case .transport(let detail):
            return detail
        }
    }
}

public protocol SessionRefreshingBackend: Sendable {
    func refreshCookiesAndReconnect(cookies: [SessionCookie]) async throws
}
