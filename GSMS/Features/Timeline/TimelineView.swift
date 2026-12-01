import GSMSDomain
import SwiftUI
import UniformTypeIdentifiers

enum TimelineSearch {
    static func matchingMessageIDs(in messages: [Message], query: String) -> [MessageID] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return messages.compactMap { message in
            guard !message.isTombstone else { return nil }
            let bodyMatch = message.body.localizedStandardContains(trimmed)
            let attachmentMatch = message.attachments.contains {
                $0.fileName.localizedStandardContains(trimmed)
            }
            return (bodyMatch || attachmentMatch) ? message.id : nil
        }
    }
}

struct TimelineView: View {
    @Bindable var store: ChatStore
    let conversation: Conversation

    @State fileprivate var isNearBottom = true
    @State fileprivate var anchorMessageID: MessageID?
    @State fileprivate var isDropTargeted = false
    @State fileprivate var activeMatchIndex = 0
    @FocusState fileprivate var isFindFieldFocused: Bool

    fileprivate let bottomAnchorID = "timeline-bottom-anchor"

    var body: some View {
        let messages = store.timelineModel.messages(for: conversation.id)
        let searchMatches =
            store.isPresentingTimelineSearch
            ? TimelineSearch.matchingMessageIDs(in: messages, query: store.timelineSearchQuery)
            : []
        let highlight = TimelineSearchHighlight(
            matches: Set(searchMatches),
            activeID: searchMatches.indices.contains(activeMatchIndex) ? searchMatches[activeMatchIndex] : nil
        )

        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if store.isPresentingTimelineSearch {
                    findBar(matches: searchMatches, proxy: proxy)
                    Divider()
                }

                ZStack(alignment: .bottomTrailing) {
                    timelineScrollContent(messages: messages, highlight: highlight, proxy: proxy)
                        .onChange(of: store.isPresentingTimelineSearch) { _, isPresented in
                            if isPresented { isFindFieldFocused = true }
                        }
                        .onChange(of: store.timelineSearchQuery) { _, newQuery in
                            let updated = TimelineSearch.matchingMessageIDs(in: messages, query: newQuery)
                            activeMatchIndex = max(0, updated.count - 1)
                            scrollToActiveMatch(in: updated, proxy: proxy)
                        }
                        .onChange(of: store.timelineSearchNextTrigger) { _, _ in
                            stepSearchMatch(delta: 1, matches: searchMatches, proxy: proxy)
                        }
                        .onChange(of: store.timelineSearchPreviousTrigger) { _, _ in
                            stepSearchMatch(delta: -1, matches: searchMatches, proxy: proxy)
                        }

                    if !isNearBottom && !messages.isEmpty {
                        jumpToLatestButton(proxy: proxy)
                    }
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
}

private struct TimelineSearchHighlight {
    let matches: Set<MessageID>
    let activeID: MessageID?
}

extension TimelineView {
    fileprivate func timelineScrollContent(
        messages: [Message],
        highlight: TimelineSearchHighlight,
        proxy: ScrollViewProxy
    ) -> some View {
        ScrollView {
            timelineLazyStack(messages: messages, highlight: highlight, proxy: proxy)
        }
        .onChange(of: conversation.id) { _, _ in
            anchorMessageID = nil
            isNearBottom = true
            activeMatchIndex = 0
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
        .onChange(of: store.timelineModel.typingParticipant(for: conversation.id)) { _, newValue in
            if newValue != nil && isNearBottom {
                scrollToBottom(proxy: proxy, animated: true)
            }
        }
    }

    fileprivate func timelineLazyStack(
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
    fileprivate func findBar(matches: [MessageID], proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Find in conversation…", text: $store.timelineSearchQuery)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .focused($isFindFieldFocused)
                .onSubmit {
                    stepSearchMatch(delta: 1, matches: matches, proxy: proxy)
                }

            if !store.timelineSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(matches.isEmpty ? "No matches" : "\(min(activeMatchIndex + 1, matches.count)) of \(matches.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                stepSearchMatch(delta: -1, matches: matches, proxy: proxy)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(matches.isEmpty)

            Button {
                stepSearchMatch(delta: 1, matches: matches, proxy: proxy)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(matches.isEmpty)

            Spacer()

            Button("Done") {
                store.isPresentingTimelineSearch = false
                store.timelineSearchQuery = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    fileprivate func stepSearchMatch(delta: Int, matches: [MessageID], proxy: ScrollViewProxy) {
        guard !matches.isEmpty else { return }
        activeMatchIndex = (activeMatchIndex + delta + matches.count) % matches.count
        scrollToActiveMatch(in: matches, proxy: proxy)
    }

    fileprivate func scrollToActiveMatch(in matches: [MessageID], proxy: ScrollViewProxy) {
        guard matches.indices.contains(activeMatchIndex) else { return }
        let targetID = matches[activeMatchIndex]
        withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo("msg-\(targetID.rawValue)", anchor: .center)
        }
    }

    @ViewBuilder
    fileprivate func paginationHeader(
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
    fileprivate func rowContent(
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
            let isActive = item.message.id == highlight.activeID
            let isMatch = highlight.matches.contains(item.message.id)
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
            .padding(.horizontal, isMatch ? 4 : 0)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isActive
                            ? Color.yellow.opacity(0.24)
                            : (isMatch ? Color.yellow.opacity(0.10) : Color.clear)
                    )
            )
            .id(row.id)
        }
    }

    fileprivate var emptyTimelineState: some View {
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

    fileprivate func jumpToLatestButton(proxy: ScrollViewProxy) -> some View {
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

    fileprivate func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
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
