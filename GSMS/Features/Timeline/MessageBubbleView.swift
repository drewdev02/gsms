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
    let conversationIsRCS: Bool
    @Binding var reactionPickerMessageID: MessageID?
    let onJumpToQuoted: ((MessageID) -> Void)?
    /// Runs a command on this message. The timeline shows any sheet or dialog the command needs.
    let perform: (MessageCommand) -> Void

    @State private var isHovering = false
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var message: Message { item.message }
    var fontScale: Double { store.preferences.fontScale }
    var isIncreasedContrast: Bool { colorSchemeContrast == .increased }
    private var isFocused: Bool { store.focusedMessageID == message.id }

    private var isReactionPickerOpen: Bool {
        reactionPickerMessageID == message.id
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isOutgoing {
                Spacer(minLength: 80)
            }

            VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: 3) {
                if item.showSenderName {
                    Text(message.senderName)
                        .font(.scaled(.caption2, by: fontScale, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }

                bubbleSurface
                    .overlay(alignment: message.isOutgoing ? .leading : .trailing) {
                        hoverReactButton
                    }
                    .onHover { isHovering = $0 }

                if !message.isTombstone, !message.reactions.isEmpty {
                    ReactionPillsView(
                        reactions: message.reactions,
                        myParticipantID: myParticipantID,
                        fontScale: fontScale
                    ) { emoji in
                        Task { await store.toggleReaction(emoji, on: message) }
                    }
                }

                if shouldShowFooter {
                    footerRow
                }
            }
            .frame(maxWidth: 480, alignment: message.isOutgoing ? .trailing : .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(MessagePresentation.bubbleLabel(for: message, myParticipantID: myParticipantID))
            .accessibilityActions {
                ForEach(MessageCommand.allCases.filter { $0.isAvailable(for: message) }, id: \.self) { command in
                    Button(MessagePresentation.commandTitle(command)) {
                        perform(command)
                    }
                }
            }

            if !message.isOutgoing {
                Spacer(minLength: 80)
            }
        }
        .padding(.top, topClusterPadding)
    }

    @ViewBuilder
    private var hoverReactButton: some View {
        if !message.isTombstone && !isPendingOrFailed {
            Button {
                perform(.react)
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
            .opacity(isHovering || isReactionPickerOpen ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .help("Add Reaction")
            // The React action is also in the bubble's accessibility actions.
            .accessibilityHidden(true)
            .popover(isPresented: reactionPickerBinding, arrowEdge: .top) {
                ReactionPickerPopover { emoji in
                    reactionPickerMessageID = nil
                    Task { await store.toggleReaction(emoji, on: message) }
                }
            }
        }
    }

    private var reactionPickerBinding: Binding<Bool> {
        Binding(
            get: { isReactionPickerOpen },
            set: { isOpen in
                if !isOpen {
                    reactionPickerMessageID = nil
                }
            }
        )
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
            contentBubble
        }
    }

    private var contentBubble: some View {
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

            if hasBody {
                bodyText
            }

            if store.preferences.showLinkPreviews,
               let previewURL = MessageBodyCache.entry(for: message.body, outgoing: message.isOutgoing).previewURL {
                LinkPreviewCardView(url: previewURL, isOutgoing: message.isOutgoing, fontScale: fontScale)
            }
        }
        .padding(.horizontal, isCompact ? 10 : 12)
        .padding(.vertical, isCompact ? 5 : 8)
        .background(bubbleShape.fill(bubbleFill))
        .overlay(
            bubbleShape.strokeBorder(borderColor, lineWidth: borderWidth)
        )
        .overlay {
            if isFocused {
                bubbleShape
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        // Simultaneous so text selection and links still get their clicks.
        .simultaneousGesture(
            TapGesture().onEnded { store.focusedMessageID = message.id }
        )
        .contextMenu {
            if MessageCommand.copy.isAvailable(for: message) {
                Button { perform(.copy) } label: { Label("Copy", systemImage: "doc.on.doc") }
            }

            Button { perform(.reply) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }

            if MessageCommand.react.isAvailable(for: message) {
                Button { perform(.react) } label: { Label("React…", systemImage: "face.smiling") }
            }

            if MessageCommand.forward.isAvailable(for: message) {
                Button { perform(.forward) } label: {
                    Label("Forward…", systemImage: "arrowshape.turn.up.forward")
                }
            }

            if MessageCommand.retry.isAvailable(for: message) {
                Button { perform(.retry) } label: { Label("Retry Send", systemImage: "arrow.clockwise") }
            }

            Divider()

            Button(role: .destructive) { perform(.delete) } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
