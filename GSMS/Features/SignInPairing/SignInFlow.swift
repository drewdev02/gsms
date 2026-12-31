import Foundation
import GSMSData
import GSMSDomain
import Observation
import OSLog

private let signInFlowLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.gsms.mac",
    category: "signin-flow"
)

@MainActor
@Observable
final class SignInFlow {
    enum Phase: Equatable {
        case idle
        case opening
        case waitingForAuth
        case startingPairing
        case pairingEmoji(emoji: String, deviceIndex: Int)
        case qrCode(url: String)
        case connected(phoneID: String)
    }

    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    private(set) var offerManualConfirm = false
    var deviceIndex = 0

    let browser: any SignInBrowser
    @ObservationIgnored private let backend: any MessagesBackend
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let onPaired: @MainActor (String) async -> Void
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var capturedCookies: [SessionCookie]?

    init(
        browser: any SignInBrowser,
        backend: any MessagesBackend,
        pollInterval: Duration = .seconds(1.5),
        onPaired: @escaping @MainActor (String) async -> Void
    ) {
        self.browser = browser
        self.backend = backend
        self.pollInterval = pollInterval
        self.onPaired = onPaired
    }

    func beginGoogleSignInSession() {
        activeTask?.cancel()
        activeTask = Task {
            await startGoogleSignIn()
            if !Task.isCancelled, case .pairingEmoji = phase {
                await finishEmojiConfirmation()
            }
        }
    }

    func startGoogleSignIn() async {
        errorMessage = nil
        offerManualConfirm = false
        capturedCookies = nil
        phase = .opening
        do {
            try await browser.start()
            phase = .waitingForAuth
        } catch {
            phase = .idle
            errorMessage = Redaction.scrub(error.localizedDescription)
            return
        }

        let startedAt = Date()
        while !Task.isCancelled && phase == .waitingForAuth {
            if let cookies = try? await browser.captureGoogleCookies(bypassHandOffCheck: false) {
                await startGaia(with: cookies)
                return
            }
            if Date().timeIntervalSince(startedAt) >= 15 {
                offerManualConfirm = true
            }
            try? await Task.sleep(for: pollInterval)
        }
    }

    func confirmSignInNow() {
        activeTask?.cancel()
        activeTask = Task {
            await confirmSignInNowAndWait()
        }
    }

    func confirmSignInNowAndWait() async {
        do {
            let cookies = try await browser.captureGoogleCookies(bypassHandOffCheck: true)
            await startGaia(with: cookies)
            if !Task.isCancelled, case .pairingEmoji = phase {
                await finishEmojiConfirmation()
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func tryNextDevice() {
        guard let cookies = capturedCookies else { return }
        activeTask?.cancel()
        let nextIndex = (deviceIndex + 1) % 4
        deviceIndex = nextIndex
        activeTask = Task {
            try? await backend.cancelGaiaPairing()
            guard !Task.isCancelled else { return }
            await startGaia(with: cookies)
            if !Task.isCancelled, case .pairingEmoji = phase {
                await finishEmojiConfirmation()
            }
        }
    }

    func finishEmojiConfirmation() async {
        signInFlowLog.notice("Waiting for phone emoji confirmation (deviceIndex=\(self.deviceIndex, privacy: .public))")
        do {
            let phoneID = try await backend.finishGaiaPairing()
            guard !Task.isCancelled else { return }
            capturedCookies = nil
            signInFlowLog.notice("Gaia pairing confirmed by phone")
            phase = .connected(phoneID: phoneID)
            await onPaired(phoneID)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            let safeError = Redaction.scrub(error.localizedDescription)
            signInFlowLog.error("Emoji confirmation failed: \(safeError, privacy: .public)")
            errorMessage = safeError
            phase = .idle
        }
    }

    func beginQRPairing() {
        activeTask?.cancel()
        activeTask = Task {
            await startQRPairing()
        }
    }

    func startQRPairing() async {
        browser.close()
        capturedCookies = nil
        errorMessage = nil
        do {
            let url = try await backend.startQRPairing()
            guard !Task.isCancelled else {
                await backend.disconnect()
                return
            }
            phase = .qrCode(url: url)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            errorMessage = Redaction.scrub(error.localizedDescription)
            phase = .idle
        }
    }

    func cancel() async {
        let previousPhase = phase
        activeTask?.cancel()
        activeTask = nil
        browser.close()
        capturedCookies = nil
        errorMessage = nil
        offerManualConfirm = false

        switch previousPhase {
        case .pairingEmoji, .startingPairing:
            try? await backend.cancelGaiaPairing()
        case .qrCode:
            await backend.disconnect()
        default:
            break
        }
        phase = .idle
    }

    func signOut() async throws {
        await cancel()
        try await backend.unpair()
        await browser.forget()
        errorMessage = nil
        phase = .idle
    }

    /// Starts pairing, retrying once with a BotGuard token if Google asks for one.
    private func requestPairingEmoji(cookies: [SessionCookie]) async throws -> String {
        do {
            return try await backend.startGaiaPairing(
                cookies: cookies, deviceIndex: deviceIndex, attestation: nil
            )
        } catch PairingFailure.attestationRequired {
            guard let minter = browser as? any AttestationMinting else {
                throw PairingFailure.attestationRequired
            }
            signInFlowLog.notice("Google requires attestation; minting BotGuard token")
            let attestation: AttestationToken
            do {
                attestation = try await minter.mintAttestation()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let safeError = Redaction.scrub(error.localizedDescription)
                signInFlowLog.error("BotGuard token failed: \(safeError, privacy: .public)")
                throw PairingFailure.attestationRequired
            }
            try Task.checkCancellation()
            signInFlowLog.notice("BotGuard token ready; retrying Gaia pairing")
            return try await backend.startGaiaPairing(
                cookies: cookies, deviceIndex: deviceIndex, attestation: attestation
            )
        }
    }

    private func startGaia(with cookies: [SessionCookie]) async {
        capturedCookies = cookies
        phase = .startingPairing
        browser.close()
        signInFlowLog.notice("Captured \(cookies.count, privacy: .public) auth cookie(s); starting Gaia pairing")
        do {
            let emoji = try await requestPairingEmoji(cookies: cookies)
            guard !Task.isCancelled else { return }
            let index = deviceIndex
            signInFlowLog.notice(
                "Received pairing verification emoji for deviceIndex=\(index, privacy: .public)"
            )
            phase = .pairingEmoji(emoji: emoji, deviceIndex: index)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            let safeError = Redaction.scrub(error.localizedDescription)
            signInFlowLog.error("startGaiaPairing failed: \(safeError, privacy: .public)")
            errorMessage = safeError
            phase = .idle
        }
    }
}
