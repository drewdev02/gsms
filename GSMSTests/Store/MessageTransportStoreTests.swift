import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
struct MessageTransportStoreTests {
    private static let demo1 = ConversationID(rawValue: "demo-1")
    private static let sentAt = Date(timeIntervalSince1970: 1_700_000_000)

    private static func message(
        id: String,
        temporaryID: String? = nil,
        transport: MessageTransport?,
        body: String = "Hi",
        status: MessageStatus = .sent
    ) -> Message {
        Message(
            id: MessageID(rawValue: id),
            temporaryID: temporaryID,
            conversationID: demo1,
            senderName: "Me",
            participantID: "me-1",
            isOutgoing: true,
            body: body,
            sentAt: sentAt,
            status: status,
            transport: transport
        )
    }

    @Test @MainActor func reconcileKeepsKnownTransportWhenTheEchoHasNone() {
        let model = TimelineModel()
        model.reconcileIncomingMessage(Self.message(id: "srv-1", transport: .rcs))
        model.reconcileIncomingMessage(Self.message(id: "srv-1", transport: nil, body: "Edited echo"))
        #expect(model.messages(for: Self.demo1).first?.transport == .rcs)
        #expect(model.messages(for: Self.demo1).first?.body == "Edited echo")
    }

    @Test @MainActor func reconcileTakesTheTransportOfAPlaceholderMatchedByTemporaryID() {
        let model = TimelineModel()
        model.beginOptimisticSend(
            conversationID: Self.demo1,
            text: "Hi",
            temporaryID: "tmp-1",
            participantID: "me-1",
            replyToMessageID: nil,
            sentAt: Self.sentAt
        )
        model.reconcileIncomingMessage(Self.message(id: "srv-9", temporaryID: "tmp-1", transport: .sms))
        #expect(model.messages(for: Self.demo1).count == 1)
        #expect(model.messages(for: Self.demo1).first?.transport == .sms)
    }

    @Test @MainActor func hydrateMarkFailedReactionAndFirstPageKeepTransport() throws {
        let model = TimelineModel()
        let known = Self.message(id: "m-1", transport: .mms)
        let pending = Self.message(id: "tmp-2", temporaryID: "tmp-2", transport: .rcs, status: .sending)
        let failedID = MessageID(rawValue: "tmp-2")
        let knownID = MessageID(rawValue: "m-1")
        func transport(of id: MessageID) -> MessageTransport? {
            model.messages(for: Self.demo1).first { $0.id == id }?.transport
        }

        model.hydrate([Self.demo1: [known, pending]])
        #expect(transport(of: knownID) == .mms)
        #expect(transport(of: failedID) == .rcs)
        #expect(model.messages(for: Self.demo1).first { $0.id == failedID }?.status == .failed)

        model.markSendFailed(temporaryID: "tmp-2", in: Self.demo1, reason: "Offline")
        #expect(transport(of: failedID) == .rcs)

        model.applyReaction("👍", action: .add, participantID: "p-1", to: failedID, in: Self.demo1)
        #expect(transport(of: failedID) == .rcs)

        model.replaceFirstPage(
            MessagesPage(messages: [Self.message(id: "m-1", transport: nil)], nextCursor: nil),
            for: Self.demo1
        )
        #expect(transport(of: knownID) == .mms)
    }

    @Test @MainActor func retryReusesTheForceRCSOfTheOriginalSend() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        await backend.setNextSendError(PairingFailure.transport("Offline"))
        let store = ChatStore(backend: backend)
        await store.start()
        await store.selectConversation(Self.demo1)

        store.draftsModel.setText("Force RCS", for: Self.demo1)
        await store.sendCurrentDraft(forceRCS: true)
        let failed = try #require(store.timelineModel.messages(for: Self.demo1).last { $0.status == .failed })

        await store.retryMessage(failed)
        let retried = try #require(await backend.sentRequests.last)
        #expect(retried.text == "Force RCS")
        #expect(retried.forceRCS)
        // The retry succeeded, so its remembered value is cleared like any other successful send.
        #expect(store.outgoingForceRCS.isEmpty)
    }

    @Test @MainActor func successfulSendClearsTheRememberedForceRCS() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)
        await store.start()
        await store.selectConversation(Self.demo1)

        store.draftsModel.setText("Delivered", for: Self.demo1)
        await store.sendCurrentDraft(forceRCS: true)
        #expect(store.outgoingForceRCS.isEmpty)
    }

    @Test @MainActor func retryOfAMessageWithUnknownHistoryLetsThePhoneChoose() async {
        let backend = FakeBackend(initiallyPaired: true)
        let store = ChatStore(backend: backend)
        await store.start()
        await store.selectConversation(Self.demo1)

        // Simulates a failed send from an earlier launch, whose forceRCS was not kept.
        await store.retryMessage(Self.message(id: "old-1", temporaryID: "old-1", transport: nil, status: .failed))
        let retried = await backend.sentRequests.last
        #expect(retried?.forceRCS == false)
    }

    @Test @MainActor func signOutForgetsRememberedForceRCS() async {
        let store = ChatStore(backend: FakeBackend(initiallyPaired: true))
        store.outgoingForceRCS["tmp-x"] = true
        await store.signOut()
        #expect(store.outgoingForceRCS.isEmpty)
    }
}
