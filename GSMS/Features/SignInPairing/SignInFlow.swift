import Foundation
import GSMSData
import GSMSDomain
import Observation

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
        do {
            let phoneID = try await backend.finishGaiaPairing()
            guard !Task.isCancelled else { return }
            capturedCookies = nil
            phase = .connected(phoneID: phoneID)
            await onPaired(phoneID)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            errorMessage = Redaction.scrub(error.localizedDescription)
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

    private func startGaia(with cookies: [SessionCookie]) async {
        capturedCookies = cookies
        phase = .startingPairing
        browser.close()
        do {
            let emoji = try await backend.startGaiaPairing(cookies: cookies, deviceIndex: deviceIndex)
            guard !Task.isCancelled else { return }
            phase = .pairingEmoji(emoji: emoji, deviceIndex: deviceIndex)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            errorMessage = Redaction.scrub(error.localizedDescription)
            phase = .idle
        }
    }
}
