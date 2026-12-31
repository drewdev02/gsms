import AppKit
import GSMSDomain
import SwiftUI

/// The text, quote, footer and colours of a message bubble.
extension MessageBubbleView {
    var hasBody: Bool {
        !message.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var bodyText: some View {
        Text(MessageBodyCache.entry(for: message.body, outgoing: message.isOutgoing).text)
            .font(.scaled(.body, by: fontScale))
            .foregroundStyle(message.isOutgoing ? .white : .primary)
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
    }

    func quotePreview(for quote: MessageQuotePlaceholder.Display, targetID: MessageID?) -> some View {
        Button {
            if let targetID {
                onJumpToQuoted?(targetID)
            } else {
                Task { await store.loadMoreHistory(for: message.conversationID) }
            }
        } label: {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(message.isOutgoing ? Color.white.opacity(0.75) : Color.accentColor)
                    .frame(width: 2.5)
                    .clipShape(Capsule())

                VStack(alignment: .leading, spacing: 1) {
                    Text(quote.author)
                        .font(.scaled(.caption2, by: fontScale, weight: .semibold))
                    Text(quote.preview)
                        .font(.scaled(.caption2, by: fontScale))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(message.isOutgoing ? .white : .primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(quoteFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reply to \(quote.author): \(quote.preview)")
        .accessibilityHint(targetID == nil ? "Loads earlier messages" : "Jumps to the original message")
    }

    var footerRow: some View {
        HStack(spacing: 6) {
            if message.status == .failed {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(failedTextColor)
                    .font(.scaled(.caption2, by: fontScale))
                Text(MessagePresentation.outgoingStatusText(for: message))
                    .font(.scaled(.caption2, by: fontScale))
                    .foregroundStyle(failedTextColor)
                    .lineLimit(1)
                Button {
                    perform(.retry)
                } label: {
                    Text("Retry")
                        .font(.scaled(.caption2, by: fontScale, weight: .semibold))
                        .underline()
                }
                .buttonStyle(.plain)
                .foregroundStyle(failedTextColor)
            } else {
                Text(message.sentAt.formatted(date: .omitted, time: .shortened))
                    .font(.scaled(.caption2, by: fontScale))
                    .foregroundStyle(.secondary)

                if message.isOutgoing {
                    Text("· \(MessagePresentation.outgoingStatusText(for: message))")
                        .font(.scaled(.caption2, by: fontScale))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 6)
    }

    var shouldShowFooter: Bool {
        item.isLastInCluster || message.status == .sending || message.status == .failed
    }

    var bubbleShape: UnevenRoundedRectangle {
        let large: CGFloat = 16
        let small: CGFloat = 5
        let tailBottom: CGFloat = item.isLastInCluster ? small : large
        if message.isOutgoing {
            return UnevenRoundedRectangle(
                topLeadingRadius: large,
                bottomLeadingRadius: large,
                bottomTrailingRadius: tailBottom,
                topTrailingRadius: large,
                style: .continuous
            )
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: large,
            bottomLeadingRadius: tailBottom,
            bottomTrailingRadius: large,
            topTrailingRadius: large,
            style: .continuous
        )
    }

    var usesRCSColor: Bool {
        MessagePresentation.usesRCSColor(transport: message.transport, conversationIsRCS: conversationIsRCS)
    }

    var outgoingFill: BubbleColors.RGB {
        BubbleColors.outgoingFill(
            usesRCS: usesRCSColor,
            failed: message.status == .failed,
            increasedContrast: isIncreasedContrast
        )
    }

    var bubbleFill: Color {
        guard message.isOutgoing else {
            return Color(nsColor: .controlBackgroundColor)
        }
        return outgoingFill.color
    }

    var quoteFill: Color {
        guard message.isOutgoing else {
            return Color.secondary.opacity(0.12)
        }
        return BubbleColors.outgoingInsetFill(over: outgoingFill).color
    }

    var failedTextColor: Color {
        BubbleColors.failedText(increasedContrast: isIncreasedContrast)
    }

    var borderColor: Color {
        if message.status == .failed {
            return BubbleColors.failed.standard.color
        }
        return message.isOutgoing ? Color.clear : Color.secondary.opacity(0.22)
    }

    var borderWidth: CGFloat {
        (message.status == .failed || !message.isOutgoing) ? 0.75 : 0
    }

    var isCompact: Bool {
        store.preferences.messageDensity == .compact
    }

    var topClusterPadding: CGFloat {
        if item.isFirstInCluster {
            return isCompact ? 6 : 10
        }
        return isCompact ? 2 : 3
    }

    var isPendingOrFailed: Bool {
        message.status == .sending || message.status == .failed
    }

    var myParticipantID: String {
        store.resolvedMyParticipantID(for: message.conversationID)
    }
}
