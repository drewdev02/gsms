import AppKit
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

    @State var isNearBottom = true
    @State var anchorMessageID: MessageID?
    @State var isDropTargeted = false
    @State var activeMatchIndex = 0
    /// The message whose reaction picker is open.
    @State var reactionPickerMessageID: MessageID?
    @State var forwardingMessage: Message?
    @State var deleteCandidate: Message?
    /// A message briefly highlighted after a scroll from search.
    @State var flashedMessageID: MessageID?

    let bottomAnchorID = "timeline-bottom-anchor"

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
                    TimelineFindBar(
                        query: $store.timelineSearchQuery,
                        matchCount: searchMatches.count,
                        activeIndex: activeMatchIndex,
                        focusTrigger: store.timelineSearchFocusTrigger,
                        onStep: { delta in
                            stepSearchMatch(delta: delta, matches: searchMatches, proxy: proxy)
                        },
                        onDone: {
                            store.isPresentingTimelineSearch = false
                            store.timelineSearchQuery = ""
                        }
                    )
                    Divider()
                }

                ZStack(alignment: .bottomTrailing) {
                    timelineScrollContent(messages: messages, highlight: highlight, proxy: proxy)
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
                        .onChange(of: store.timelineScrollTargetID) { _, _ in
                            handleScrollTarget(proxy: proxy)
                        }
                        .onChange(of: store.messageCommandRequest) { _, _ in
                            handleCommandRequest(proxy: proxy)
                        }

                    if !isNearBottom && !messages.isEmpty {
                        jumpToLatestButton(proxy: proxy)
                    }
                }
            }
            .task {
                // A scroll target or Message-menu command may already be waiting when this timeline appears.
                handleScrollTarget(proxy: proxy)
                handleCommandRequest(proxy: proxy)
            }
            .onExitCommand {
                if store.isPresentingTimelineSearch {
                    store.isPresentingTimelineSearch = false
                    store.timelineSearchQuery = ""
                } else {
                    store.focusedMessageID = nil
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
            .sheet(item: $forwardingMessage) { message in
                ForwardMessageSheet(store: store, message: message)
            }
            .confirmationDialog(
                "Delete this message?",
                isPresented: isDeleteDialogPresented,
                titleVisibility: .visible,
                presenting: deleteCandidate
            ) { message in
                Button("Delete", role: .destructive) {
                    Task { await store.deleteMessage(message) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { message in
                Text(MessagePresentation.deleteConfirmationDetail(for: message))
            }
        }
    }

    private var isDeleteDialogPresented: Binding<Bool> {
        Binding(
            get: { deleteCandidate != nil },
            set: { isPresented in
                if !isPresented {
                    deleteCandidate = nil
                }
            }
        )
    }
}

struct TimelineSearchHighlight {
    let matches: Set<MessageID>
    let activeID: MessageID?
}

extension TimelineView {
    static func messageRowID(_ id: MessageID) -> String {
        "msg-\(id.rawValue)"
    }

    func timelineScrollContent(
        messages: [Message],
        highlight: TimelineSearchHighlight,
        proxy: ScrollViewProxy
    ) -> some View {
        ScrollView {
            timelineLazyStack(messages: messages, highlight: highlight, proxy: proxy)
        }
        .task(id: flashedMessageID) {
            guard flashedMessageID != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled {
                flashedMessageID = nil
            }
        }
        .onChange(of: conversation.id) { _, _ in
            anchorMessageID = nil
            isNearBottom = true
            activeMatchIndex = 0
            store.focusedMessageID = nil
            reactionPickerMessageID = nil
            forwardingMessage = nil
            deleteCandidate = nil
            if !handleScrollTarget(proxy: proxy) {
                scrollToBottom(proxy: proxy, animated: false)
            }
        }
        .onChange(of: messages.count) { oldCount, newCount in
            if handleScrollTarget(proxy: proxy) {
                return
            }
            if let anchor = anchorMessageID {
                anchorMessageID = nil
                proxy.scrollTo(Self.messageRowID(anchor), anchor: .top)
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

    /// Scrolls to the message from sidebar search once it is loaded. Returns false if it is not loaded yet.
    @discardableResult
    func handleScrollTarget(proxy: ScrollViewProxy) -> Bool {
        guard let targetID = store.timelineScrollTargetID,
              store.timelineModel.messages(for: conversation.id).contains(where: { $0.id == targetID })
        else {
            return false
        }
        store.timelineScrollTargetID = nil
        flashedMessageID = targetID
        proxy.scrollTo(Self.messageRowID(targetID), anchor: .center)
        return true
    }

    /// Runs a Message-menu command on the focused message, the same way the context menu does.
    func handleCommandRequest(proxy: ScrollViewProxy) {
        guard let request = store.messageCommandRequest else { return }
        store.messageCommandRequest = nil
        guard let message = store.timelineModel.messages(for: conversation.id)
            .first(where: { $0.id == request.messageID }),
            request.command.isAvailable(for: message)
        else {
            return
        }
        // Builds the row if the lazy stack has not drawn it yet; a minimal scroll if it is off screen.
        proxy.scrollTo(Self.messageRowID(message.id))
        perform(request.command, on: message)
    }

    /// Runs a command on a message. Shared by the context menu, the hover button and the Message menu.
    func perform(_ command: MessageCommand, on message: Message) {
        store.focusedMessageID = message.id
        switch command {
        case .reply:
            store.draftsModel.setReply(message.id, for: conversation.id)
            store.scheduleSnapshotSave()
        case .react:
            reactionPickerMessageID = message.id
        case .forward:
            forwardingMessage = message
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(message.body, forType: .string)
        case .retry:
            Task { await store.retryMessage(message) }
        case .delete:
            deleteCandidate = message
        }
    }

    func stepSearchMatch(delta: Int, matches: [MessageID], proxy: ScrollViewProxy) {
        guard !matches.isEmpty else { return }
        activeMatchIndex = (activeMatchIndex + delta + matches.count) % matches.count
        scrollToActiveMatch(in: matches, proxy: proxy)
    }

    func scrollToActiveMatch(in matches: [MessageID], proxy: ScrollViewProxy) {
        guard matches.indices.contains(activeMatchIndex) else { return }
        let targetID = matches[activeMatchIndex]
        withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo(Self.messageRowID(targetID), anchor: .center)
        }
    }

    func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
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
