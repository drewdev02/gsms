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

    private static let tachyonClass =
        "type.googleapis.com/google.internal.communications.instantmessaging.v1.TachyonError"

    private static func permissionError(details: String) -> GMHTTPError {
        let message = "The caller does not have permission"
        var response = Authentication_ErrorResponse()
        response.type = 7
        response.message = message
        return .requestError(
            statusCode: 403,
            body: Data("[7,\"\(message)\",\(details)]".utf8),
            response: response
        )
    }

    @Test(arguments: ["49", "\"49\""])
    func mapsBotGuardErrorToAttestationRequired(code: String) {
        let error = Self.permissionError(details: "[[\"\(Self.tachyonClass)\",[\(code)]]]")
        #expect(error.tachyonErrorCode == 49)
        #expect(LibGMBackend.mapPairingStartError(error) == .attestationRequired)
    }

    @Test(arguments: [
        "null",
        "[]",
        "[[\"\(tachyonClass)\"]]",
        "[[\"\(tachyonClass)\",[1]]]",
        "[[\"type.googleapis.com/other\",[49]]]",
    ])
    func keepsOtherPermissionErrorsAsTransport(details: String) {
        let error = Self.permissionError(details: details)
        #expect(
            LibGMBackend.mapPairingStartError(error) == .transport("The caller does not have permission")
        )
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
