import GSMSDomain
import SwiftUI

/// The rows of the timeline: history paging, day dividers, messages and the typing indicator.
extension TimelineView {
    func timelineLazyStack(
        messages: [Message],
        highlight: TimelineSearchHighlight,
        proxy: ScrollViewProxy
    ) -> some View {
        let messagesByID = Dictionary(
            messages.map { ($0.id.rawValue, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let rows = TimelineGrouping.buildRows(
            from: messages,
            isGroupConversation: conversation.isGroup
        )
        let typer = store.timelineModel.typingParticipant(for: conversation.id)

        return LazyVStack(alignment: .leading, spacing: 0) {
            paginationHeader(existingMessages: messages)

            if rows.isEmpty && store.timelineModel.isLoading(for: conversation.id) {
                ProgressView("Loading messages…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else if rows.isEmpty {
                emptyTimelineState
            } else {
                ForEach(rows) { row in
                    rowContent(row, messagesByID: messagesByID, highlight: highlight, proxy: proxy)
                }
            }

            if let typer {
                TypingIndicatorBubble(
                    senderLabel: conversation.isGroup
                        ? TimelineGrouping.typerDisplayLabel(for: typer, in: conversation)
                        : "",
                    fontScale: store.preferences.fontScale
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

    @ViewBuilder
    func paginationHeader(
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
    func rowContent(
        _ row: TimelineDisplayRow,
        messagesByID: [String: Message],
        highlight: TimelineSearchHighlight,
        proxy: ScrollViewProxy
    ) -> some View {
        switch row {
        case .dayDivider(_, let label):
            HStack {
                Spacer()
                Text(label)
                    .font(.scaled(.caption2, by: store.preferences.fontScale, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.quaternary))
                Spacer()
            }
            .padding(.vertical, 10)
        case .message(let item):
            let quoted = item.message.replyToMessageID.flatMap { messagesByID[$0] }
            let isActive = item.message.id == highlight.activeID
            let isMatch = highlight.matches.contains(item.message.id)
            let isFlashed = item.message.id == flashedMessageID
            MessageBubbleView(
                store: store,
                item: item,
                quotedMessage: quoted,
                conversationIsRCS: conversation.isRCS,
                reactionPickerMessageID: $reactionPickerMessageID,
                onJumpToQuoted: { targetID in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(Self.messageRowID(targetID), anchor: .center)
                    }
                },
                perform: { command in
                    perform(command, on: item.message)
                }
            )
            .padding(.horizontal, isMatch ? 4 : 0)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(highlightFill(isActive: isActive, isMatch: isMatch, isFlashed: isFlashed))
            )
            .id(row.id)
        }
    }

    func highlightFill(isActive: Bool, isMatch: Bool, isFlashed: Bool) -> Color {
        if isActive { return Color.yellow.opacity(0.24) }
        if isMatch { return Color.yellow.opacity(0.10) }
        if isFlashed { return Color.accentColor.opacity(0.18) }
        return Color.clear
    }

    var emptyTimelineState: some View {
        ContentUnavailableView {
            Label("No Messages Yet", systemImage: "bubble.left.and.bubble.right")
        } description: {
            Text("Send a message below to start the conversation, or reload if messages are still syncing.")
        } actions: {
            Button("Reload Messages") {
                Task { await store.loadInitialMessagesIfNeeded(for: conversation.id) }
            }
            .buttonStyle(.bordered)
            .disabled(store.timelineModel.isLoading(for: conversation.id))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    func jumpToLatestButton(proxy: ScrollViewProxy) -> some View {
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
}
