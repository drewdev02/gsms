import Foundation
import GMProto
import LibGM
import Testing
@testable import GSMSData
import GSMSDomain

struct LibGMEventMapperTests {
    @Test func mapsPairingAndHealthEvents() {
        let emoji = LibGMEventMapper.map(
            .gaiaPairingEmoji(emoji: "🚀"),
            deviceIndex: 1,
            sessionID: "sess-1"
        )
        #expect(emoji == .pairing(.awaitingEmojiConfirmation(emoji: "🚀", deviceIndex: 1)))

        let qrEvent = LibGMEventMapper.map(
            .qrCode(url: "https://messages.google.com/web/pair?123"),
            deviceIndex: 0,
            sessionID: "sess-1"
        )
        #expect(qrEvent == .pairing(.awaitingQRScan(url: "https://messages.google.com/web/pair?123")))

        let paired = LibGMEventMapper.map(
            .pairSuccessful(phoneID: "phone/1", data: nil),
            deviceIndex: 0,
            sessionID: "sess-1"
        )
        #expect(paired == .pairing(.paired(phoneID: "phone/1")))

        #expect(
            LibGMEventMapper.map(.phoneNotResponding, deviceIndex: 0, sessionID: "sess-1")
                == .health(.phoneUnreachable)
        )
        #expect(
            LibGMEventMapper.map(.phoneRespondingAgain, deviceIndex: 0, sessionID: "sess-1")
                == .health(.connected(sessionID: "sess-1"))
        )
        #expect(
            LibGMEventMapper.map(.listenRecovered, deviceIndex: 0, sessionID: "sess-1")
                == .health(.connected(sessionID: "sess-1"))
        )
        #expect(
            LibGMEventMapper.map(.gaiaLoggedOut, deviceIndex: 0, sessionID: "sess-1")
                == .health(.sessionExpired)
        )
        #expect(
            LibGMEventMapper.map(.browserActive(sessionID: "sess-2"), deviceIndex: 0, sessionID: "sess-1")
                == .health(.connected(sessionID: "sess-2"))
        )
    }

    @Test func mapsConversationAndMessage() {
        var protoConv = Conversations_Conversation()
        protoConv.conversationID = "conv-1"
        protoConv.name = "Alex"
        protoConv.unread = true
        protoConv.isGroupChat = false
        protoConv.type = .rcs
        protoConv.lastMessageTimestamp = 1_700_000_000_000_000
        protoConv.latestMessage.displayContent = "Hey there"

        let mappedConv = LibGMEventMapper.mapConversation(protoConv)
        #expect(mappedConv.id == ConversationID(rawValue: "conv-1"))
        #expect(mappedConv.title == "Alex")
        #expect(mappedConv.snippet == "Hey there")
        #expect(mappedConv.unreadCount == 1)
        #expect(mappedConv.isRCS)
        #expect(!mappedConv.isGroup)

        var protoMsg = Conversations_Message()
        protoMsg.messageID = "msg-1"
        protoMsg.conversationID = "conv-1"
        protoMsg.participantID = "part-1"
        protoMsg.timestamp = 1_700_000_001_000_000
        var info = Conversations_MessageInfo()
        var content = Conversations_MessageContent()
        content.content = "Code 482910"
        info.messageContent = content
        protoMsg.messageInfo = [info]
        protoMsg.messageStatus.status = .incomingComplete

        let mappedMsg = LibGMEventMapper.mapMessage(protoMsg)
        #expect(mappedMsg.id == MessageID(rawValue: "msg-1"))
        #expect(mappedMsg.body == "Code 482910")
        #expect(!mappedMsg.isOutgoing)
        #expect(mappedMsg.status == .delivered)
    }

    @Test func mapsRepliesTempIDTombstonesAndFailureDescriptions() {
        var failedMsg = Conversations_Message()
        failedMsg.messageID = "msg-2"
        failedMsg.tmpID = "tmp-42"
        failedMsg.conversationID = "conv-1"
        failedMsg.participantID = "me-1"
        failedMsg.replyMessage.messageID = "msg-0"
        failedMsg.messageStatus.status = .outgoingFailedTooLarge
        var info = Conversations_MessageInfo()
        info.messageContent.content = "Huge text"
        failedMsg.messageInfo = [info]

        let mappedFailed = LibGMEventMapper.mapMessage(failedMsg)
        #expect(mappedFailed.temporaryID == "tmp-42")
        #expect(mappedFailed.replyToMessageID == "msg-0")
        #expect(mappedFailed.status == .failed)
        #expect(mappedFailed.failureReason == "Message is too large")
        #expect(!mappedFailed.isTombstone)

        var tombstone = Conversations_Message()
        tombstone.messageID = "msg-3"
        tombstone.conversationID = "conv-1"
        tombstone.messageStatus.status = .tombstoneOneOnOneRcsCreated
        let mappedTombstone = LibGMEventMapper.mapMessage(tombstone)
        #expect(mappedTombstone.isTombstone)
    }

    @Test func mapsSettingsSIMCardsAndTypingEvents() {
        var settings = Settings_Settings()
        var sim1 = Settings_SIMCard()
        sim1.simdata.simpayload.simnumber = 1
        sim1.simdata.carrierName = "CarrierA"
        sim1.simdata.formattedPhoneNumber = "+1 555-0101"
        sim1.simdata.bool1 = true
        sim1.simdata.colorHex = "#112233"
        var sim2 = Settings_SIMCard()
        sim2.simdata.simpayload.simnumber = 2
        sim2.simdata.carrierName = "CarrierB"
        sim2.simdata.internationalPhoneNumber = "+15550202"
        settings.simcards = [sim1, sim2]

        let mappedSIMs = LibGMEventMapper.mapSettings(settings)
        #expect(mappedSIMs.count == 2)
        #expect(mappedSIMs[0].simNumber == 1)
        #expect(mappedSIMs[0].isDefault)
        #expect(mappedSIMs[1].formattedNumber == "+15550202")
        #expect(LibGMEventMapper.map(.settings(settings), deviceIndex: 0, sessionID: "s") == .simCards(mappedSIMs))

        var typing = Events_TypingData()
        typing.conversationID = "conv-1"
        typing.user.number = "+15551234567"
        typing.type = .startedTyping
        #expect(
            LibGMEventMapper.map(.typing(typing), deviceIndex: 0, sessionID: "s")
                == .typing(TypingEvent(
                    conversationID: ConversationID(rawValue: "conv-1"),
                    participantNumber: "+15551234567",
                    isTyping: true
                ))
        )
    }

    @Test func mapsContactsAndExtendedConversation() {
        var sim2 = Settings_SIMCard()
        sim2.simdata.simpayload.simnumber = 2
        var conv = Conversations_Conversation()
        conv.conversationID = "conv-9"
        conv.name = "Team Chat"
        conv.latestMessageID = "msg-latest-99"
        conv.status = .archived
        conv.someKindOfGroupID.nestedID.id = "grp-9"
        conv.defaultOutgoingID = "me-1"
        conv.avatarHexColor = "#FF00AA"
        conv.simCard = sim2
        var participant = Conversations_Participant()
        participant.id.participantID = "p-1"
        participant.id.number = "+1 (555) 333-4444"
        participant.formattedNumber = "(555) 333-4444"
        participant.fullName = "Sam Lee"
        participant.isVisible = true
        conv.participants = [participant]

        let mappedConv = LibGMEventMapper.mapConversation(conv)
        #expect(mappedConv.stableID == "rcs:grp-9")
        #expect(mappedConv.latestMessageID == MessageID(rawValue: "msg-latest-99"))
        #expect(mappedConv.isArchived)
        #expect(mappedConv.defaultOutgoingParticipantID == "me-1")
        #expect(mappedConv.simNumber == 2)
        #expect(mappedConv.participants.first?.normalizedNumber == "+15553334444")

        var protoContact = Conversations_Contact()
        protoContact.contactID = "c-1"
        protoContact.participantID = "p-1"
        protoContact.name = "Sam Lee"
        protoContact.number.number = "+15553334444"
        protoContact.number.formattedNumber = "(555) 333-4444"
        let mappedContact = LibGMEventMapper.mapContact(protoContact)
        #expect(mappedContact.name == "Sam Lee")
        #expect(mappedContact.formattedNumber == "(555) 333-4444")
    }

    @Test func fallsBackToPhoneNumbersAndMapsDeletedAndAwaitingRetryStatuses() {
        var unnamedContact = Conversations_Contact()
        unnamedContact.contactID = "c-raw"
        unnamedContact.participantID = "p-raw"
        unnamedContact.number.number = "+15559990000"
        unnamedContact.number.formattedNumber = "(555) 999-0000"
        #expect(LibGMEventMapper.mapContact(unnamedContact).name == "(555) 999-0000")

        var awaitingMsg = Conversations_Message()
        awaitingMsg.messageID = "m-await"
        awaitingMsg.conversationID = "c-1"
        awaitingMsg.participantID = "p-18"
        awaitingMsg.senderParticipant.id.number = "+15557778888"
        awaitingMsg.senderParticipant.formattedNumber = "(555) 777-8888"
        awaitingMsg.messageStatus.status = .outgoingAwaitingRetry
        let mappedAwaiting = LibGMEventMapper.mapMessage(awaitingMsg)
        #expect(mappedAwaiting.status == .sending)
        #expect(mappedAwaiting.senderName == "(555) 777-8888")

        var deletedMsg = Conversations_Message()
        deletedMsg.messageID = "m-del"
        deletedMsg.conversationID = "c-1"
        deletedMsg.messageStatus.status = .messageDeleted
        #expect(LibGMEventMapper.mapMessage(deletedMsg).isTombstone)

        var outDel = deletedMsg
        outDel.messageStatus.status = .outgoingDeleted
        #expect(LibGMEventMapper.mapMessage(outDel).isTombstone)

        var inDel = deletedMsg
        inDel.messageStatus.status = .incomingDeleted
        #expect(LibGMEventMapper.mapMessage(inDel).isTombstone)
    }

    @Test func mapsMediaAttachmentsAndReactions() {
        var protoMsg = Conversations_Message()
        protoMsg.messageID = "m-media-1"
        protoMsg.conversationID = "conv-1"
        protoMsg.messageStatus.status = .incomingComplete

        var info = Conversations_MessageInfo()
        info.actionMessageID = "act-9"
        info.mediaContent.format = .imageJpeg
        info.mediaContent.mediaID = "media-1"
        info.mediaContent.mediaName = "sunset.jpg"
        info.mediaContent.mimeType = "image/jpeg"
        info.mediaContent.size = 4096
        info.mediaContent.dimensions.width = 1600
        info.mediaContent.dimensions.height = 900
        info.mediaContent.decryptionKey = Data(repeating: 0x01, count: 32)
        info.mediaContent.thumbnailMediaID = "thumb-1"
        info.mediaContent.thumbnailDecryptionKey = Data(repeating: 0x02, count: 32)
        protoMsg.messageInfo = [info]

        var likeEntry = Conversations_ReactionEntry()
        likeEntry.data.type = .like
        likeEntry.participantIds = ["p-alex"]
        var customEntry = Conversations_ReactionEntry()
        customEntry.data.type = .custom
        customEntry.data.unicode = "🔥"
        customEntry.participantIds = ["me-1", "p-maya"]
        protoMsg.reactions = [likeEntry, customEntry]

        let mapped = LibGMEventMapper.mapMessage(protoMsg)
        #expect(mapped.attachments.count == 1)
        #expect(mapped.attachments.first?.kind == .image)
        #expect(mapped.attachments.first?.width == 1600)
        #expect(mapped.attachments.first?.actionMessageID == "act-9")
        #expect(mapped.reactions.map(\.emoji) == ["👍", "🔥"])
        #expect(mapped.reactions.last?.count == 2)
    }
}

