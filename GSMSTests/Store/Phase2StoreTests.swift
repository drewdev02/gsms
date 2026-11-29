import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class RecordingPasteboard: PasteboardWriting {
    private(set) var copiedStrings: [String] = []
    private(set) var currentString: String?

    func setString(_ value: String) {
        copiedStrings.append(value)
        currentString = value
    }

    func clearIfCurrentMatches(_ expected: String) {
        if currentString == expected {
            currentString = nil
        }
    }
}

struct Phase2StoreTests {
    @Test @MainActor func appPreferencesPersistsAcrossInstancesAndResetsCleanly() {
        let suite = "com.gsms.tests.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.appearanceMode = .dark
        prefs.messageDensity = .compact
        prefs.fontScale = 1.25
        prefs.showLinkPreviews = false
        prefs.autoCopyOTP = false
        prefs.autoCopyOTPWhileFrontmost = true
        prefs.otpClipboardClearDelaySeconds = 60
        prefs.showMenuBarItem = false
        prefs.globalHotKeyEnabled = false
        prefs.hideWindowOnClose = false
        prefs.soundOnNotification = false

        let reloaded = AppPreferences(defaults: defaults)
        #expect(reloaded.appearanceMode == .dark)
        #expect(reloaded.messageDensity == .compact)
        #expect(reloaded.fontScale == 1.25)
        #expect(!reloaded.showLinkPreviews)
        #expect(!reloaded.autoCopyOTP)
        #expect(reloaded.autoCopyOTPWhileFrontmost)
        #expect(reloaded.otpClipboardClearDelaySeconds == 60)
        #expect(!reloaded.showMenuBarItem)
        #expect(!reloaded.globalHotKeyEnabled)
        #expect(!reloaded.hideWindowOnClose)
        #expect(!reloaded.soundOnNotification)

        reloaded.resetToDefaults()
        #expect(reloaded.appearanceMode == .system)
        #expect(reloaded.autoCopyOTP)
        #expect(!reloaded.autoCopyOTPWhileFrontmost)
    }

    @Test @MainActor func draftsModelStoresRemovesAndClearsAttachmentsPerConversation() {
        let drafts = DraftsModel()
        let c1 = ConversationID(rawValue: "c-1")
        let c2 = ConversationID(rawValue: "c-2")
        let clip = OutgoingAttachment(
            fileName: "photo.png",
            mimeType: "image/png",
            data: Data([0x89, 0x50]),
            kind: .image
        )

        drafts.setSIM(2, for: c1)
        drafts.addAttachment(clip, for: c1)
        #expect(drafts.attachments(for: c1) == [clip])
        #expect(drafts.attachments(for: c2).isEmpty)

        drafts.clearSentDraft(for: c1)
        #expect(drafts.attachments(for: c1).isEmpty)
        #expect(drafts.draft(for: c1).selectedSIMNumber == 2)
    }

