import Foundation
import GSMSDomain

extension FakeBackend {
    static let demoSIMs: [SIMInfo] = [
        SIMInfo(
            simNumber: 1,
            carrierName: "Personal SIM",
            formattedNumber: "+1 555-0100",
            isDefault: true,
            colorHex: "#2563EB"
        ),
        SIMInfo(
            simNumber: 2,
            carrierName: "Work eSIM",
            formattedNumber: "+1 555-0199",
            isDefault: false,
            colorHex: "#059669"
        ),
    ]

    static let demoContacts: [Contact] = [
        Contact(
            id: "c-alex",
            participantID: "p-alex",
            name: "Alex Rivera",
            phoneNumber: "+15550101",
            formattedNumber: "+1 (555) 010-0101",
            avatarHexColor: "#2563EB"
        ),
        Contact(
            id: "c-maya",
            participantID: "p-maya",
            name: "Maya Chen",
            phoneNumber: "+15550102",
            formattedNumber: "+1 (555) 010-0102",
            avatarHexColor: "#7C3AED"
        ),
    ]

    static let demoConversations: [Conversation] = [
        Conversation(
            id: ConversationID(rawValue: "demo-1"),
            stableID: "dm:demo-1",
            title: "Alex Rivera",
            snippet: "See you at 5pm for coffee?",
            lastMessageAt: Date().addingTimeInterval(-120),
            unreadCount: 1,
            isMuted: false,
            isRCS: true,
            isGroup: false,
            avatarHexColor: "#2563EB",
            defaultOutgoingParticipantID: "me-1",
            latestMessageID: MessageID(rawValue: "demo-1-m-2"),
            participants: [
                Participant(
                    id: ParticipantID(rawValue: "p-alex"),
                    name: "Alex Rivera",
                    formattedNumber: "+1 (555) 010-0101",
                    normalizedNumber: "+15550101",
                    isMe: false,
                    isVisible: true,
                    avatarHexColor: "#2563EB",
                    simNumber: 1
                ),
            ],
            simNumber: 1
        ),
        Conversation(
            id: ConversationID(rawValue: "demo-2"),
            stableID: "dm:demo-2",
            title: "Bank Alert",
            snippet: "Your verification code is 482910.",
            lastMessageAt: Date().addingTimeInterval(-600),
            unreadCount: 0,
            isMuted: false,
            isRCS: false,
            isGroup: false,
            avatarHexColor: "#D97706"
        ),
        Conversation(
            id: ConversationID(rawValue: "demo-3"),
            stableID: "rcs:demo-3",
            title: "Design Team",
            snippet: "Uploaded the native macOS icons",
            lastMessageAt: Date().addingTimeInterval(-3600),
            unreadCount: 2,
            isMuted: true,
            isRCS: true,
            isGroup: true,
            avatarHexColor: "#059669"
        ),
    ]

    static func makeDemoMessages(longHistory: Bool) -> [ConversationID: [Message]] {
        let now = Date()
        let demo1ID = ConversationID(rawValue: "demo-1")
        let count = longHistory ? 45 : 3
        let history: [Message] = (0..<count).map { idx in
            let outgoing = idx.isMultiple(of: 2)
            return Message(
                id: MessageID(rawValue: "demo-1-m-\(idx)"),
                conversationID: demo1ID,
                senderName: outgoing ? "Me" : "Alex Rivera",
                participantID: outgoing ? "me-1" : "p-alex",
                isOutgoing: outgoing,
                body: idx == count - 1 ? "See you at 5pm for coffee?" : "Sample message #\(idx + 1)",
                sentAt: now.addingTimeInterval(Double((idx - count) * 180)),
                status: outgoing ? .read : .delivered
            )
        }
        let demo2ID = ConversationID(rawValue: "demo-2")
        let demo3ID = ConversationID(rawValue: "demo-3")
        return [
            demo1ID: history,
            demo2ID: [
                Message(
                    id: MessageID(rawValue: "demo-2-m-1"),
                    conversationID: demo2ID,
                    senderName: "Bank Alert",
                    participantID: "p-bank",
                    isOutgoing: false,
                    body: "Your verification code is 482910.",
                    sentAt: now.addingTimeInterval(-600),
                    status: .delivered
                ),
            ],
            demo3ID: [
                Message(
                    id: MessageID(rawValue: "demo-3-m-1"),
                    conversationID: demo3ID,
                    senderName: "Maya Chen",
                    participantID: "p-maya",
                    isOutgoing: false,
                    body: "Uploaded the native macOS icons",
                    sentAt: now.addingTimeInterval(-3600),
                    status: .delivered
                ),
            ],
        ]
    }
}
