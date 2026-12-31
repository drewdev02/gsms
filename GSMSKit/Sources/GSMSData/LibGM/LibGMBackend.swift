import Foundation
import GSMSDomain
import LibGM
import OSLog

let libGMLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.gsms.mac",
    category: "libgm"
)

public enum SendMessageError: Error, LocalizedError, Equatable, Sendable {
    case rejected(statusCode: Int, isDefaultSMSIssue: Bool)

    public var errorDescription: String? {
        switch self {
        case .rejected(_, true):
            return "Google Messages is not set as the default SMS app on your phone."
        case .rejected(let code, false):
            return "Message rejected by phone (status \(code))."
        }
    }
}

public actor LibGMBackend: MessagesBackend, SessionRefreshingBackend {
    public nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation
    private let store: KeychainAuthDataStore

    private var client: GMClient?
    private var activePairingSession: PairingSession?
    private var currentDeviceIndex: Int = 0
    private var isQRPairingPending = false

    public init(
        serviceIdentifier: String = KeychainConfig.serviceIdentifier(
            bundleIdentifier: Bundle.main.bundleIdentifier
        )
    ) {
        self.store = KeychainAuthDataStore(service: serviceIdentifier)
        var capturedContinuation: AsyncStream<ChatEvent>.Continuation!
        self.events = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        self.continuation = capturedContinuation
    }

    public var isPaired: Bool {
        get async {
            if let client {
                return await client.isLoggedIn
            }
            return (try? store.load()) != nil
        }
    }

    public func connect() async throws {
        let client = try await ensureClient()
        guard await client.isLoggedIn else {
            throw PairingFailure.missingCookies
        }
        continuation.yield(.health(.connecting))
        do {
            if await client.isConnected {
                try await client.reconnect()
            } else {
                try await client.connect()
            }
            let sessionID = await client.currentSessionID
            continuation.yield(.health(.connected(sessionID: sessionID)))
        } catch {
            handleConnectionFailure(error)
            throw error
        }
    }

    public func disconnect() async {
        await client?.disconnect()
        continuation.yield(.health(.disconnected))
    }

    public func reconnect() async throws {
        let client = try await ensureClient()
        guard await client.isLoggedIn else {
            throw PairingFailure.missingCookies
        }
        continuation.yield(.health(.reconnecting))
        do {
            try await client.reconnect()
            let sessionID = await client.currentSessionID
            continuation.yield(.health(.connected(sessionID: sessionID)))
        } catch {
            handleConnectionFailure(error)
            throw error
        }
    }

    public func refreshCookiesAndReconnect(cookies: [SessionCookie]) async throws {
        let filtered = CookieFilter.extractGoogleAuthCookies(from: cookies)
        guard CookieFilter.hasMinimumGaiaCookies(filtered) else {
            throw PairingFailure.missingCookies
        }
        let client = try await ensureClient()
        await client.authData.setCookies(filtered)
        try await client.saveAuthData(to: store)
        try await reconnect()
    }

    public func listConversations(count: Int) async throws -> [Conversation] {
        try await listConversations(count: count, folder: .inbox)
    }

    public func startGaiaPairing(
        cookies: [SessionCookie],
        deviceIndex: Int?,
        attestation: AttestationToken?
    ) async throws -> String {
        let filtered = CookieFilter.extractGoogleAuthCookies(from: cookies)
        guard CookieFilter.hasMinimumGaiaCookies(filtered) else {
            throw PairingFailure.missingCookies
        }

        let client = try await resetClientForPairing()
        await client.authData.setCookies(filtered)
        let index = deviceIndex ?? 0
        currentDeviceIndex = index

        do {
            let attested = attestation != nil
            libGMLog.notice(
                "Starting Gaia pairing (deviceIndex=\(index, privacy: .public), attested=\(attested, privacy: .public))"
            )
            let (emoji, session) = try await client.startGaiaPairing(
                deviceSelectionIndex: index,
                botGuardToken: attestation.map(Self.botGuardToken)
            )
            activePairingSession = session
            libGMLog.notice("Gaia pairing serverInit succeeded; verification emoji ready")
            return emoji
        } catch let error as PairingError {
            await client.disconnect()
            let mapped = Self.mapPairingError(error)
            let safeMessage = Redaction.scrub(error.localizedDescription)
            libGMLog.error("startGaiaPairing failed: \(safeMessage, privacy: .public)")
            throw mapped
        } catch {
            await client.disconnect()
            let safeMessage = Redaction.scrub(error.localizedDescription)
            let code = (error as? GMHTTPError)?.tachyonErrorCode.map(String.init) ?? "none"
            libGMLog.error(
                "startGaiaPairing error: \(safeMessage, privacy: .public) (tachyonCode=\(code, privacy: .public))"
            )
            throw Self.mapPairingStartError(error)
        }
    }

    public func finishGaiaPairing() async throws -> String {
        guard let client, let session = activePairingSession else {
            throw PairingFailure.cancelled
        }

        do {
            libGMLog.notice("Awaiting Gaia pairing confirmation from phone")
            let phoneID = try await client.finishGaiaPairing(session: session)
            activePairingSession = nil
            try await client.saveAuthData(to: store)
            libGMLog.notice("Gaia pairing finished and credentials saved")
            return phoneID
        } catch is CancellationError {
            libGMLog.notice("finishGaiaPairing cancelled by task")
            throw CancellationError()
        } catch let error as PairingError {
            activePairingSession = nil
            await client.disconnect()
            let mapped = Self.mapPairingError(error)
            let safeMessage = Redaction.scrub(error.localizedDescription)
            libGMLog.error("finishGaiaPairing failed: \(safeMessage, privacy: .public)")
            throw mapped
        } catch {
            activePairingSession = nil
            await client.disconnect()
            let safeMessage = Redaction.scrub(error.localizedDescription)
            libGMLog.error("finishGaiaPairing error: \(safeMessage, privacy: .public)")
            throw PairingFailure.transport(safeMessage)
        }
    }

    public func cancelGaiaPairing() async throws {
        defer { activePairingSession = nil }
        guard let client else { return }
        if let session = activePairingSession {
            try? await client.cancelGaiaPairing(session: session)
        }
        await client.disconnect()
        continuation.yield(.pairing(.idle))
    }

    public func startQRPairing() async throws -> String {
        let client = try await resetClientForPairing()
        isQRPairingPending = true
        do {
            return try await client.startLogin()
        } catch {
            isQRPairingPending = false
            await client.disconnect()
            let safeMessage = Redaction.scrub(error.localizedDescription)
            libGMLog.error("startQRPairing error: \(safeMessage, privacy: .public)")
            throw PairingFailure.transport(safeMessage)
        }
    }

    public func unpair() async throws {
        activePairingSession = nil
        isQRPairingPending = false
        if let client {
            try? await client.unpair()
            await client.disconnect()
        }
        try? store.delete()
        self.client = nil
        continuation.yield(.pairing(.idle))
        continuation.yield(.health(.disconnected))
    }

    func ensureClient() async throws -> GMClient {
        if let client { return client }
        let savedAuth = try store.load()
        let created = await GMClient(authData: savedAuth, autoReconnectAfterPairing: false)
        await created.setEventHandler { [weak self] event in
            await self?.handleRawEvent(event)
        }
        self.client = created
        return created
    }

    private func resetClientForPairing() async throws -> GMClient {
        await client?.disconnect()
        activePairingSession = nil
        isQRPairingPending = false
        let created = await GMClient(authData: nil, autoReconnectAfterPairing: false)
        await created.setEventHandler { [weak self] event in
            await self?.handleRawEvent(event)
        }
        self.client = created
        return created
    }

    private func handleConnectionFailure(_ error: Error) {
        let safe = Redaction.scrub(error.localizedDescription)
        libGMLog.error("Connection failed: \(safe, privacy: .public)")
        if Self.isAuthFailure(error) {
            continuation.yield(.health(.sessionExpired))
        } else {
            continuation.yield(.health(.disconnected))
        }
    }
}

