import GSMSDomain
import SwiftUI

struct ConversationRowView: View {
    let conversation: Conversation
    let isPinned: Bool
    let isUnread: Bool
    var density: MessageDensity = .comfortable

    var body: some View {
        HStack(spacing: 10) {
            unreadIndicator
            AvatarView(
                title: conversation.title,
                hexColor: conversation.avatarHexColor,
                isGroup: conversation.isGroup,
                size: density == .compact ? 30 : 36
            )
            detailsColumn
        }
        .padding(.vertical, density == .compact ? 1 : 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var unreadIndicator: some View {
        Circle()
            .fill(isUnread ? Color.accentColor : Color.clear)
            .frame(width: 8, height: 8)
    }

    private var detailsColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(conversation.title)
                    .font(.headline)
                    .fontWeight(isUnread ? .bold : .semibold)
                    .lineLimit(1)
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if conversation.isMuted {
                    Image(systemName: "bell.slash.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(conversation.lastMessageAt, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Text(conversation.snippet.isEmpty ? "No messages yet" : conversation.snippet)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(conversation.isRCS ? "RCS" : "SMS")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var accessibilitySummary: String {
        var parts = [conversation.title]
        if isUnread { parts.append("unread") }
        if isPinned { parts.append("pinned") }
        if conversation.isMuted { parts.append("muted") }
        parts.append(conversation.isRCS ? "RCS" : "SMS")
        if !conversation.snippet.isEmpty {
            parts.append(conversation.snippet)
        }
        return parts.joined(separator: ", ")
    }
}
