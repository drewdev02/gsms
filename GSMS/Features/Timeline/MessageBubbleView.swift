import AppKit
import GSMSDomain
import SwiftUI

struct MessageBubbleView: View {
    @Bindable var store: ChatStore
    let item: TimelineMessageItem
    let quotedMessage: Message?
    let isRCS: Bool
    let onReply: () -> Void
    let onRetry: () -> Void
    let onJumpToQuoted: ((MessageID) -> Void)?

    private var message: Message { item.message }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isOutgoing {
                Spacer(minLength: 80)
            }

            VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 3) {
                if item.showSenderName {
                    Text(message.senderName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }

                bubbleSurface

                if shouldShowFooter {
                    footerRow
                }
            }
            .frame(maxWidth: 480, alignment: message.isOutgoing ? .trailing : .leading)

            if !message.isOutgoing {
                Spacer(minLength: 80)
            }
        }
        .padding(.top, item.isFirstInCluster ? 10 : 3)
    }

    @ViewBuilder
    private var bubbleSurface: some View {
        if message.isTombstone {
            Text("Message removed")
                .font(.callout.italic())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(Color.secondary.opacity(0.12))
                )
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let quotedMessage {
                    quotePreview(for: quotedMessage)
                }

                ForEach(message.attachments) { attachment in
                    AttachmentBubbleView(
                        store: store,
                        message: message,
                        attachment: attachment,
                        isOutgoing: message.isOutgoing
                    )
                }

                if !message.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(message.body)
                        .font(.body)
                        .foregroundStyle(message.isOutgoing ? .white : .primary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(bubbleShape.fill(bubbleBackgroundColor))
            .overlay(
                bubbleShape.strokeBorder(borderColor, lineWidth: borderWidth)
            )
            .contextMenu {
                Button {
                    copyBodyToPasteboard()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }

                Button {
                    onReply()
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }

                if message.status == .failed {
                    Button {
                        onRetry()
                    } label: {
                        Label("Retry Send", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private func quotePreview(for quoted: Message) -> some View {
        Button {
            onJumpToQuoted?(quoted.id)
        } label: {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(message.isOutgoing ? Color.white.opacity(0.75) : Color.accentColor)
                    .frame(width: 2.5)
                    .clipShape(Capsule())

                VStack(alignment: .leading, spacing: 1) {
                    Text(quoted.isOutgoing ? "You" : quoted.senderName)
                        .font(.caption2.weight(.semibold))
                    Text(quoted.body)
                        .font(.caption2)
                        .lineLimit(1)
                        .opacity(0.85)
                }
            }
            .foregroundStyle(message.isOutgoing ? .white : .primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(message.isOutgoing ? Color.black.opacity(0.16) : Color.secondary.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
    }

    private var footerRow: some View {
        HStack(spacing: 6) {
            if message.status == .failed {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.caption2)
                Text(message.failureReason ?? "Not delivered")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                Button("Retry", action: onRetry)
                    .buttonStyle(.link)
                    .font(.caption2.weight(.semibold))
            } else {
                Text(message.sentAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                if message.isOutgoing, let statusText = outgoingStatusText {
                    Text("· \(statusText)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 6)
    }

    private var shouldShowFooter: Bool {
        item.isLastInCluster || message.status == .sending || message.status == .failed
    }

    private var outgoingStatusText: String? {
        switch message.status {
        case .sending:
            return "Sending…"
        case .sent:
            return isRCS ? "Sent (RCS)" : "Sent"
        case .delivered:
            return "Delivered"
        case .read:
            return "Read"
        case .failed:
            return nil
        }
    }

    private var bubbleShape: UnevenRoundedRectangle {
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

    private var bubbleBackgroundColor: Color {
        if message.isOutgoing {
            if message.status == .failed {
                return Color.red.opacity(0.82)
            }
            return isRCS
                ? Color(red: 0.05, green: 0.45, blue: 0.96)
                : Color(red: 0.10, green: 0.56, blue: 0.42)
        }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var borderColor: Color {
        if message.status == .failed {
            return Color.red
        }
        return message.isOutgoing ? Color.clear : Color.secondary.opacity(0.22)
    }

    private var borderWidth: CGFloat {
        (message.status == .failed || !message.isOutgoing) ? 0.75 : 0
    }

    private func copyBodyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.body, forType: .string)
    }
}
