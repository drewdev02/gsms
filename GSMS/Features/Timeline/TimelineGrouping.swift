import Foundation
import GSMSDomain

enum TimelineDisplayRow: Identifiable, Equatable {
    case dayDivider(date: Date, label: String)
    case message(TimelineMessageItem)

    var id: String {
        switch self {
        case .dayDivider(let date, _):
            return "day-\(Int64(date.timeIntervalSince1970))"
        case .message(let item):
            return "msg-\(item.id.rawValue)"
        }
    }
}

struct TimelineMessageItem: Identifiable, Equatable {
    let message: Message
    let showSenderName: Bool
    let isFirstInCluster: Bool
    let isLastInCluster: Bool

    var id: MessageID { message.id }
}

enum TimelineGrouping {
    private static let clusterWindowSeconds: TimeInterval = 5 * 60

    static func buildRows(
        from messages: [Message],
        isGroupConversation: Bool,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> [TimelineDisplayRow] {
        guard !messages.isEmpty else { return [] }

        var rows: [TimelineDisplayRow] = []
        rows.reserveCapacity(messages.count + 4)

        for index in messages.indices {
            let current = messages[index]
            let previous = index > 0 ? messages[index - 1] : nil
            let next = index + 1 < messages.count ? messages[index + 1] : nil

            let startsNewDay = previous.map {
                !calendar.isDate($0.sentAt, inSameDayAs: current.sentAt)
            } ?? true

            if startsNewDay {
                let dayStart = calendar.startOfDay(for: current.sentAt)
                let label = dayLabel(for: current.sentAt, now: now, calendar: calendar)
                rows.append(.dayDivider(date: dayStart, label: label))
            }

            let groupedWithPrevious = previous.map {
                belongsToSameCluster($0, current, calendar: calendar)
            } ?? false
            let groupedWithNext = next.map {
                belongsToSameCluster(current, $0, calendar: calendar)
            } ?? false

            let isFirst = !groupedWithPrevious
            let isLast = !groupedWithNext
            let showSender = isGroupConversation && !current.isOutgoing && isFirst

            rows.append(
                .message(
                    TimelineMessageItem(
                        message: current,
                        showSenderName: showSender,
                        isFirstInCluster: isFirst,
                        isLastInCluster: isLast
                    )
                )
            )
        }

        return rows
    }

    static func dayLabel(
        for date: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return "Today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private static func belongsToSameCluster(
        _ earlier: Message,
        _ later: Message,
        calendar: Calendar
    ) -> Bool {
        guard !earlier.isTombstone, !later.isTombstone else { return false }
        guard earlier.isOutgoing == later.isOutgoing else { return false }
        guard calendar.isDate(earlier.sentAt, inSameDayAs: later.sentAt) else { return false }
        let delta = later.sentAt.timeIntervalSince(earlier.sentAt)
        guard delta >= 0, delta <= clusterWindowSeconds else { return false }

        if earlier.isOutgoing {
            return true
        }
        if !earlier.participantID.isEmpty || !later.participantID.isEmpty {
            return earlier.participantID == later.participantID
        }
        return earlier.senderName == later.senderName
    }

    static func typerDisplayLabel(for rawIdentifier: String, in conversation: Conversation) -> String {
        let matched = conversation.participants.first { participant in
            if participant.id.rawValue == rawIdentifier || participant.formattedNumber == rawIdentifier {
                return true
            }
            return PhoneNormalization.hasEquivalentDigits(participant.normalizedNumber, rawIdentifier)
        }
        return matched?.name ?? rawIdentifier
    }
}
