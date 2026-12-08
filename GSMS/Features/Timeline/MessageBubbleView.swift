import AppKit
import GSMSDomain
import SwiftUI

enum MessageQuotePlaceholder {
    struct Display: Equatable {
        let author: String
        let preview: String
    }

    static func resolve(quotedMessage: Message?, replyToMessageID: String?) -> Display? {
        if let quotedMessage {
            return Display(
                author: quotedMessage.isOutgoing ? "You" : quotedMessage.senderName,
                preview: quotedMessage.body
            )
        }
        guard let replyToMessageID,
              !replyToMessageID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return Display(author: "Quoted message", preview: "Load earlier messages to view")
    }
}

struct MessageBubbleView: View {
    @Bindable var store: ChatStore
    let item: TimelineMessageItem
    let quotedMessage: Message?
    let isRCS: Bool
    let onReply: () -> Void
    let onRetry: () -> Void
    let onJumpToQuoted: ((MessageID) -> Void)?

    @State fileprivate var isHovering = false
    @State fileprivate var showReactionPicker = false
    @State fileprivate var showForwardSheet = false
    @State fileprivate var showDeleteConfirmation = false

    fileprivate var message: Message { item.message }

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
                    .overlay(alignment: message.isOutgoing ? .leading : .trailing) {
                        hoverReactButton
                            .alignmentGuide(message.isOutgoing ? .leading : .trailing) { d in
                                message.isOutgoing ? d[.trailing] : d[.leading]
                            }
                    }
                    .onHover { isHovering = $0 }

                if !message.isTombstone, !message.reactions.isEmpty {
                    ReactionPillsView(
                        reactions: message.reactions,
                        myParticipantID: myParticipantID
                    ) { emoji in
                        Task { await store.toggleReaction(emoji, on: message) }
                    }
                }

                if shouldShowFooter {
                    footerRow
                }
            }
            .frame(maxWidth: 480, alignment: message.isOutgoing ? .trailing : .leading)

            if !message.isOutgoing {
                Spacer(minLength: 80)
            }
        }
        .padding(.top, topClusterPadding)
        .sheet(isPresented: $showForwardSheet) {
            ForwardMessageSheet(store: store, message: message)
        }
        .confirmationDialog(
            "Delete this message?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task { await store.deleteMessage(message) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var hoverReactButton: some View {
        if !message.isTombstone && !isPendingOrFailed {
            Button {
                showReactionPicker = true
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(Circle().fill(.regularMaterial))
                    .overlay(Circle().strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.5))
                    // Transparent gutter so hover isn't lost between bubble and button.
                    .padding(message.isOutgoing ? .trailing : .leading, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovering || showReactionPicker ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .help("Add Reaction")
            .popover(isPresented: $showReactionPicker, arrowEdge: .top) {
                ReactionPickerPopover { emoji in
                    showReactionPicker = false
                    Task { await store.toggleReaction(emoji, on: message) }
                }
            }
        }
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
                if let quoteDisplay = MessageQuotePlaceholder.resolve(
                    quotedMessage: quotedMessage,
                    replyToMessageID: message.replyToMessageID
                ) {
                    quotePreview(for: quoteDisplay, targetID: quotedMessage?.id)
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
                        .font(.system(size: 13 * store.preferences.fontScale))
                        .foregroundStyle(message.isOutgoing ? .white : .primary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                }

                if let previewURL = LinkMetadataStore.extractFirstHTTPSURL(
                    from: message.body,
                    enabled: store.preferences.showLinkPreviews
                ) {
                    LinkPreviewCardView(url: previewURL, isOutgoing: message.isOutgoing)
                }
            }
            .padding(.horizontal, isCompact ? 10 : 12)
            .padding(.vertical, isCompact ? 5 : 8)
            .background(bubbleShape.fill(bubbleBackgroundColor))
            .overlay(
                bubbleShape.strokeBorder(borderColor, lineWidth: borderWidth)
            )
            .contextMenu {
                if !message.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        copyBodyToPasteboard()
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                }

                Button {
                    onReply()
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }

                if !isPendingOrFailed {
                    Button {
                        showReactionPicker = true
                    } label: {
                        Label("React…", systemImage: "face.smiling")
                    }

                    Button {
                        showForwardSheet = true
                    } label: {
                        Label("Forward…", systemImage: "arrowshape.turn.up.forward")
                    }
                }

                if message.status == .failed {
                    Button {
                        onRetry()
                    } label: {
                        Label("Retry Send", systemImage: "arrow.clockwise")
                    }
                }

                Divider()

                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}

private extension MessageBubbleView {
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
                        .font(.caption2.weight(.semibold))
                    Text(quote.preview)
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

    var footerRow: some View {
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

    var shouldShowFooter: Bool {
        item.isLastInCluster || message.status == .sending || message.status == .failed
    }

    var outgoingStatusText: String? {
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

    var bubbleBackgroundColor: Color {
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

    var borderColor: Color {
        if message.status == .failed {
            return Color.red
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

    func copyBodyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.body, forType: .string)
    }
}