extension LibGMBackend {
    private static func isAuthFailure(_ error: Error) -> Bool {
        switch error {
        case GMHTTPError.httpError(let statusCode, _),
             GMHTTPError.requestError(let statusCode, _, _):
            return statusCode == 401 || statusCode == 403
        default:
            return false
        }
    }

    private func handleRawEvent(_ event: GMEvent) async {
        switch event {
        case .pairSuccessful, .authTokenRefreshed:
            await persistAuthDataIfNeeded()
            if case .pairSuccessful = event, isQRPairingPending {
                isQRPairingPending = false
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
            }
        case .httpError(let info):
            libGMLog.error(
                "HTTP error \(info.statusCode, privacy: .public) on \(info.action, privacy: .public)"
            )
        case .requestError(let info):
            libGMLog.error("Request error on \(info.action, privacy: .public)")
        case .listenTemporaryError(let error):
            libGMLog.notice(
                "Temporary listen error: \(Redaction.scrub(error.localizedDescription), privacy: .public)"
            )
        case .listenFatalError(let error):
            libGMLog.error(
                "Fatal listen error: \(Redaction.scrub(error.localizedDescription), privacy: .public)"
            )
        default:
            break
        }

        let sessionID = await client?.currentSessionID ?? ""
        if let mapped = LibGMEventMapper.map(event, deviceIndex: currentDeviceIndex, sessionID: sessionID) {
            continuation.yield(mapped)
        }
    }

    private func persistAuthDataIfNeeded() async {
        guard let client else { return }
        do {
            try await client.saveAuthData(to: store)
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            libGMLog.error("Keychain save failed: \(safe, privacy: .public)")
        }
    }

    static func botGuardToken(from attestation: AttestationToken) -> BotGuardToken {
        // Tokens are only minted after Google rejected a first attempt.
        BotGuardToken(
            snapshot: attestation.snapshot,
            salt: attestation.salt,
            isRetry: true,
            userAgent: attestation.userAgent
        )
    }

    static func mapPairingStartError(_ error: Error) -> PairingFailure {
        if let httpError = error as? GMHTTPError, httpError.isAttestationRequired {
            return .attestationRequired
        }
        return .transport(Redaction.scrub(error.localizedDescription))
    }

    static func mapPairingError(_ error: PairingError) -> PairingFailure {
        switch error {
        case .noCookies:
            return .missingCookies
        case .noDevicesFound:
            return .noDevicesFound
        case .incorrectEmoji:
            return .incorrectEmoji
        case .pairingCancelled:
            return .cancelled
        case .pairingTimeout, .pairingInitTimeout:
            return .timedOut
        default:
            return .transport(Redaction.scrub(error.localizedDescription))
        }
    }
}
