import GSMSDomain
import SwiftUI

/// Formats the date and accessibility text for a sidebar row. Takes `now` and a calendar so it can be tested.
enum ConversationRowFormatter {
    /// Time for today, "Yesterday", the weekday within the last week, otherwise a short date.
    static func dateText(for date: Date, now: Date, calendar: Calendar) -> String {
        let locale = Locale.current
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(
                Date.FormatStyle(
                    date: .omitted,
                    time: .shortened,
                    locale: locale,
                    calendar: calendar,
                    timeZone: calendar.timeZone
                )
            )
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        let daysAgo = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
        if (2...6).contains(daysAgo) {
            return date.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide)
            )
        }
        return date.formatted(
            Date.FormatStyle(
                date: .abbreviated,
                time: .omitted,
                locale: locale,
                calendar: calendar,
                timeZone: calendar.timeZone
            )
        )
    }

    /// The start of today and of the days after it, when the date text changes. It must start in the past:
    /// a timeline shows its first entry at once, even if that entry is still in the future.
    static func dayStarts(from now: Date, calendar: Calendar, count: Int = 30) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// One spoken label for the row: name, unread state, pinned, muted, archived, last message, date.
    static func accessibilityLabel(
        for conversation: Conversation,
        isUnread: Bool,
        isPinned: Bool,
        dateText: String
    ) -> String {
        var parts = [conversation.title]
        if conversation.unreadCount == 1 {
            parts.append("1 unread message")
        } else if conversation.unreadCount > 1 {
            parts.append("\(conversation.unreadCount) unread messages")
        } else if isUnread {
            parts.append("marked unread")
        }
        if isPinned { parts.append("pinned") }
        if conversation.isMuted { parts.append("muted") }
        if conversation.isArchived { parts.append("archived") }
        parts.append(conversation.snippet.isEmpty ? "No messages yet" : conversation.snippet)
        parts.append(dateText)
        return parts.joined(separator: ", ")
    }
}

/// How a row looks: density, text scale and the contact photo, if the Mac has one.
struct ConversationRowStyle {
    var density: MessageDensity = .comfortable
    var fontScale: Double = 1.0
    var photoData: Data?
}

struct ConversationRowView: View {
    let conversation: Conversation
    let isPinned: Bool
    let isUnread: Bool
    var isSelected = false
    var style = ConversationRowStyle()

    var body: some View {
        HStack(spacing: 10) {
            unreadIndicator
            AvatarView(
                title: conversation.title,
                hexColor: conversation.avatarHexColor,
                isGroup: conversation.isGroup,
                size: style.density == .compact ? 30 : 36,
                imageData: style.photoData
            )
            detailsColumn
        }
        .padding(.vertical, style.density == .compact ? 1 : 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var unreadIndicator: some View {
        Circle()
            .fill(isUnread ? Color.accentColor : Color.clear)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }

    private var detailsColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(conversation.title)
                    .font(.scaled(.headline, by: style.fontScale, weight: isUnread ? .bold : .semibold))
                    .lineLimit(1)
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.scaled(.caption2, by: style.fontScale))
                        .foregroundStyle(.secondary)
                }
                if conversation.isMuted {
                    Image(systemName: "bell.slash.fill")
                        .font(.scaled(.caption2, by: style.fontScale))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                dateLabel
            }
            HStack(spacing: 6) {
                Text(conversation.snippet.isEmpty ? "No messages yet" : conversation.snippet)
                    .font(.scaled(.subheadline, by: style.fontScale))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if conversation.isArchived {
                    Text("Archived")
                        .font(.scaled(.caption2, by: style.fontScale))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Re-renders at each midnight so "Today", "Yesterday" and weekday labels roll over without a per-second tick.
    private var dateLabel: some View {
        let dayStarts = ConversationRowFormatter.dayStarts(from: .now, calendar: .current)
        // Qualified because the app has its own `TimelineView` for the chat timeline.
        return SwiftUI.TimelineView(.explicit(dayStarts)) { context in
            Text(
                ConversationRowFormatter.dateText(
                    for: conversation.lastMessageAt,
                    now: context.date,
                    calendar: .current
                )
            )
            .font(.scaled(.caption1, by: style.fontScale))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var accessibilityLabel: String {
        ConversationRowFormatter.accessibilityLabel(
            for: conversation,
            isUnread: isUnread,
            isPinned: isPinned,
            dateText: ConversationRowFormatter.dateText(
                for: conversation.lastMessageAt,
                now: .now,
                calendar: .current
            )
        )
    }
}
