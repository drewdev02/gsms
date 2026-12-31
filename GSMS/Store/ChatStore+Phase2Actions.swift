import AppKit
import Foundation
import GSMSData
import GSMSDomain

@MainActor
protocol PasteboardWriting: AnyObject {
    func setString(_ value: String)
    func clearIfCurrentMatches(_ expected: String)
}

@MainActor
final class SystemPasteboardWriter: PasteboardWriting {
    private var lastChangeCount: Int?

    func setString(_ value: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value, forType: .string)
        lastChangeCount = board.changeCount
    }

    func clearIfCurrentMatches(_ expected: String) {
        let board = NSPasteboard.general
        guard let lastChangeCount,
              board.changeCount == lastChangeCount,
              board.string(forType: .string) == expected else {
            return
        }
        board.clearContents()
        self.lastChangeCount = nil
    }
}

extension ChatStore {
    /// The code behind the one-time code banner, for the menu bar and other readers that need the detection.
    var latestOTP: OTPDetection? {
        otpBanner.map { OTPDetection(code: $0.code, confidence: .high) }
    }

    var otpBannerVisible: Bool { otpBanner != nil }

    static func makeDefaultPreferences() -> AppPreferences {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let pid = ProcessInfo.processInfo.processIdentifier
            let ephemeral = UserDefaults(suiteName: "com.gsms.tests.shared.\(pid)")
            return AppPreferences(defaults: ephemeral ?? .standard)
        }
        return AppPreferences(defaults: .standard)
    }

    func buildLaunchSnapshot() -> LaunchSnapshot {
        let trimmedMessages = Dictionary(
            uniqueKeysWithValues: timelineModel.messagesByConversation.map { key, msgs in
                (key, Array(msgs.suffix(30)))
            }
        )
        return LaunchSnapshot(
            conversations: Array(conversationsModel.all.prefix(100)),
            messagesByConversation: trimmedMessages,
            simCards: connectionModel.simCards,
            drafts: draftsModel.draftsByConversation,
            pinnedConversationIDs: conversationsModel.pinnedIDs,
            unreadOverlayIDs: conversationsModel.unreadOverlayIDs,
            lastSelectedConversationID: selectedConversationID
        )
    }

    func resetPhase2OnSignOut() {
        clearOTPClipboardAndBanner()
    }

    func clearOTPClipboardAndBanner() {
        otpClearTask?.cancel()
        otpClearTask = nil
        otpHideTask?.cancel()
        otpHideTask = nil
        if let lastCopiedOTP {
            pasteboard.clearIfCurrentMatches(lastCopiedOTP)
        }
        lastCopiedOTP = nil
        setOTPBanner(nil)
    }

    func copyOTPToPasteboard(_ code: String) {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        pasteboard.setString(cleaned)
        lastCopiedOTP = cleaned
        otpHideTask?.cancel()
        otpHideTask = nil
        setOTPBanner(OTPBanner(code: cleaned, isCopied: true))

        otpClearTask?.cancel()
        let clearDelay = preferences.otpClipboardClearDelaySeconds
        let effectiveDelay: Duration? = if let otpClearDelayOverride {
            otpClearDelayOverride
        } else if clearDelay > 0 {
            .seconds(clearDelay)
        } else {
            nil
        }
        guard let effectiveDelay else { return }
        otpClearTask = Task { [weak self] in
            try? await Task.sleep(for: effectiveDelay)
            guard let self, !Task.isCancelled else { return }
            self.pasteboard.clearIfCurrentMatches(cleaned)
            if self.lastCopiedOTP == cleaned {
                self.lastCopiedOTP = nil
            }
            if self.otpBanner?.code == cleaned {
                self.setOTPBanner(nil)
            }
        }
    }

    func dismissOTPBanner() {
        otpHideTask?.cancel()
        otpHideTask = nil
        setOTPBanner(nil)
    }

    func resolvedMyParticipantID(for conversationID: ConversationID) -> String {
        let conv = conversationsModel.all.first { $0.id == conversationID }
        if let explicit = conv?.defaultOutgoingParticipantID, !explicit.isEmpty {
            return explicit
        }
        if let me = conv?.participants.first(where: \.isMe)?.id.rawValue, !me.isEmpty {
            return me
        }
        return "me-1"
    }

    func clearMediaCache() async {
        try? await mediaCacheStore?.clear()
        timelineModel.clearAttachmentURLCache()
    }

    func handleDetectedOTP(_ detection: OTPDetection, isFrontmost: Bool) {
        let shouldCopy = preferences.autoCopyOTP && (!isFrontmost || preferences.autoCopyOTPWhileFrontmost)
        if shouldCopy {
            copyOTPToPasteboard(detection.code)
        } else {
            showUncopiedOTP(detection.code)
        }
    }

    /// Shows a detected code the user has not copied. It hides itself after `uncopiedOTPHideDelay`.
    private func showUncopiedOTP(_ code: String) {
        let banner = OTPBanner(code: code, isCopied: false)
        setOTPBanner(banner)
        otpHideTask?.cancel()
        let delay = uncopiedOTPHideDelay
        otpHideTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            self.otpHideTask = nil
            if self.otpBanner == banner {
                self.setOTPBanner(nil)
            }
        }
    }

    func dispatchOutgoingMessage(
        text: String,
        attachments: [OutgoingAttachment],
        to conversationID: ConversationID,
        replyToMessageID: String?,
        forceRCS: Bool
    ) async {
        let tempID = UUID().uuidString.lowercased()
        let conv = conversationsModel.all.first { $0.id == conversationID }
        let participantID = resolvedMyParticipantID(for: conversationID)
        let defaultSIM = connectionModel.simCards.first(where: \.isDefault)?.simNumber
        let simNumber = draftsModel.draft(for: conversationID).selectedSIMNumber ?? conv?.simNumber ?? defaultSIM

        let optimisticAttachments = attachments.map { item in
            Attachment(
                id: item.id.uuidString.lowercased(),
                kind: item.kind,
                fileName: item.fileName,
                mimeType: item.mimeType,
                byteSize: Int64(item.data.count),
                source: .inline(item.data)
            )
        }
        timelineModel.beginOptimisticSend(
            conversationID: conversationID,
            text: text,
            temporaryID: tempID,
            participantID: participantID,
            replyToMessageID: replyToMessageID,
            attachments: optimisticAttachments
        )
        scheduleSnapshotSave()

        let request = SendMessageRequest(
            conversationID: conversationID,
            text: text,
            temporaryID: tempID,
            participantID: participantID,
            simNumber: simNumber,
            forceRCS: forceRCS,
            replyToMessageID: replyToMessageID,
            attachments: attachments
        )
        await dispatchSend(request)
    }

    func loadAttachmentURL(for attachment: Attachment) async -> URL? {
        if let existing = timelineModel.cachedAttachmentURL(forKey: attachment.id) {
            if FileManager.default.fileExists(atPath: existing.path) {
                return existing
            }
            timelineModel.removeCachedAttachmentURL(forKey: attachment.id)
        }
        let source = preferredReadableSource(for: attachment)
        switch source {
        case .inline(let data):
            return await persistAttachmentBytes(data, key: attachment.id, ext: attachment.preferredExtension)
        case .remote(let mediaID, let key, _):
            if let diskHit = await mediaCacheStore?.cachedURL(
                forKey: mediaID,
                fileExtension: attachment.preferredExtension
            ) {
                timelineModel.setCachedAttachmentURL(diskHit, forKey: attachment.id)
                return diskHit
            }
            do {
                let decrypted = try await backend.downloadMedia(mediaID: mediaID, decryptionKey: key)
                return await persistAttachmentBytes(
                    decrypted,
                    key: mediaID,
                    cacheKey: attachment.id,
                    ext: attachment.preferredExtension
                )
            } catch {
                let safe = Redaction.scrub(error.localizedDescription)
                chatStoreLog.warning("Attachment download failed: \(safe, privacy: .public)")
                return nil
            }
        case .unavailable:
            return nil
        }
    }

    func requestFullSizeImage(for message: Message, attachment: Attachment) async {
        guard let actionMessageID = attachment.actionMessageID, !actionMessageID.isEmpty else { return }
        do {
            try await backend.requestFullSizeImage(
                messageID: message.id.rawValue,
                actionMessageID: actionMessageID
            )
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func toggleReaction(_ emoji: String, on message: Message) async {
        let myParticipantID = resolvedMyParticipantID(for: message.conversationID)
        let alreadyAdded = message.reactions.contains {
            $0.emoji == emoji && $0.includes(participantID: myParticipantID)
        }
        let action: ReactionAction = alreadyAdded ? .remove : .add

        timelineModel.applyReaction(
            emoji,
            action: action,
            participantID: myParticipantID,
            to: message.id,
            in: message.conversationID
        )
        do {
            try await backend.sendReaction(messageID: message.id, emoji: emoji, action: action)
        } catch {
            let revertAction: ReactionAction = action == .add ? .remove : .add
            timelineModel.applyReaction(
                emoji,
                action: revertAction,
                participantID: myParticipantID,
                to: message.id,
                in: message.conversationID
            )
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func deleteMessage(_ message: Message) async {
        let isLocalPlaceholder = message.status == .sending
            || message.status == .failed
            || message.temporaryID == message.id.rawValue
        if isLocalPlaceholder {
            outgoingForceRCS.removeValue(forKey: message.temporaryID ?? message.id.rawValue)
            timelineModel.removeFailedMessage(id: message.id, in: message.conversationID)
            scheduleSnapshotSave()
            return
        }
        do {
            try await backend.deleteMessage(messageID: message.id)
            timelineModel.removeFailedMessage(id: message.id, in: message.conversationID)
            scheduleSnapshotSave()
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func forwardMessage(_ message: Message, to targetConversationID: ConversationID) async {
        var outgoingAttachments: [OutgoingAttachment] = []
        for attachment in message.attachments {
            if let url = await loadAttachmentURL(for: attachment),
               let data = try? Data(contentsOf: url) {
                outgoingAttachments.append(
                    OutgoingAttachment(
                        fileName: attachment.fileName,
                        mimeType: attachment.mimeType,
                        data: data,
                        kind: attachment.kind
                    )
                )
            }
        }
        let trimmed = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !outgoingAttachments.isEmpty else { return }

        await dispatchOutgoingMessage(
            text: trimmed,
            attachments: outgoingAttachments,
            to: targetConversationID,
            replyToMessageID: nil,
            forceRCS: conversationsModel.all.first { $0.id == targetConversationID }?.isRCS ?? false
        )
    }

    func sendQuickReply(text: String, to conversationID: ConversationID) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let conv = conversationsModel.all.first { $0.id == conversationID }
        await dispatchOutgoingMessage(
            text: trimmed,
            attachments: [],
            to: conversationID,
            replyToMessageID: nil,
            forceRCS: conv?.isRCS ?? false
        )
        await markConversationReadIfNeeded(conversationID)
    }

    func searchMatches(in conversationID: ConversationID, query: String) -> [MessageID] {
        timelineModel.searchMatches(in: conversationID, query: query)
    }

    private func preferredReadableSource(for attachment: Attachment) -> MediaLoadSource {
        switch attachment.source {
        case .inline, .remote:
            return attachment.source
        case .unavailable:
            return attachment.thumbnailSource ?? .unavailable
        }
    }

    private func persistAttachmentBytes(
        _ data: Data,
        key: String,
        cacheKey: String? = nil,
        ext: String
    ) async -> URL? {
        let lookupKey = cacheKey ?? key
        guard let mediaCacheStore,
              let savedURL = try? await mediaCacheStore.store(data: data, forKey: key, fileExtension: ext) else {
            return nil
        }
        timelineModel.setCachedAttachmentURL(savedURL, forKey: lookupKey)
        return savedURL
    }
}