    @Test @MainActor func toggleReactionAndDeleteMessageUpdateTimelineAndBackend() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)
        let demo1 = ConversationID(rawValue: "demo-1")

        await store.start()
        await store.selectConversation(demo1)
        try await Task.sleep(for: .milliseconds(25))

        guard let target = store.timelineModel.messages(for: demo1).last else {
            Issue.record("Expected loaded demo message")
            return
        }

        await store.toggleReaction("👍", on: target)
        let reacted = store.timelineModel.messages(for: demo1).first { $0.id == target.id }
        #expect(reacted?.reactions.contains { $0.emoji == "👍" } == true)
        let sentReactions = await backend.recordedReactions
        #expect(sentReactions.last?.emoji == "👍")
        #expect(sentReactions.last?.action == .add)

        if let updatedTarget = reacted {
            await store.toggleReaction("👍", on: updatedTarget)
            let removed = store.timelineModel.messages(for: demo1).first { $0.id == target.id }
            #expect(removed?.reactions.contains { $0.emoji == "👍" } == false)
        }

        await store.deleteMessage(target)
        #expect(store.timelineModel.messages(for: demo1).allSatisfy { $0.id != target.id })
        let deletedIDs = await backend.deletedMessageIDs
        #expect(deletedIDs.contains(target.id))
    }

    @Test @MainActor func otpAutoCopyGuardsBacklogOutgoingMutedAndFrontmostState() async throws {
        let suite = "com.gsms.tests.otp.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.autoCopyOTP = true
        prefs.autoCopyOTPWhileFrontmost = false

        let pasteboard = RecordingPasteboard()
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend, preferences: prefs, pasteboard: pasteboard)

        await store.start()
        await store.selectConversation(ConversationID(rawValue: "demo-1"))
        store.windowVisibilityChanged(true)
        store.appFocusChanged(true)
        try await Task.sleep(for: .milliseconds(25))

        let backlog = Self.otpMsg(id: "otp-old", convID: "demo-2", outgoing: false, body: "Your code is 111222")
        let outgoing = Self.otpMsg(id: "otp-out", convID: "demo-2", outgoing: true, body: "Your code is 222333")
        let muted = Self.otpMsg(id: "otp-muted", convID: "demo-3", outgoing: false, body: "Your code is 333444")
        let frontmost = Self.otpMsg(id: "otp-fg", convID: "demo-1", outgoing: false, body: "Your code is 444555")
        let liveBG = Self.otpMsg(id: "otp-live", convID: "demo-2", outgoing: false, body: "Your code is 482910")

        await backend.emit(.message(backlog, isOld: true))
        await backend.emit(.message(outgoing, isOld: false))
        await backend.emit(.message(muted, isOld: false))
        await backend.emit(.message(frontmost, isOld: false))
        try await Task.sleep(for: .milliseconds(30))
        #expect(pasteboard.copiedStrings.isEmpty)

        await backend.emit(.message(liveBG, isOld: false))
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.latestOTP?.code == "482910")
        #expect(pasteboard.copiedStrings == ["482910"])
    }

    @Test @MainActor func failedAttachmentSendHydrateAndRetryPreserveAttachments() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        await backend.setNextSendError(PairingFailure.transport("Offline"))
        let store = ChatStore(backend: backend)
        await store.start()
        let demo1 = ConversationID(rawValue: "demo-1")
        await store.selectConversation(demo1)

        let clip = OutgoingAttachment(
            fileName: "receipt.png",
            mimeType: "image/png",
            data: Data([0x89, 0x50, 0x4E, 0x47]),
            kind: .image
        )
        store.draftsModel.addAttachment(clip, for: demo1)
        await store.sendCurrentDraft()

        let failed = try #require(store.timelineModel.messages(for: demo1).last { $0.status == .failed })
        #expect(failed.attachments.count == 1)

        await store.retryMessage(failed)
        let retriedRequest = await backend.sentRequests.last
        #expect(retriedRequest?.attachments.count == 1)
        #expect(retriedRequest?.attachments.first?.fileName == "receipt.png")
    }

    @Test @MainActor func clearMediaCacheInvalidatesMemoryAndDiskAttachmentURLs() async throws {
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-cache-clear-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let cache = MediaCacheStore(directoryURL: cacheDir)
        let store = ChatStore(backend: FakeBackend(initiallyPaired: true), mediaCacheStore: cache)
        let attachment = Attachment(
            id: "att-inline",
            kind: .image,
            fileName: "img.png",
            mimeType: "image/png",
            source: .inline(Data([0x89, 0x50, 0x4E, 0x47]))
        )

        let firstURL = try #require(await store.loadAttachmentURL(for: attachment))
        #expect(FileManager.default.fileExists(atPath: firstURL.path))

        try? FileManager.default.removeItem(at: firstURL)
        let reloaded = try #require(await store.loadAttachmentURL(for: attachment))
        #expect(FileManager.default.fileExists(atPath: reloaded.path))

        await store.clearMediaCache()
        #expect(store.timelineModel.cachedAttachmentURL(forKey: attachment.id) == nil)
    }

    @Test @MainActor func otpExpiryClearsPasteboardAndLatestOTPAfterDelay() async throws {
        let suite = "com.gsms.tests.otpexpiry.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.otpClipboardClearDelaySeconds = 1
        let pasteboard = RecordingPasteboard()
        let store = ChatStore(backend: FakeBackend(initiallyPaired: true), preferences: prefs, pasteboard: pasteboard)
        store.otpClearDelayOverride = .milliseconds(25)

        store.copyOTPToPasteboard("991122")
        #expect(pasteboard.currentString == "991122")
        #expect(store.latestOTP?.code == "991122")

        try await Task.sleep(for: .milliseconds(80))
        #expect(pasteboard.currentString == nil)
        #expect(store.latestOTP == nil)
        #expect(!store.otpBannerVisible)
    }

    @Test @MainActor func forwardAndQuickReplyDispatchAndResolveParticipantIDFallback() async throws {
        let conv = Conversation(
            id: ConversationID(rawValue: "c-real"),
            title: "Group",
            snippet: "",
            lastMessageAt: Date(),
            unreadCount: 0,
            isMuted: false,
            isArchived: false,
            isRCS: true,
            isGroup: true,
            defaultOutgoingParticipantID: nil,
            participants: [
                Participant(
                    id: ParticipantID(rawValue: "real-me-7"),
                    name: "Me",
                    formattedNumber: "+15550000",
                    normalizedNumber: "+15550000",
                    isMe: true,
                    isVisible: false
                ),
            ]
        )
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)
        store.conversationsModel.merge([conv])

        await store.sendQuickReply(text: "Quick hello", to: conv.id)
        let sent = await backend.sentRequests.last
        #expect(sent?.participantID == "real-me-7")
        #expect(sent?.text == "Quick hello")
        #expect(store.resolvedMyParticipantID(for: conv.id) == "real-me-7")

        let sourceMsg = Message(
            id: MessageID(rawValue: "src-1"),
            conversationID: ConversationID(rawValue: "other"),
            senderName: "Bob",
            isOutgoing: false,
            body: "Forward payload",
            sentAt: Date(),
            status: .delivered
        )
        await store.forwardMessage(sourceMsg, to: conv.id)
        let forwarded = await backend.sentRequests.last
        #expect(forwarded?.conversationID == conv.id)
        #expect(forwarded?.text == "Forward payload")
    }

    private static func otpMsg(id: String, convID: String, outgoing: Bool, body: String) -> Message {
        Message(
            id: MessageID(rawValue: id),
            conversationID: ConversationID(rawValue: convID),
            senderName: "Service",
            isOutgoing: outgoing,
            body: body,
            sentAt: Date(),
            status: .delivered
        )
    }
}
