import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ConversationRowFormatterTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 5) -> Date {
        DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        ).date!
    }

    private static func weekdayName(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(locale: .current, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide)
        )
    }

    private static func shortDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .abbreviated,
                time: .omitted,
                locale: .current,
                calendar: calendar,
                timeZone: calendar.timeZone
            )
        )
    }

    private static func conversation(
        title: String = "Alex Rivera",
        snippet: String = "",
        unread: Int = 0,
        muted: Bool = false,
        archived: Bool = false
    ) -> Conversation {
        Conversation(
            id: ConversationID(rawValue: "c-1"),
            title: title,
            snippet: snippet,
            lastMessageAt: Date(timeIntervalSince1970: 0),
            unreadCount: unread,
            isMuted: muted,
            isArchived: archived,
            isRCS: true,
            isGroup: false
        )
    }

    @Test func todayShowsTimeOnly() {
        let now = Self.date(2026, 12, 31, 18)
        let text = ConversationRowFormatter.dateText(
            for: Self.date(2026, 12, 31, 9, 5),
            now: now,
            calendar: Self.calendar
        )
        #expect(text.contains(":"))
    }

    @Test func yesterdayIsLabelled() {
        let now = Self.date(2026, 12, 31, 18)
        let text = ConversationRowFormatter.dateText(
            for: Self.date(2026, 12, 30, 23, 50),
            now: now,
            calendar: Self.calendar
        )
        #expect(text == "Yesterday")
    }

    @Test func lastWeekShowsWeekdayAndOlderShowsShortDate() {
        let now = Self.date(2026, 12, 31, 18)
        let threeDaysAgo = Self.date(2026, 12, 28, 12)
        #expect(
            ConversationRowFormatter.dateText(for: threeDaysAgo, now: now, calendar: Self.calendar)
                == Self.weekdayName(threeDaysAgo)
        )

        let twoWeeksAgo = Self.date(2026, 12, 17, 12)
        #expect(
            ConversationRowFormatter.dateText(for: twoWeeksAgo, now: now, calendar: Self.calendar)
                == Self.shortDate(twoWeeksAgo)
        )
    }

    @Test func sameTimestampRollsOverAfterMidnight() {
        let message = Self.date(2026, 12, 31, 23, 50)
        let beforeMidnight = Self.date(2026, 12, 31, 23, 59)
        let afterMidnight = Self.date(2027, 1, 1, 0, 30)

        let before = ConversationRowFormatter.dateText(for: message, now: beforeMidnight, calendar: Self.calendar)
        let after = ConversationRowFormatter.dateText(for: message, now: afterMidnight, calendar: Self.calendar)
        #expect(before.contains(":"))
        #expect(after == "Yesterday")
    }

    @Test func dayStartsBeginTodaySoTheFirstLabelIsNotADayAhead() {
        let now = Self.date(2026, 12, 31, 10, 0)
        let starts = ConversationRowFormatter.dayStarts(from: now, calendar: Self.calendar, count: 2)
        #expect(starts == [Self.date(2026, 12, 31, 0, 0), Self.date(2027, 1, 1, 0, 0)])
    }

    @Test func accessibilityLabelCombinesStateAndDate() {
        let label = ConversationRowFormatter.accessibilityLabel(
            for: Self.conversation(snippet: "See you soon", unread: 3, archived: true),
            isUnread: true,
            isPinned: true,
            dateText: "Yesterday"
        )
        #expect(label == "Alex Rivera, 3 unread messages, pinned, archived, See you soon, Yesterday")
    }

    @Test func accessibilityLabelNamesUnreadWithoutCountAndEmptyPreview() {
        let marked = ConversationRowFormatter.accessibilityLabel(
            for: Self.conversation(title: "Bank", muted: true),
            isUnread: true,
            isPinned: false,
            dateText: "9:05 AM"
        )
        #expect(marked == "Bank, marked unread, muted, No messages yet, 9:05 AM")

        let single = ConversationRowFormatter.accessibilityLabel(
            for: Self.conversation(title: "Mom", snippet: "Call me", unread: 1),
            isUnread: true,
            isPinned: false,
            dateText: "Yesterday"
        )
        #expect(single == "Mom, 1 unread message, Call me, Yesterday")
    }
}
