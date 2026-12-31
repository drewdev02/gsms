import SwiftUI

/// One message found by the sidebar search: the conversation, a matching excerpt and the date.
struct MessageSearchRowView: View {
    let hit: MessageSearchHit
    let fontScale: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(hit.conversationTitle)
                    .font(.scaled(.subheadline, by: fontScale, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(ConversationRowFormatter.dateText(for: hit.sentAt, now: .now, calendar: .current))
                    .font(.scaled(.caption1, by: fontScale))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(hit.excerpt)
                .font(.scaled(.subheadline, by: fontScale))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
