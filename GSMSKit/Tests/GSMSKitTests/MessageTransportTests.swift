import Foundation
import GMProto
import Testing
@testable import GSMSData
import GSMSDomain

struct MessageTransportTests {
    @Test func mapsPhoneMessageTypeToTransport() {
        let expectations: [(Int64, MessageTransport?)] = [
            (0, nil),
            (1, .sms),
            (2, .mms),
            (3, .mms),
            (4, .rcs),
            (5, nil),
        ]
        for (type, expected) in expectations {
            var proto = Conversations_Message()
            proto.messageID = "msg-\(type)"
            proto.conversationID = "conv-1"
            proto.type = type
            #expect(LibGMEventMapper.mapMessage(proto).transport == expected, "type \(type)")
        }
    }

    @Test func keepingTransportOnlyFillsAnUnknownValue() {
        let base = Message(
            id: MessageID(rawValue: "m-1"),
            conversationID: ConversationID(rawValue: "c-1"),
            senderName: "Me",
            isOutgoing: true,
            body: "Hi",
            sentAt: Date(timeIntervalSince1970: 1_700_000_000),
            status: .sent
        )
        #expect(base.keepingTransport(from: .rcs).transport == .rcs)
        #expect(base.keepingTransport(from: nil).transport == nil)

        let known = base.keepingTransport(from: .sms)
        #expect(known.keepingTransport(from: .rcs).transport == .sms)
        #expect(known.keepingTransport(from: nil).transport == .sms)
        #expect(known.body == "Hi")
    }
}
