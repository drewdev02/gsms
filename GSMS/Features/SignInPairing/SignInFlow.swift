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
            if case .pairingEmoji = phase {
                await finishEmojiConfirmation()
            }
        }
    }

    func startGoogleSignIn() async {
        errorMessage = nil
        offerManualConfirm = false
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
            if let cookies = try? await browser.captureGoogleCookies() {
                await startGaia(with: cookies)
                return
            }
            if Date().timeIntervalSince(startedAt) >= 15 {
                offerManualConfirm = true
            }
            try? await Task.sleep(for: pollInterval)
        }
    }

    func confirmSignInNow() async {
        do {
            if let webSignIn = browser as? WebViewSignIn {
                webSignIn.markHandOffReached()
            }
            let cookies = try await browser.captureGoogleCookies()
            await startGaia(with: cookies)
            if case .pairingEmoji = phase {
                await finishEmojiConfirmation()
            }
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func finishEmojiConfirmation() async {
        do {
            let phoneID = try await backend.finishGaiaPairing()
            phase = .connected(phoneID: phoneID)
            await onPaired(phoneID)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
            phase = .idle
        }
    }

    func startQRPairing() async {
        activeTask?.cancel()
        browser.close()
        errorMessage = nil
        do {
            let url = try await backend.startQRPairing()
            phase = .qrCode(url: url)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
            phase = .idle
        }
    }

    func cancel() async {
        activeTask?.cancel()
        activeTask = nil
        browser.close()
        if case .pairingEmoji = phase {
            try? await backend.cancelGaiaPairing()
        }
        phase = .idle
        offerManualConfirm = false
    }

    func signOut() async throws {
        await cancel()
        try await backend.unpair()
        await browser.forget()
        errorMessage = nil
        phase = .idle
    }

    private func startGaia(with cookies: [SessionCookie]) async {
        browser.close()
        do {
            let emoji = try await backend.startGaiaPairing(cookies: cookies, deviceIndex: deviceIndex)
            phase = .pairingEmoji(emoji: emoji, deviceIndex: deviceIndex)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
            phase = .idle
        }
    }
}
