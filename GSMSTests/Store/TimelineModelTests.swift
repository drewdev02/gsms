import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct TimelineModelTests {
    @Test @MainActor func optimisticSendReconcilesInPlaceAndFailureStaysIsolated() {
        let model = TimelineModel()
        let convID = ConversationID(rawValue: "c-1")

        let pending1 = model.beginOptimisticSend(
            conversationID: convID,
            text: "First",
            temporaryID: "t-1",
            participantID: "me",
            replyToMessageID: nil,
            sentAt: Date(timeIntervalSince1970: 10)
        )
        _ = model.beginOptimisticSend(
            conversationID: convID,
            text: "Second",
            temporaryID: "t-2",
            participantID: "me",
            replyToMessageID: nil,
            sentAt: Date(timeIntervalSince1970: 11)
        )
        #expect(pending1.status == .sending)
        #expect(model.messages(for: convID).count == 2)

        let serverEcho = Message(
            id: MessageID(rawValue: "srv-1"),
            temporaryID: "t-1",
            conversationID: convID,
            senderName: "Me",
            participantID: "me",
            isOutgoing: true,
            body: "First",
            sentAt: Date(timeIntervalSince1970: 10),
            status: .sent
        )
        model.reconcileIncomingMessage(serverEcho)

        let itemsAfterEcho = model.messages(for: convID)
        #expect(itemsAfterEcho.count == 2)
        #expect(itemsAfterEcho.first?.id == MessageID(rawValue: "srv-1"))
        #expect(itemsAfterEcho.first?.status == .sent)

        model.markSendFailed(temporaryID: "t-2", in: convID, reason: "Phone offline")
        let itemsAfterFail = model.messages(for: convID)
        #expect(itemsAfterFail[0].status == .sent)
        #expect(itemsAfterFail[1].status == .failed)
        #expect(itemsAfterFail[1].failureReason == "Phone offline")
    }

    @Test @MainActor func typingIndicatorExpiresAutomaticallyAfterTTL() async throws {
        let model = TimelineModel()
        let convID = ConversationID(rawValue: "c-1")

        model.recordTyping(
            TypingEvent(conversationID: convID, participantNumber: "+15551234567", isTyping: true),
            ttl: .milliseconds(35)
        )
        #expect(model.typingParticipant(for: convID) == "+15551234567")

        try await Task.sleep(for: .milliseconds(70))
        #expect(model.typingParticipant(for: convID) == nil)
    }

    @Test @MainActor func draftsModelTracksPerConversationTextReplyAndSIM() {
        let drafts = DraftsModel()
        let c1 = ConversationID(rawValue: "c-1")
        let c2 = ConversationID(rawValue: "c-2")

        drafts.setText("Hello", for: c1)
        drafts.setReply(MessageID(rawValue: "m-9"), for: c1)
        drafts.setSIM(2, for: c1)

        #expect(drafts.draft(for: c1).text == "Hello")
        #expect(drafts.draft(for: c1).replyToMessageID == MessageID(rawValue: "m-9"))
        #expect(drafts.draft(for: c1).selectedSIMNumber == 2)
        #expect(drafts.draft(for: c2).text.isEmpty)

        drafts.clearSentDraft(for: c1)
        #expect(drafts.draft(for: c1).text.isEmpty)
        #expect(drafts.draft(for: c1).replyToMessageID == nil)
        #expect(drafts.draft(for: c1).selectedSIMNumber == 2)
    }

    @Test @MainActor func deduplicatesWhenServerEchoMeetsPageFetchWithoutTempID() {
        let model = TimelineModel()
        let convID = ConversationID(rawValue: "c-dup")

        _ = model.beginOptimisticSend(
            conversationID: convID,
            text: "Hello",
            temporaryID: "t-dup",
            participantID: "me",
            replyToMessageID: nil,
            sentAt: Date(timeIntervalSince1970: 100)
        )
        let echo = Message(
            id: MessageID(rawValue: "srv-dup"),
            temporaryID: "t-dup",
            conversationID: convID,
            senderName: "Me",
            participantID: "me",
            isOutgoing: true,
            body: "Hello",
            sentAt: Date(timeIntervalSince1970: 100),
            status: .sent
        )
        model.reconcileIncomingMessage(echo)

        let duplicateWithoutTempID = Message(
            id: MessageID(rawValue: "srv-dup"),
            temporaryID: nil,
            conversationID: convID,
            senderName: "Me",
            participantID: "me",
            isOutgoing: true,
            body: "Hello",
            sentAt: Date(timeIntervalSince1970: 101),
            status: .delivered
        )
        model.reconcileIncomingMessage(duplicateWithoutTempID)

        let rendered = model.messages(for: convID)
        #expect(rendered.count == 1)
        #expect(rendered.first?.id == MessageID(rawValue: "srv-dup"))
        #expect(rendered.first?.status == .delivered)
    }

    @Test @MainActor func clearTypingCancelsPriorTimerBeforeReTyping() async throws {
        let model = TimelineModel()
        let convID = ConversationID(rawValue: "c-typing")

        model.recordTyping(
            TypingEvent(conversationID: convID, participantNumber: "+15551234567", isTyping: true),
            ttl: .milliseconds(40)
        )
        model.clearTypingIfExpired(for: convID)
        model.recordTyping(
            TypingEvent(conversationID: convID, participantNumber: "+15551234567", isTyping: true),
            ttl: .milliseconds(300)
        )

        try await Task.sleep(for: .milliseconds(70))
        #expect(model.typingParticipant(for: convID) == "+15551234567")
    }

    @Test @MainActor func hydrateMarksInterruptedSendingFailedAndReplacePreservesOlderPages() {
        let model = TimelineModel()
        let convID = ConversationID(rawValue: "c-hist")
        let interrupted = Message(
            id: MessageID(rawValue: "tmp-old"),
            temporaryID: "tmp-old",
            conversationID: convID,
            senderName: "Me",
            isOutgoing: true,
            body: "In flight",
            sentAt: Date(timeIntervalSince1970: 50),
            status: .sending
        )
        model.hydrate([convID: [interrupted]])
        let hydrated = model.messages(for: convID)
        #expect(hydrated.first?.status == .failed)
        #expect(hydrated.first?.failureReason != nil)

        let older = Message(
            id: MessageID(rawValue: "m-old"),
            conversationID: convID,
            senderName: "Alex",
            isOutgoing: false,
            body: "Old page",
            sentAt: Date(timeIntervalSince1970: 10),
            status: .delivered
        )
        let newer = Message(
            id: MessageID(rawValue: "m-new"),
            conversationID: convID,
            senderName: "Alex",
            isOutgoing: false,
            body: "Page 1",
            sentAt: Date(timeIntervalSince1970: 200),
            status: .delivered
        )
        model.prependPage(
            MessagesPage(
                messages: [older],
                nextCursor: MessageCursor(lastItemID: "m-old", lastItemTimestamp: 10)
            ),
            for: convID
        )
        model.replaceFirstPage(MessagesPage(messages: [newer], nextCursor: nil), for: convID)
        let combined = model.messages(for: convID)
        #expect(combined.contains { $0.id == older.id })
        #expect(combined.contains { $0.id == newer.id })
    }
}