struct LibGMEventMapperFallbackTests {
    @Test func fallsBackToNestedConversationAndMessageIDsWhenTopLevelEmpty() {
        var protoConv = Conversations_Conversation()
        protoConv.someKindOfGroupID.conversationID = "conv-nested-42"
        protoConv.latestMessageAnoherID.messageID = "msg-nested-99"
        protoConv.latestMessage.displayContent = "Latest text"

        let mappedConv = LibGMEventMapper.mapConversation(protoConv)
        #expect(mappedConv.id == ConversationID(rawValue: "conv-nested-42"))
        #expect(mappedConv.latestMessageID == MessageID(rawValue: "msg-nested-99"))

        var protoMsg = Conversations_Message()
        protoMsg.anotherMessageID.messageID = "msg-nested-99"
        protoMsg.someKindOfGroupID.conversationID = "conv-nested-42"
        var info = Conversations_MessageInfo()
        info.messageContent.content = "Nested ID message"
        protoMsg.messageInfo = [info]
        protoMsg.messageStatus.status = .incomingComplete

        let mappedMsg = LibGMEventMapper.mapMessage(protoMsg)
        #expect(mappedMsg.id == MessageID(rawValue: "msg-nested-99"))
        #expect(mappedMsg.conversationID == ConversationID(rawValue: "conv-nested-42"))

        var typing = Events_TypingData()
        typing.someKindOfGroupID.conversationID = "conv-nested-42"
        typing.user.number = "+15551234567"
        typing.type = .startedTyping
        #expect(
            LibGMEventMapper.mapTyping(typing).conversationID
                == ConversationID(rawValue: "conv-nested-42")
        )
    }
}
