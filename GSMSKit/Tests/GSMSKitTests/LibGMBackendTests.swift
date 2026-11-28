import Foundation
import GMProto
import LibGM
import Testing
@testable import GSMSData
import GSMSDomain

struct LibGMBackendTests {
    @Test func mapsDetailedGaiaPairingFailureToDescriptiveTransportError() {
        let failure = LibGMBackend.mapPairingError(
            .gaiaPairingFailed(errorType: 1, errorCode: .clientAttestationMissing)
        )

        guard case .transport(let detail) = failure else {
            Issue.record("Expected transport failure with diagnostic detail, got \(failure)")
            return
        }
        #expect(detail.contains("CLIENT_ATTESTATION_MISSING"))
        #expect(detail.contains("type 1"))
    }

    @Test func preservesExplicitCancellationAsCancelledFailure() {
        #expect(LibGMBackend.mapPairingError(.pairingCancelled) == .cancelled)
        #expect(LibGMBackend.mapPairingError(.incorrectEmoji) == .incorrectEmoji)
        #expect(LibGMBackend.mapPairingError(.pairingTimeout) == .timedOut)
    }

    @Test func mapsFoldersSendOptionsAndSendMessageResponseFailures() throws {
        #expect(LibGMBackend.protoFolder(for: .inbox) == .inbox)
        #expect(LibGMBackend.protoFolder(for: .archived) == .archive)

        let domainRequest = SendMessageRequest(
            conversationID: ConversationID(rawValue: "conv-1"),
            text: "Hey",
            temporaryID: "tmp-1",
            participantID: "me-1",
            simNumber: 2,
            forceRCS: true,
            replyToMessageID: "msg-9"
        )
        let options = LibGMBackend.makeSendOptions(from: domainRequest)
        #expect(options.temporaryID == "tmp-1")
        #expect(options.participantID == "me-1")
        #expect(options.simPayload?.simnumber == 2)
        #expect(options.forceRCS)
        #expect(options.replyToMessageID == "msg-9")

        var okResp = Client_SendMessageResponse()
        okResp.status = .success
        try LibGMBackend.validateSendResponse(okResp)

        var errResp = Client_SendMessageResponse()
        errResp.status = .failure4
        #expect(throws: Error.self) {
            try LibGMBackend.validateSendResponse(errResp)
        }
    }

    @Test func nextCursorReturnsNilForEmptyCursorOrEmptyMessages() {
        var cursor = Client_Cursor()
        cursor.lastItemID = ""
        cursor.lastItemTimestamp = 123
        var respWithEmptyCursor = Client_ListMessagesResponse()
        respWithEmptyCursor.cursor = cursor
        #expect(LibGMBackend.nextCursor(from: respWithEmptyCursor, mappedCount: 10) == nil)

        var validCursor = Client_Cursor()
        validCursor.lastItemID = "cur-1"
        validCursor.lastItemTimestamp = 456
        var respWithZeroMessages = Client_ListMessagesResponse()
        respWithZeroMessages.cursor = validCursor
        #expect(LibGMBackend.nextCursor(from: respWithZeroMessages, mappedCount: 0) == nil)

        let valid = LibGMBackend.nextCursor(from: respWithZeroMessages, mappedCount: 15)
        #expect(valid?.lastItemID == "cur-1")
    }
}
