import GSMSDomain
import SwiftUI
import UniformTypeIdentifiers

struct TimelineView: View {
    @Bindable var store: ChatStore
    let conversation: Conversation

    @State private var isNearBottom = true
    @State private var anchorMessageID: MessageID?
    @State private var isDropTargeted = false

    private let bottomAnchorID = "timeline-bottom-anchor"

    var body: some View {
        let messages = store.timelineModel.messages(for: conversation.id)
        let messagesByID = Dictionary(
            messages.map { ($0.id.rawValue, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let rows = TimelineGrouping.buildRows(
            from: messages,
            isGroupConversation: conversation.isGroup
        )
        let typer = store.timelineModel.typingParticipant(for: conversation.id)

        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        paginationHeader(existingMessages: messages)

                        if rows.isEmpty && store.timelineModel.isLoading(for: conversation.id) {
                            ProgressView("Loading messages…")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else if rows.isEmpty {
                            emptyTimelineState
                        } else {
                            ForEach(rows) { row in
                                rowContent(
                                    row,
                                    messagesByID: messagesByID,
                                    proxy: proxy
                                )
                            }
                        }

                        if let typer {
                            TypingIndicatorBubble(
                                senderLabel: conversation.isGroup
                                    ? TimelineGrouping.typerDisplayLabel(for: typer, in: conversation)
                                    : ""
                            )
                            .padding(.top, 8)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(bottomAnchorID)
                            .onAppear { isNearBottom = true }
                            .onDisappear { isNearBottom = false }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .onChange(of: conversation.id) { _, _ in
                    anchorMessageID = nil
                    isNearBottom = true
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onChange(of: messages.count) { oldCount, newCount in
                    if let anchor = anchorMessageID {
                        anchorMessageID = nil
                        proxy.scrollTo("msg-\(anchor.rawValue)", anchor: .top)
                        return
                    }
                    guard newCount > oldCount else { return }
                    let latestOutgoing = messages.last?.isOutgoing ?? false
                    if isNearBottom || latestOutgoing {
                        scrollToBottom(proxy: proxy, animated: true)
                    }
                }
                .onChange(of: typer) { _, newValue in
                    if newValue != nil && isNearBottom {
                        scrollToBottom(proxy: proxy, animated: true)
                    }
                }

                if !isNearBottom && !rows.isEmpty {
                    jumpToLatestButton(proxy: proxy)
                }
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                let targetConversationID = conversation.id
                return ComposerAttachmentLoader.handleDrop(providers: providers) { attachments, _ in
                    for attachment in attachments {
                        store.draftsModel.addAttachment(attachment, for: targetConversationID)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func paginationHeader(
        existingMessages: [Message]
    ) -> some View {
        let isLoading = store.timelineModel.isLoading(for: conversation.id)
        if store.timelineModel.hasMore(for: conversation.id) {
            HStack {
                Spacer()
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Load Earlier Messages") {
                        anchorMessageID = existingMessages.first?.id
                        Task {
                            await store.loadMoreHistory(for: conversation.id)
                            anchorMessageID = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
            }
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private func rowContent(
        _ row: TimelineDisplayRow,
        messagesByID: [String: Message],
        proxy: ScrollViewProxy
    ) -> some View {
        switch row {
        case .dayDivider(_, let label):
            HStack {
                Spacer()
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.quaternary))
                Spacer()
            }
            .padding(.vertical, 10)
        case .message(let item):
            let quoted = item.message.replyToMessageID.flatMap { messagesByID[$0] }
            MessageBubbleView(
                store: store,
                item: item,
                quotedMessage: quoted,
                isRCS: conversation.isRCS,
                onReply: {
                    store.draftsModel.setReply(item.message.id, for: conversation.id)
                    store.scheduleSnapshotSave()
                },
                onRetry: {
                    Task { await store.retryMessage(item.message) }
                },
                onJumpToQuoted: { targetID in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo("msg-\(targetID.rawValue)", anchor: .center)
                    }
                }
            )
            .id(row.id)
        }
    }

    private var emptyTimelineState: some View {
        ContentUnavailableView(
            "No Messages Yet",
            systemImage: "bubble.left.and.bubble.right",
            description: Text("Send a message below to start the conversation.")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func jumpToLatestButton(proxy: ScrollViewProxy) -> some View {
        Button {
            scrollToBottom(proxy: proxy, animated: true)
        } label: {
            Label("Jump to Latest", systemImage: "arrow.down.circle.fill")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .shadow(radius: 4, y: 2)
        .padding(.trailing, 18)
        .padding(.bottom, 14)
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
        if animated {
            withAnimation(.easeOut(duration: 0.2), action)
        } else {
            action()
        }
    }
}
