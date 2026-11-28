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
            demo1ID: enrichDemoHistoryWithMedia(history),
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

    private static func enrichDemoHistoryWithMedia(_ history: [Message]) -> [Message] {
        guard let last = history.last else { return history }
        var copy = history
        let demoPhoto = Attachment(
            id: "demo-att-1",
            kind: .image,
            fileName: "coffee-spot.png",
            mimeType: "image/png",
            byteSize: Int64(demoPNGBytes.count),
            width: 120,
            height: 80,
            source: .remote(
                mediaID: "demo-att-1",
                decryptionKey: Data(repeating: 0x05, count: 32),
                needsFullSizeRequest: false
            )
        )
        copy[copy.count - 1] = Message(
            id: last.id,
            conversationID: last.conversationID,
            senderName: last.senderName,
            participantID: last.participantID,
            isOutgoing: last.isOutgoing,
            body: last.body,
            sentAt: last.sentAt,
            status: last.status,
            attachments: [demoPhoto],
            reactions: [MessageReaction(emoji: "❤️", participantIDs: ["me-1"])]
        )
        return copy
    }

    static let demoPNGBytes: Data = {
        let encoded = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0k"
            + "AAAAEklEQVR42mP8z8BQz0AEwMhAAwAvAwX9M1jS9wAAAABJRU5ErkJggg=="
        return Data(base64Encoded: encoded) ?? Data([0x89, 0x50, 0x4E, 0x47])
    }()

    static let demoMediaBlobs: [String: Data] = [
        "demo-att-1": demoPNGBytes,
    ]

    static func updatedReactions(
        _ existing: [MessageReaction],
        emoji: String,
        action: ReactionAction,
        participantID: String
    ) -> [MessageReaction] {
        var result = existing
        let idx = result.firstIndex { $0.emoji == emoji }
        switch action {
        case .add:
            if let idx {
                var ids = result[idx].participantIDs
                if !ids.contains(participantID) {
                    ids.append(participantID)
                }
                result[idx] = MessageReaction(emoji: emoji, participantIDs: ids)
            } else {
                result.append(MessageReaction(emoji: emoji, participantIDs: [participantID]))
            }
        case .remove:
            if let idx {
                let ids = result[idx].participantIDs.filter { $0 != participantID }
                if ids.isEmpty {
                    result.remove(at: idx)
                } else {
                    result[idx] = MessageReaction(emoji: emoji, participantIDs: ids)
                }
            }
        }
        return result
    }
}
