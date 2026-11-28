import AppKit
import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct TimelineComposerTests {
    private static func makeMessage(
        id: String,
        sender: String,
        participantID: String,
        outgoing: Bool,
        sentAt: Date,
        body: String = "Body"
    ) -> Message {
        Message(
            id: MessageID(rawValue: id),
            temporaryID: nil,
            conversationID: ConversationID(rawValue: "c-1"),
            senderName: sender,
            participantID: participantID,
            isOutgoing: outgoing,
            body: body,
            sentAt: sentAt,
            status: .sent
        )
    }

    @Test func composerKeyPolicyOnlySubmitsOnPlainReturnWithoutMarkedText() {
        #expect(ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [], isComposingMarkedText: false))
        #expect(ComposerKeyPolicy.shouldSubmit(keyCode: 76, modifiers: [.numericPad], isComposingMarkedText: false))

        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [.shift], isComposingMarkedText: false))
        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [.option], isComposingMarkedText: false))
        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [.control], isComposingMarkedText: false))
        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [.command], isComposingMarkedText: false))
        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 36, modifiers: [], isComposingMarkedText: true))
        #expect(!ComposerKeyPolicy.shouldSubmit(keyCode: 49, modifiers: [], isComposingMarkedText: false))
    }

    @Test func timelineGroupingClustersWithinFiveMinutesAndSplitsCalendarDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        let day1Base = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 22:13:20 UTC
        let day1Plus2Min = day1Base.addingTimeInterval(120)
        let day1Plus8Min = day1Plus2Min.addingTimeInterval(480)
        let day2 = day1Base.addingTimeInterval(60 * 60 * 6) // crosses UTC midnight -> 2023-11-15

        let messages = [
            Self.makeMessage(id: "m1", sender: "Alex", participantID: "p-alex", outgoing: false, sentAt: day1Base),
            Self.makeMessage(id: "m2", sender: "Alex", participantID: "p-alex", outgoing: false, sentAt: day1Plus2Min),
            Self.makeMessage(id: "m3", sender: "Alex", participantID: "p-alex", outgoing: false, sentAt: day1Plus8Min),
            Self.makeMessage(id: "m4", sender: "Me", participantID: "p-me", outgoing: true, sentAt: day1Plus8Min),
            Self.makeMessage(id: "m5", sender: "Maya", participantID: "p-maya", outgoing: false, sentAt: day2),
        ]

        let rows = TimelineGrouping.buildRows(
            from: messages,
            isGroupConversation: true,
            calendar: calendar,
            now: day2
        )

        #expect(rows.count == 7) // 2 day dividers + 5 messages

        guard case .dayDivider = rows[0] else {
            Issue.record("Expected initial day divider")
            return
        }
        guard case .message(let item1) = rows[1],
              case .message(let item2) = rows[2],
              case .message(let item3) = rows[3],
              case .message(let item4) = rows[4] else {
            Issue.record("Expected 4 grouped day-1 message rows")
            return
        }

        // m1 and m2 form one cluster (2 min apart, same sender)
        #expect(item1.isFirstInCluster && !item1.isLastInCluster && item1.showSenderName)
        #expect(!item2.isFirstInCluster && item2.isLastInCluster && !item2.showSenderName)

        // m3 is > 5 min after m2, so it starts a new cluster
        #expect(item3.isFirstInCluster && item3.isLastInCluster && item3.showSenderName)

        // Outgoing messages never display sender header
        #expect(item4.isFirstInCluster && item4.isLastInCluster && !item4.showSenderName)

        guard case .dayDivider(_, let day2Label) = rows[5],
              case .message(let item5) = rows[6] else {
            Issue.record("Expected day-2 divider and message")
            return
        }
        #expect(day2Label == "Today")
        #expect(item5.isFirstInCluster && item5.isLastInCluster && item5.showSenderName)
    }

    @Test func typerDisplayLabelMatchesNormalizedNumbers() {
        let conv = Conversation(
            id: ConversationID(rawValue: "grp-1"),
            title: "Design Team",
            snippet: "",
            lastMessageAt: Date(),
            unreadCount: 0,
            isMuted: false,
            isRCS: true,
            isGroup: true,
            participants: [
                Participant(
                    id: ParticipantID(rawValue: "p-maya"),
                    name: "Maya Chen",
                    formattedNumber: "(555) 123-4567",
                    normalizedNumber: "+15551234567",
                    isMe: false,
                    isVisible: true
                ),
            ]
        )

        #expect(TimelineGrouping.typerDisplayLabel(for: "(555) 123-4567", in: conv) == "Maya Chen")
        #expect(TimelineGrouping.typerDisplayLabel(for: "+1 555 123 4567", in: conv) == "Maya Chen")
    }
}
