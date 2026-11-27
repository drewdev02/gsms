import Foundation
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
}
