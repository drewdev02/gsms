import XCTest
import Crypto
import GMCrypto
import GMProto
@testable import LibGM

private final class SuccessfulURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": GMConstants.contentTypePBLite]
        )!
        let body = try! PBLite.marshal(Rpc_OutgoingRPCResponse())
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class LibGMTests: XCTestCase {
    func testJavaByteHashWrapsLikeInt32() {
        XCTAssertEqual(PairingSession.byteHash(Data(repeating: 0xff, count: 32)), -1824556543)
    }

    func testPairingEmojiV1PreservesProtocolOrder() {
        XCTAssertEqual(PairingEmojis.v1.first, "😅")
        XCTAssertEqual(PairingEmojis.v1.filter { $0 == "🍞" }.count, 1)
        XCTAssertEqual(Array(PairingEmojis.v1.suffix(14)), [
            "🍋‍🟩", "🐦‍🔥", "🐲", "🪅", "🦜", "🏺", "🗿", "🫐", "⛽", "🍱", "🥡", "🧋", "🍼", "📐",
        ])
    }

    func testBinaryHKDFInfoMatchesReferenceVector() {
        let output = HKDFHelper.deriveKey(
            inputKeyMaterial: Data((0..<32).map(UInt8.init)),
            salt: Data("UKEY2 v1 auth".utf8),
            info: Data([0xff, 0x00, 0x80, 0x01])
        )
        XCTAssertEqual(
            output.map { String(format: "%02x", $0) }.joined(),
            "ec2bba00ab7f7ee814829dcafee903e25c35ac201c74579097f931ec958b3491"
        )
    }

    func testSendMessageBuilderPopulatesProtocolIdentifiers() {
        var sim = Settings_SIMPayload()
        sim.simnumber = 1
        let request = GMSendMessageBuilder.make(
            conversationID: "conversation",
            messageInfo: [GMSendMessageBuilder.textInfo("hello")],
            options: GMSendMessageOptions(
                temporaryID: "A8E144D1-0F36-4690-B584-1148AC9C8DF3",
                participantID: "participant",
                simPayload: sim,
                forceRCS: true,
                replyToMessageID: "reply"
            )
        )

        XCTAssertEqual(request.tmpID, "a8e144d1-0f36-4690-b584-1148ac9c8df3")
        XCTAssertEqual(request.messagePayload.tmpID, request.tmpID)
        XCTAssertEqual(request.messagePayload.tmpID2, request.tmpID)
        XCTAssertEqual(request.messagePayload.conversationID, "conversation")
        XCTAssertEqual(request.messagePayload.participantID, "participant")
        XCTAssertEqual(request.messagePayload.messageInfo.first?.messageContent.content, "hello")
        XCTAssertEqual(request.simpayload.simnumber, 1)
        XCTAssertTrue(request.forceRcs)
        XCTAssertEqual(request.reply.messageID, "reply")
    }

    func testSessionRequestHasHardTimeout() async throws {
        let auth = AuthData()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SuccessfulURLProtocol.self]
        let http = GMHTTPClient(authData: auth, session: URLSession(configuration: config))
        let handler = SessionHandler(
            authData: auth,
            httpClient: http,
            configuration: GMClientConfiguration(requestSoftTimeout: 0.01, requestHardTimeout: 0.05)
        )

        do {
            let _: Client_IsBugleDefaultResponse = try await handler.sendRequest(action: .isBugleDefault)
            XCTFail("Expected hard timeout")
        } catch let error as SessionHandler.SessionError {
            XCTAssertEqual(error, .phoneNotResponding(timeout: 0.05))
        }
    }

    func testDisconnectCancelsPendingRequest() async throws {
        let auth = AuthData()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SuccessfulURLProtocol.self]
        let http = GMHTTPClient(authData: auth, session: URLSession(configuration: config))
        let handler = SessionHandler(
            authData: auth,
            httpClient: http,
            configuration: GMClientConfiguration(requestHardTimeout: 10)
        )
        let request = Task { () throws -> Client_IsBugleDefaultResponse in
            try await handler.sendRequest(action: .isBugleDefault)
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        await handler.cancelAllResponseWaiters()

        do {
            _ = try await request.value
            XCTFail("Expected disconnect cancellation")
        } catch let error as SessionHandler.SessionError {
            XCTAssertEqual(error, .connectionClosed)
        }
    }

    func testFileStoreUsesRestrictivePermissions() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-gmessages-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AuthDataStore(directoryURL: directory)
        try await store.save(AuthData())

        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: store.filePath)
        XCTAssertEqual((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        XCTAssertEqual((fileAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testStableConversationIdentityPrefersRCSGroupID() {
        var nested = Conversations_SomeKindOfGroupID.NestedID()
        nested.id = "group-id"
        nested.conferenceUri = "sip:group@example.invalid"
        var group = Conversations_SomeKindOfGroupID()
        group.nestedID = nested
        var conversation = Conversations_Conversation()
        conversation.someKindOfGroupID = group

        let identity = GMStableConversationIdentity.make(conversation: conversation)
        XCTAssertEqual(identity.stableID, "rcs:group-id")
        XCTAssertEqual(identity.rcsConferenceURI, "sip:group@example.invalid")
    }

    func testIncomingMediaSourceSelection() {
        var inline = Conversations_MediaContent()
        inline.mediaData = Data([1, 2, 3])
        XCTAssertEqual(inline.incomingSource, .inline(Data([1, 2, 3])))

        var thumbnail = Conversations_MediaContent()
        thumbnail.thumbnailMediaID = "thumbnail"
        thumbnail.thumbnailDecryptionKey = Data([4, 5])
        XCTAssertEqual(
            thumbnail.incomingSource,
            .thumbnail(mediaID: "thumbnail", decryptionKey: Data([4, 5]), needsFullSizeRequest: true)
        )
    }

    func testGaiaDeviceSwitcherRoundTrip() async {
        let client = await GMClient()

        await client.setGaiaDeviceSwitcher(7)
        let value = await client.getGaiaDeviceSwitcher()

        XCTAssertEqual(value, 7)
    }

    func testConnectBackgroundRequiresLogin() async {
        let client = await GMClient()

        do {
            try await client.connectBackground()
            XCTFail("Expected connectBackground to throw when not logged in")
        } catch let error as GMClientError {
            XCTAssertEqual(error, .notLoggedIn)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testBotGuardTokenEncodesAsSignInGaiaField39() throws {
        let token = BotGuardToken(snapshot: "snap", salt: "SALT", isRetry: true, userAgent: "WebKit")
        var inner = Authentication_SignInGaiaRequest.Inner()
        inner.botGuardToken = token.proto

        let data = try PBLite.marshal(inner)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [Any])
        XCTAssertEqual(fields.count, 39)
        let encoded = try XCTUnwrap(fields[38] as? [Any])
        XCTAssertEqual(encoded as NSArray, ["snap", Data("SALT".utf8).base64EncodedString(), 1, 1] as NSArray)

        XCTAssertEqual(token.headerOverrides["user-agent"], "WebKit")
        XCTAssertEqual(token.headerOverrides["sec-ch-ua"], .some(nil))
    }

    func testGaiaPairingRequestContainerPopulatesPrivateAPIConfirmationOnClientFinished() throws {
        var session = PairingSession(destRegID: UUID().uuidString.lowercased())
        let (initData, finishData) = try session.preparePayloads()

        let initContainer = GMClient.buildGaiaPairingRequestContainer(
            session: session,
            action: .createGaiaPairingClientInit,
            data: initData
        )
        XCTAssertEqual(initContainer.proposedVerificationCodeVersion, 1)
        XCTAssertEqual(initContainer.proposedKeyDerivationVersion, 1)
        XCTAssertTrue(initContainer.privateAPIConfirmation.isEmpty)

        let finishContainer = GMClient.buildGaiaPairingRequestContainer(
            session: session,
            action: .createGaiaPairingClientFinished,
            data: finishData
        )
        XCTAssertEqual(finishContainer.privateAPIConfirmation, GMConstants.privateAPIConfirmation)
        XCTAssertFalse(finishContainer.privateAPIConfirmation.isEmpty)
        XCTAssertEqual(finishContainer.proposedVerificationCodeVersion, 0)

        let roundTripped = try Authentication_GaiaPairingRequestContainer(
            serializedBytes: finishContainer.serializedData()
        )
        XCTAssertEqual(roundTripped.privateAPIConfirmation, GMConstants.privateAPIConfirmation)
    }

    func testGaiaPairingFinishErrorPreservesDetailedErrorCode() {
        XCTAssertEqual(Authentication_GaiaPairingErrorCode(rawValue: 32), .clientAttestationMissing)
        XCTAssertEqual(Authentication_GaiaPairingErrorCode(rawValue: 33), .clientAttestationMismatch)
        XCTAssertEqual(
            Authentication_GaiaPairingErrorCode(rawValue: 34),
            .siResponseFromUnexpectedPhoneRegistrationID
        )
        XCTAssertEqual(Authentication_GaiaPairingErrorCode(rawValue: 35), .clientAttestationRevisionMismatch)

        var attestationMissing = Authentication_GaiaPairingResponseContainer()
        attestationMissing.finishErrorType = 1
        attestationMissing.finishErrorCode = .clientAttestationMissing
        XCTAssertEqual(
            GMClient.mapFinishPairingResponseError(attestationMissing),
            .gaiaPairingFailed(errorType: 1, errorCode: .clientAttestationMissing)
        )

        var phoneBusy = Authentication_GaiaPairingResponseContainer()
        phoneBusy.finishErrorType = 2
        phoneBusy.finishErrorCode = .phoneNotAwaitingConfirmation
        XCTAssertEqual(
            GMClient.mapFinishPairingResponseError(phoneBusy),
            .gaiaPairingFailed(errorType: 2, errorCode: .phoneNotAwaitingConfirmation)
        )

        var cancelled = Authentication_GaiaPairingResponseContainer()
        cancelled.finishErrorType = 1
        cancelled.finishErrorCode = .userCanceledVerification
        XCTAssertEqual(GMClient.mapFinishPairingResponseError(cancelled), .pairingCancelled)
    }

    func testProcessServerInitPadsShortPublicKeyCoordinates() throws {
        var session = PairingSession(destRegID: UUID().uuidString.lowercased())
        _ = try session.preparePayloads()

        // Generate a server key whose x or y coordinate starts with 0x00, then strip leading zeros.
        var candidateKey = P256.KeyAgreement.PrivateKey()
        for _ in 0..<2048 {
            let raw = candidateKey.publicKey.x963Representation
            if raw[1] == 0 || raw[33] == 0 {
                break
            }
            candidateKey = P256.KeyAgreement.PrivateKey()
        }
        let raw = candidateKey.publicKey.x963Representation
        var xData = Data(raw[1..<33])
        var yData = Data(raw[33..<65])
        while xData.first == 0 && xData.count > 1 { xData.removeFirst() }
        while yData.first == 0 && yData.count > 1 { yData.removeFirst() }

        var ecKey = Ukey_EcP256PublicKey()
        ecKey.x = xData
        ecKey.y = yData
        var pubKey = Ukey_GenericPublicKey()
        pubKey.type = .ecP256
        pubKey.ecP256PublicKey = ecKey

        var serverInitPayload = Ukey_Ukey2ServerInit()
        serverInitPayload.version = 1
        serverInitPayload.random = Data(repeating: 0x11, count: 32)
        serverInitPayload.handshakeCipher = .p256Sha512
        serverInitPayload.publicKey = pubKey

        var ukeyMsg = Ukey_Ukey2Message()
        ukeyMsg.messageType = .serverInit
        ukeyMsg.messageData = try serverInitPayload.serializedData()

        var container = Authentication_GaiaPairingResponseContainer()
        container.data = try ukeyMsg.serializedData()
        container.confirmedVerificationCodeVersion = 1
        container.confirmedKeyDerivationVersion = 1

        let emoji = try session.processServerInit(container)
        XCTAssertFalse(emoji.isEmpty)
    }

    func testConstantsMatchUpdatedProtocolVersions() {
        let config = GMConstants.makeConfigVersion()
        XCTAssertEqual(config.year, 2026)
        XCTAssertEqual(config.month, 9)
        XCTAssertEqual(config.day, 2)
        XCTAssertTrue(GMConstants.userAgent.contains("Chrome/152.0.0.0"))
        XCTAssertTrue(GMConstants.secCHUA.contains("152"))
    }

    func testMediaTypesMapAudioMP4AndM4AToAudioMP4() {
        XCTAssertEqual(MediaTypes.formatFor(mimeType: "audio/mp4"), .audioMp4)
        XCTAssertEqual(MediaTypes.formatFor(mimeType: "audio/m4a"), .audioMp4)
        XCTAssertEqual(MediaTypes.extensionFor(format: .audioMp4), "m4a")
    }

    func testDecodeResponseFillsMissingTopLevelIDsFromNestedFields() throws {
        var nestedConv = Conversations_Conversation()
        nestedConv.someKindOfGroupID.conversationID = "conv-nested-1"
        nestedConv.latestMessageAnoherID.messageID = "msg-latest-nested"

        var explicitConv = Conversations_Conversation()
        explicitConv.conversationID = "conv-top-2"
        explicitConv.someKindOfGroupID.conversationID = "conv-ignored-2"
        explicitConv.latestMessageID = "msg-top-2"
        explicitConv.latestMessageAnoherID.messageID = "msg-ignored-2"

        var listConvs = Client_ListConversationsResponse()
        listConvs.conversations = [nestedConv, explicitConv]
        let decodedConvs = try SessionHandler.decodeResponse(
            listConvs.serializedData(),
            as: Client_ListConversationsResponse.self
        )
        XCTAssertEqual(decodedConvs.conversations[0].conversationID, "conv-nested-1")
        XCTAssertEqual(decodedConvs.conversations[0].latestMessageID, "msg-latest-nested")
        XCTAssertEqual(decodedConvs.conversations[1].conversationID, "conv-top-2")
        XCTAssertEqual(decodedConvs.conversations[1].latestMessageID, "msg-top-2")

        var getConversation = Client_GetConversationResponse()
        getConversation.conversation = nestedConv
        let decodedConversation = try SessionHandler.decodeResponse(
            getConversation.serializedData(),
            as: Client_GetConversationResponse.self
        )
        XCTAssertEqual(decodedConversation.conversation.conversationID, "conv-nested-1")
        XCTAssertEqual(decodedConversation.conversation.latestMessageID, "msg-latest-nested")

        var nestedMsg = Conversations_Message()
        nestedMsg.anotherMessageID.messageID = "msg-nested-1"
        nestedMsg.someKindOfGroupID.conversationID = "conv-nested-1"
        var listMsgs = Client_ListMessagesResponse()
        listMsgs.messages = [nestedMsg]
        let decodedMsgs = try SessionHandler.decodeResponse(
            listMsgs.serializedData(),
            as: Client_ListMessagesResponse.self
        )
        XCTAssertEqual(decodedMsgs.messages[0].messageID, "msg-nested-1")
        XCTAssertEqual(decodedMsgs.messages[0].conversationID, "conv-nested-1")

        var getOrCreate = Client_GetOrCreateConversationResponse()
        getOrCreate.conversation = nestedConv
        let decodedCreated = try SessionHandler.decodeResponse(
            getOrCreate.serializedData(),
            as: Client_GetOrCreateConversationResponse.self
        )
        XCTAssertEqual(decodedCreated.conversation.conversationID, "conv-nested-1")

        var convUpdates = Events_UpdateEvents()
        convUpdates.conversationEvent.data = [nestedConv]
        GMIDNormalization.fillMissingIDs(&convUpdates)
        XCTAssertEqual(convUpdates.conversationEvent.data.first?.conversationID, "conv-nested-1")
        XCTAssertEqual(convUpdates.conversationEvent.data.first?.latestMessageID, "msg-latest-nested")

        var msgUpdates = Events_UpdateEvents()
        msgUpdates.messageEvent.data = [nestedMsg]
        GMIDNormalization.fillMissingIDs(&msgUpdates)
        XCTAssertEqual(msgUpdates.messageEvent.data.first?.messageID, "msg-nested-1")
        XCTAssertEqual(msgUpdates.messageEvent.data.first?.conversationID, "conv-nested-1")

        var nestedTyping = Events_TypingData()
        nestedTyping.someKindOfGroupID.conversationID = "conv-nested-1"
        var typingUpdates = Events_UpdateEvents()
        typingUpdates.typingEvent.data = nestedTyping
        GMIDNormalization.fillMissingIDs(&typingUpdates)
        XCTAssertEqual(typingUpdates.typingEvent.data.conversationID, "conv-nested-1")
    }
}
