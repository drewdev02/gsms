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
            guard !conversation.id.rawValue.isEmpty else { return }
            let isFrontmost = isWindowVisible && isFrontmostKey && selectedConversationID == conversation.id
            let mergedConv: Conversation
            if isFrontmost && conversation.unreadCount > 0 {
                mergedConv = Conversation(
                    id: conversation.id,
                    stableID: conversation.stableID,
                    title: conversation.title,
                    snippet: conversation.snippet,
                    lastMessageAt: conversation.lastMessageAt,
                    unreadCount: 0,
                    isMuted: conversation.isMuted,
                    isArchived: conversation.isArchived,
                    isRCS: conversation.isRCS,
                    isGroup: conversation.isGroup,
                    avatarHexColor: conversation.avatarHexColor,
                    defaultOutgoingParticipantID: conversation.defaultOutgoingParticipantID,
                    latestMessageID: conversation.latestMessageID,
                    participants: conversation.participants,
                    simNumber: conversation.simNumber
                )
                Task {
                    await self.markConversationReadIfNeeded(
                        conversation.id,
                        explicitMessageID: conversation.latestMessageID
                    )
                }
            } else {
                mergedConv = conversation
            }
            conversationsModel.merge([mergedConv])
            scheduleSnapshotSave()
        case .message(let message, let isOld):
            guard !message.conversationID.rawValue.isEmpty, !message.id.rawValue.isEmpty else { return }
            handleIncomingMessage(message, isOld: isOld)
        case .typing(let typing):
            guard !typing.conversationID.rawValue.isEmpty else { return }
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
        if case .paired = phase, !wasPaired, !hasCompletedInitialSync {
            Task {
                await self.connectAndLoad()
                await self.refreshContacts()
            }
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
            if case .paired = pairingPhase, !isSyncing && !isReconnecting {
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
        guard !silentRenewalAttempted, !isReauthenticating,
            let renewer = activeSessionRenewer,
            let refresher = backend as? any SessionRefreshingBackend
        else {
            return
        }
        setSilentRenewalAttempted(true)
        renewalTask?.cancel()
        renewalTask = Task { [weak self] in
            guard let self else { return }
            defer { self.renewalTask = nil }
            do {
                let cookies = try await renewer.renewGoogleCookies(timeout: .seconds(12))
                guard !Task.isCancelled, case .paired = self.pairingPhase else { return }
                try await refresher.refreshCookiesAndReconnect(cookies: cookies)
            } catch {
                guard !Task.isCancelled, case .paired = self.pairingPhase else { return }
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
        let isMutedOrArchived = (conv?.isMuted ?? false) || (conv?.isArchived ?? false)
        let isFrontmost = isWindowVisible && isFrontmostKey && selectedConversationID == message.conversationID
        if isFrontmost && !isOld && !message.isOutgoing && !message.isTombstone {
            Task {
                await self.markConversationReadIfNeeded(message.conversationID, explicitMessageID: message.id)
            }
        }
        var detectedOTP: OTPDetection?
        if !isOld && !message.isOutgoing && !message.isTombstone && !isMutedOrArchived,
            let otp = OTPDetector.detect(in: message.body)
        {
            detectedOTP = otp
            handleDetectedOTP(otp, isFrontmost: isFrontmost)
        }
        let candidate = NotificationCandidate(
            message: message,
            conversationTitle: conv?.title ?? message.senderName,
            isOld: isOld,
            isMuted: isMutedOrArchived,
            isConversationActiveAndFrontmost: isFrontmost,
            otpCode: detectedOTP?.code,
            playSound: preferences.soundOnNotification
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
