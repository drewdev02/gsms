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
        Contact(
            id: "c-sam",
            participantID: "p-sam",
            name: "Sam Patel",
            phoneNumber: "+15550103",
            formattedNumber: "+1 (555) 010-0103",
            avatarHexColor: "#059669"
        ),
        Contact(
            id: "c-jordan",
            participantID: "p-jordan",
            name: "Jordan Lee",
            phoneNumber: "+15550104",
            formattedNumber: "+1 (555) 010-0104",
            avatarHexColor: "#4F46E5"
        ),
    ]

    static let demoConversations: [Conversation] = {
        let alex = demoParticipant("p-alex", name: "Alex Rivera", suffix: "0101", hex: "#2563EB", sim: 1)
        let maya = demoParticipant("p-maya", name: "Maya Chen", suffix: "0102", hex: "#7C3AED", sim: 2)
        let sam = demoParticipant("p-sam", name: "Sam Patel", suffix: "0103", hex: "#059669", sim: 1)
        let now = Date()
        return [
            Conversation(
                id: ConversationID(rawValue: "demo-1"),
                stableID: "dm:demo-1",
                title: "Alex Rivera",
                snippet: "See you at 5pm for coffee?",
                lastMessageAt: now.addingTimeInterval(-120),
                unreadCount: 1,
                isMuted: false,
                isRCS: true,
                isGroup: false,
                avatarHexColor: "#2563EB",
                defaultOutgoingParticipantID: "me-1",
                latestMessageID: MessageID(rawValue: "demo-1-m-5"),
                participants: [alex],
                simNumber: 1
            ),
            Conversation(
                id: ConversationID(rawValue: "demo-2"),
                stableID: "dm:demo-2",
                title: "Bank Alert",
                snippet: "Your verification code is 482910.",
                lastMessageAt: now.addingTimeInterval(-600),
                unreadCount: 0,
                isMuted: false,
                isRCS: false,
                isGroup: false,
                avatarHexColor: "#D97706",
                latestMessageID: MessageID(rawValue: "demo-2-m-2")
            ),
            Conversation(
                id: ConversationID(rawValue: "demo-3"),
                stableID: "rcs:demo-3",
                title: "Design Team",
                snippet: "Uploaded the native macOS icons",
                lastMessageAt: now.addingTimeInterval(-1_800),
                unreadCount: 2,
                isMuted: true,
                isRCS: true,
                isGroup: true,
                avatarHexColor: "#059669",
                latestMessageID: MessageID(rawValue: "demo-3-m-3"),
                participants: [maya, sam]
            ),
            Conversation(
                id: ConversationID(rawValue: "demo-4"),
                stableID: "dm:demo-4",
                title: "Maya Chen",
                snippet: "The Swift 6 build looks clean on Sequoia.",
                lastMessageAt: now.addingTimeInterval(-5_400),
                unreadCount: 0,
                isMuted: false,
                isRCS: true,
                isGroup: false,
                avatarHexColor: "#7C3AED",
                defaultOutgoingParticipantID: "me-2",
                latestMessageID: MessageID(rawValue: "demo-4-m-2"),
                participants: [maya],
                simNumber: 2
            ),
            Conversation(
                id: ConversationID(rawValue: "demo-5"),
                stableID: "dm:demo-5",
                title: "Mom",
                snippet: "Can you bring dessert on Sunday?",
                lastMessageAt: now.addingTimeInterval(-14_400),
                unreadCount: 1,
                isMuted: false,
                isRCS: false,
                isGroup: false,
                avatarHexColor: "#DB2777",
                latestMessageID: MessageID(rawValue: "demo-5-m-2"),
                simNumber: 1
            ),
            Conversation(
                id: ConversationID(rawValue: "demo-6"),
                stableID: "dm:demo-6",
                title: "Jordan Lee",
                snippet: "Trailhead opens at 7:30am, sending the pin.",
                lastMessageAt: now.addingTimeInterval(-43_200),
                unreadCount: 0,
                isMuted: false,
                isRCS: true,
                isGroup: false,
                avatarHexColor: "#4F46E5",
                latestMessageID: MessageID(rawValue: "demo-6-m-2"),
                simNumber: 1
            ),
        ]
    }()

    static func makeDemoMessages(longHistory: Bool) -> [ConversationID: [Message]] {
        let now = Date()
        let demo1 = ConversationID(rawValue: "demo-1")
        let history =
            longHistory
            ? makeLongAlexHistory(conversationID: demo1, now: now)
            : makeShortAlexHistory(conversationID: demo1, now: now)

        var threads = makeSecondaryDemoThreads(now: now)
        threads[demo1] = enrichDemoHistoryWithMedia(history)
        // Demo messages travel the same way as their conversation: RCS threads over RCS, the rest over SMS.
        let rcsIDs = Set(demoConversations.filter(\.isRCS).map(\.id))
        return threads.mapValues { messages in
            messages.map { $0.keepingTransport(from: rcsIDs.contains($0.conversationID) ? .rcs : .sms) }
        }
    }

    private static func makeSecondaryDemoThreads(now: Date) -> [ConversationID: [Message]] {
        let specPDF = Attachment(
            id: "demo-att-pdf",
            kind: .document,
            fileName: "GSMS-Icon-Specs.pdf",
            mimeType: "application/pdf",
            byteSize: 248_320,
            source: .inline(Data("%PDF-1.4\n% Demo spec placeholder\n".utf8))
        )
        var threads: [ConversationID: [Message]] = [
            ConversationID(rawValue: "demo-2"): [
                msg(
                    "demo-2-m-1", conv: "demo-2", sender: "Bank Alert", pid: "p-bank", out: false,
                    body: "New sign-in detected from macOS Sequoia.", offset: -3_600, now: now),
                msg(
                    "demo-2-m-2", conv: "demo-2", sender: "Bank Alert", pid: "p-bank", out: false,
                    body: "Your verification code is 482910.", offset: -600, now: now),
            ],
            ConversationID(rawValue: "demo-3"): [
                msg(
                    "demo-3-m-1", conv: "demo-3", sender: "Sam Patel", pid: "p-sam", out: false,
                    body: "Updated the squircle padding for Debug vs Release icons.", offset: -4_200, now: now),
                msg(
                    "demo-3-m-2", conv: "demo-3", sender: "Me", pid: "me-1", out: true,
                    body: "Looks super crisp in the Dock and Sign-In screen!", offset: -2_700, now: now,
                    reactions: [MessageReaction(emoji: "🔥", participantIDs: ["p-maya", "p-sam"])]),
                msg(
                    "demo-3-m-3", conv: "demo-3", sender: "Maya Chen", pid: "p-maya", out: false,
                    body: "Uploaded the native macOS icons", offset: -1_800, now: now, attachments: [specPDF]),
            ],
        ]
        for (id, messages) in makePersonalDemoThreads(now: now) {
            threads[id] = messages
        }
        return threads
    }

    private static func makePersonalDemoThreads(now: Date) -> [ConversationID: [Message]] {
        [
            ConversationID(rawValue: "demo-4"): [
                msg(
                    "demo-4-m-1", conv: "demo-4", sender: "Me", pid: "me-2", out: true,
                    body: "Switched to Work eSIM — did the release notes come through?", offset: -7_200, now: now),
                msg(
                    "demo-4-m-2", conv: "demo-4", sender: "Maya Chen", pid: "p-maya", out: false,
                    body: "The Swift 6 build looks clean on Sequoia.", offset: -5_400, now: now),
            ],
            ConversationID(rawValue: "demo-5"): [
                msg(
                    "demo-5-m-1", conv: "demo-5", sender: "Mom", pid: "p-mom", out: false,
                    body: "Dinner is at 6:30 this Sunday.", offset: -16_000, now: now),
                msg(
                    "demo-5-m-2", conv: "demo-5", sender: "Mom", pid: "p-mom", out: false,
                    body: "Can you bring dessert on Sunday?", offset: -14_400, now: now),
            ],
            ConversationID(rawValue: "demo-6"): [
                msg(
                    "demo-6-m-1", conv: "demo-6", sender: "Me", pid: "me-1", out: true,
                    body: "Still on for Saturday morning?", offset: -46_000, now: now),
                msg(
                    "demo-6-m-2", conv: "demo-6", sender: "Jordan Lee", pid: "p-jordan", out: false,
                    body: "Trailhead opens at 7:30am, sending the pin.", offset: -43_200, now: now),
            ],
        ]
    }

    private static func makeShortAlexHistory(
        conversationID: ConversationID,
        now: Date
    ) -> [Message] {
        let id = conversationID.rawValue
        return [
            msg(
                "demo-1-m-0", conv: id, sender: "Alex Rivera", pid: "p-alex", out: false,
                body: "Hey! Are you still free after work today?", offset: -1_500, now: now),
            msg(
                "demo-1-m-1", conv: id, sender: "Me", pid: "me-1", out: true,
                body: "Yes, wrapping up my last PR now. Where should we go?", offset: -1_320, now: now),
            msg(
                "demo-1-m-2", conv: id, sender: "Alex Rivera", pid: "p-alex", out: false,
                body: "That corner espresso bar on Market St — patio is sunny right now.", offset: -960, now: now,
                replyTo: "demo-1-m-1", reactions: [MessageReaction(emoji: "☕️", participantIDs: ["me-1"])]),
            msg(
                "demo-1-m-3", conv: id, sender: "Me", pid: "me-1", out: true,
                body: "Perfect, I can walk over in 15 minutes.", offset: -600, now: now),
            msg(
                "demo-1-m-4", conv: id, sender: "Alex Rivera", pid: "p-alex", out: false,
                body: "Grabbed a table near the window.", offset: -240, now: now),
            msg(
                "demo-1-m-5", conv: id, sender: "Alex Rivera", pid: "p-alex", out: false,
                body: "See you at 5pm for coffee?", offset: -120, now: now),
        ]
    }

    private static func makeLongAlexHistory(
        conversationID: ConversationID,
        now: Date
    ) -> [Message] {
        let snippets = [
            "Did you get a chance to test the new build?",
            "Yep, notifications and Dock badges are working smoothly.",
            "Nice! How does Quick Look behave with large PNGs?",
            "Instant preview, and drag-out to Finder works too.",
            "Want to catch up later this afternoon?",
            "Sounds great — let me finish reviewing the branch.",
        ]
        let count = 45
        return (0..<count).map { idx in
            let outgoing = idx.isMultiple(of: 2)
            let body = idx == count - 1 ? "See you at 5pm for coffee?" : snippets[idx % snippets.count]
            return msg(
                "demo-1-m-\(idx)",
                conv: conversationID.rawValue,
                sender: outgoing ? "Me" : "Alex Rivera",
                pid: outgoing ? "me-1" : "p-alex",
                out: outgoing,
                body: body,
                offset: TimeInterval((idx - count) * 180),
                now: now
            )
        }
    }

    private static func demoParticipant(
        _ id: String,
        name: String,
        suffix: String,
        hex: String,
        sim: Int32
    ) -> Participant {
        Participant(
            id: ParticipantID(rawValue: id),
            name: name,
            formattedNumber: "+1 (555) 010-\(suffix)",
            normalizedNumber: "+1555\(suffix)",
            isMe: false,
            isVisible: true,
            avatarHexColor: hex,
            simNumber: sim
        )
    }

    // swiftlint:disable:next function_parameter_count
    private static func msg(
        _ id: String,
        conv: String,
        sender: String,
        pid: String,
        out: Bool,
        body: String,
        offset: TimeInterval,
        now: Date,
        replyTo: String? = nil,
        attachments: [Attachment] = [],
        reactions: [MessageReaction] = []
    ) -> Message {
        Message(
            id: MessageID(rawValue: id),
            conversationID: ConversationID(rawValue: conv),
            senderName: sender,
            participantID: pid,
            isOutgoing: out,
            body: body,
            sentAt: now.addingTimeInterval(offset),
            status: out ? .read : .delivered,
            replyToMessageID: replyTo,
            attachments: attachments,
            reactions: reactions
        )
    }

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
