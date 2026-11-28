import Foundation
import GSMSData
import GSMSDomain
import OSLog

extension ChatStore {
    func handleEvent(_ event: ChatEvent) {
        switch event {
        case .pairing(let phase):
            handlePairingEvent(phase)
        case .health(let health):
            handleHealthEvent(health)
        case .conversation(let conversation):
            conversationsModel.merge([conversation])
            scheduleSnapshotSave()
        case .message(let message, let isOld):
            handleIncomingMessage(message, isOld: isOld)
        case .typing(let typing):
            timelineModel.recordTyping(typing)
        case .simCards(let cards):
            connectionModel.updateSIMCards(cards)
            scheduleSnapshotSave()
        }
    }

    private func handlePairingEvent(_ phase: PairingPhase) {
        let wasPaired: Bool
        if case .paired = pairingPhase { wasPaired = true } else { wasPaired = false }
        applyPairingPhase(phase)
        if case .paired = phase, !wasPaired, conversationsModel.all.isEmpty, !isSyncing {
            Task { await self.connectAndLoad() }
        }
    }

    private func handleHealthEvent(_ health: ConnectionHealth) {
        connectionModel.updateHealth(health)
        connectionModel.updateActivityAssertion(windowVisible: isWindowVisible)

        switch health {
        case .connected:
            setSilentRenewalAttempted(false)
            connectionModel.cancelReconnect()
        case .phoneUnreachable, .disconnected:
            if case .paired = pairingPhase {
                connectionModel.scheduleReconnect { [weak self] in
                    await self?.reconnect()
                }
            }
        case .sessionExpired:
            connectionModel.cancelReconnect()
            attemptSilentRenewalIfNeeded()
        case .connecting, .reconnecting:
            break
        }
    }

    private func attemptSilentRenewalIfNeeded() {
        guard !silentRenewalAttempted,
              let renewer = activeSessionRenewer,
              let refresher = backend as? any SessionRefreshingBackend else {
            return
        }
        setSilentRenewalAttempted(true)
        Task { [weak self] in
            guard let self else { return }
            do {
                let cookies = try await renewer.renewGoogleCookies(timeout: .seconds(12))
                try await refresher.refreshCookiesAndReconnect(cookies: cookies)
            } catch {
                let safe = Redaction.scrub(error.localizedDescription)
                chatStoreLog.notice("Silent cookie renewal skipped/failed: \(safe, privacy: .public)")
                self.connectionModel.updateHealth(.sessionExpired)
                self.connectionModel.errorMessage = safe
            }
        }
    }

    private func handleIncomingMessage(_ message: Message, isOld: Bool) {
        timelineModel.reconcileIncomingMessage(message)
        if !message.isOutgoing {
            timelineModel.clearTypingIfExpired(for: message.conversationID)
        }
        let conv = conversationsModel.all.first { $0.id == message.conversationID }
        let isFrontmost = isWindowVisible && selectedConversationID == message.conversationID
        let candidate = NotificationCandidate(
            message: message,
            conversationTitle: conv?.title ?? message.senderName,
            isOld: isOld,
            isMuted: (conv?.isMuted ?? false) || (conv?.isArchived ?? false),
            isConversationActiveAndFrontmost: isFrontmost
        )
        if SystemNotifier.shouldDeliver(candidate) {
            onIncomingNotification?(message)
            if let notifier {
                Task { await notifier.notifyIfEligible(candidate) }
            }
        }
        scheduleSnapshotSave()
    }
}
