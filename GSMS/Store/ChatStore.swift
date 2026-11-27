import Foundation
import GSMSData
import GSMSDomain
import Observation

@MainActor
@Observable
final class ChatStore {
    private(set) var pairingPhase: PairingPhase = .idle
    private(set) var connectionHealth: ConnectionHealth = .disconnected
    private(set) var conversations: [Conversation] = []
    private(set) var isSyncing = false
    private(set) var errorMessage: String?

    @ObservationIgnored let backend: any MessagesBackend
    private(set) var signInFlow: SignInFlow!
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init(
        backend: any MessagesBackend = LibGMBackend(),
        browser: any SignInBrowser = WebViewSignIn()
    ) {
        self.backend = backend
        self.signInFlow = SignInFlow(browser: browser, backend: backend) { [weak self] phoneID in
            guard let self else { return }
            self.pairingPhase = .paired(phoneID: phoneID)
            await self.connectAndLoad()
        }
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        startListeningIfNeeded()
        if await backend.isPaired {
            if case .idle = pairingPhase {
                pairingPhase = .paired(phoneID: "Keychain Session")
            }
            await connectAndLoad()
        }
    }

    func connectAndLoad() async {
        guard !isSyncing else { return }
        if case .connected = connectionHealth, !conversations.isEmpty {
            return
        }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }
        do {
            try await backend.connect()
            let fetched = try await backend.listConversations(count: 25)
            mergeConversations(fetched)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func refreshConversations() async {
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }
        do {
            let fetched = try await backend.listConversations(count: 25)
            mergeConversations(fetched)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func reconnect() async {
        errorMessage = nil
        do {
            try await backend.reconnect()
            let fetched = try await backend.listConversations(count: 25)
            mergeConversations(fetched)
        } catch {
            errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func signOut() async {
        errorMessage = nil
        try? await signInFlow.signOut()
        conversations = []
        pairingPhase = .idle
        connectionHealth = .disconnected
    }

    private func startListeningIfNeeded() {
        guard eventTask == nil else { return }
        let stream = backend.events
        eventTask = Task { [weak self] in
            for await event in stream {
                guard let self, !Task.isCancelled else { break }
                self.handleEvent(event)
            }
        }
    }

    private func handleEvent(_ event: ChatEvent) {
        switch event {
        case .pairing(let phase):
            let wasPaired: Bool
            if case .paired = pairingPhase { wasPaired = true } else { wasPaired = false }
            pairingPhase = phase
            if case .paired = phase, !wasPaired, conversations.isEmpty, !isSyncing {
                Task { await self.refreshAfterPair() }
            }
        case .health(let health):
            connectionHealth = health
        case .conversation(let conversation):
            mergeConversations([conversation])
        case .message, .typing, .simCards:
            break
        }
    }

    private func refreshAfterPair() async {
        guard !isSyncing else { return }
        await connectAndLoad()
    }

    private func mergeConversations(_ incoming: [Conversation]) {
        var byID = Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) })
        for conv in incoming {
            byID[conv.id] = conv
        }
        conversations = byID.values.sorted { $0.lastMessageAt > $1.lastMessageAt }
    }
}
