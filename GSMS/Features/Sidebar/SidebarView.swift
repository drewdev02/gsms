import GSMSDomain
import SwiftUI

struct SidebarView: View {
    @Bindable var store: ChatStore
    @Environment(\.undoManager) private var undoManager
    @FocusState private var isSearchFocused: Bool
    @State private var messageSearch = MessageSearchResults()

    /// Message hits for one query. The sidebar recomputes them shortly after the query changes, not on every redraw.
    private struct MessageSearchResults: Equatable {
        var query = ""
        var hits: [MessageSearchHit] = []
    }

    private var model: ConversationsModel { store.conversationsModel }

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    /// Hits are shown only when they were computed for the query now typed.
    private var hitsAreCurrent: Bool {
        messageSearch.query == trimmedQuery
    }

    private var currentHits: [MessageSearchHit] {
        hitsAreCurrent ? messageSearch.hits : []
    }

    private var pendingDeletion: Conversation? {
        guard let id = store.conversationPendingDeletionID else { return nil }
        return model.all.first { $0.id == id }
    }

    private var showsMenuBarOffer: Bool {
        !store.preferences.showMenuBarItem && !store.preferences.hasAnsweredMenuBarPrompt
    }

    var body: some View {
        VStack(spacing: 0) {
            folderPicker
            conversationList
            if showsMenuBarOffer {
                MenuBarOfferCard(preferences: store.preferences)
            }
        }
        .searchable(text: searchBinding, prompt: "Search messages or contacts")
        .searchFocused($isSearchFocused)
        .onChange(of: store.sidebarSearchFocusTrigger) { _, _ in
            isSearchFocused = true
        }
        .task(id: trimmedQuery) {
            await refreshMessageSearch()
        }
        .alert(
            "Delete Conversation?",
            isPresented: deleteConfirmationBinding,
            presenting: pendingDeletion
        ) { conversation in
            Button("Delete", role: .destructive) {
                store.conversationPendingDeletionID = nil
                Task { await store.deleteConversation(conversation.id) }
            }
            Button("Cancel", role: .cancel) {
                store.conversationPendingDeletionID = nil
            }
        } message: { conversation in
            Text("\"\(conversation.title)\" will be deleted from this Mac and from your Android phone.")
        }
    }

    private var conversationList: some View {
        List(selection: selectionBinding) {
            if isSearching {
                if !model.filtered.isEmpty {
                    Section("Conversations") {
                        conversationRows
                    }
                }
                if !currentHits.isEmpty {
                    Section {
                        ForEach(currentHits) { hit in
                            Button {
                                Task { await store.openMessageSearchHit(hit) }
                            } label: {
                                MessageSearchRowView(hit: hit, fontScale: store.preferences.fontScale)
                            }
                            .buttonStyle(.plain)
                        }
                        // A row, because sidebar lists don't draw section footers.
                        Text("Searches messages loaded on this Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text("Messages")
                    }
                }
            } else {
                conversationRows
            }
        }
        .listStyle(.sidebar)
        .overlay {
            emptyOverlay
        }
    }

    @ViewBuilder
    private var conversationRows: some View {
        ForEach(model.filtered) { conversation in
            conversationRow(for: conversation)
        }
    }

    private func conversationRow(for conversation: Conversation) -> some View {
        ConversationRowView(
            conversation: conversation,
            isPinned: model.isPinned(conversation.id),
            isUnread: model.isEffectiveUnread(conversation),
            isSelected: store.selectedConversationID == conversation.id,
            style: ConversationRowStyle(
                density: store.preferences.messageDensity,
                fontScale: store.preferences.fontScale,
                photoData: store.avatarImageData(for: conversation)
            )
        )
        .tag(conversation.id)
        .contextMenu {
            contextMenuItems(for: conversation)
        }
        .swipeActions(edge: .trailing) {
            Button {
                setArchived(!conversation.isArchived, for: conversation)
            } label: {
                Label(
                    conversation.isArchived ? "Move to Inbox" : "Archive",
                    systemImage: conversation.isArchived ? "tray.and.arrow.up" : "archivebox"
                )
            }
        }
    }

    private var selectionBinding: Binding<ConversationID?> {
        Binding(
            get: { store.selectedConversationID },
            set: { newID in
                Task { await store.selectConversation(newID) }
            }
        )
    }

    private var searchBinding: Binding<String> {
        Binding(
            get: { model.searchQuery },
            set: { model.searchQuery = $0 }
        )
    }

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { isPresented in
                if !isPresented { store.conversationPendingDeletionID = nil }
            }
        )
    }

    private var folderPicker: some View {
        Picker(
            "Folder",
            selection: Binding(
                get: { store.conversationsModel.selectedFolder },
                set: { store.conversationsModel.selectedFolder = $0 }
            )
        ) {
            Text("Inbox").tag(ConversationFolder.inbox)
            Text("Archived").tag(ConversationFolder.archived)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(isSearching)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var emptyOverlay: some View {
        if isSearching {
            // The folder picker is disabled while searching, so this only waits for the message results.
            if model.filtered.isEmpty && hitsAreCurrent && messageSearch.hits.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
            }
        } else if model.filtered.isEmpty {
            ContentUnavailableView(
                store.isSyncing ? "Syncing conversations..." : "No conversations",
                systemImage: "bubble.left.and.bubble.right",
                description: Text(
                    store.conversationsModel.selectedFolder == .archived
                        ? "Archived conversations will appear here."
                        : "Start a new conversation or wait for your phone to sync."
                )
            )
        }
    }

    private func refreshMessageSearch() async {
        let query = trimmedQuery
        guard !query.isEmpty else {
            messageSearch = MessageSearchResults()
            return
        }
        // Wait for a pause in typing; a new query cancels this task.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        messageSearch = MessageSearchResults(query: query, hits: store.messageSearchHits(matching: query))
    }

    private func setArchived(_ archived: Bool, for conversation: Conversation) {
        Task {
            await store.setArchived(archived, for: conversation.id, undoManager: undoManager)
        }
    }

    @ViewBuilder
    private func contextMenuItems(for conversation: Conversation) -> some View {
        let isPinned = store.conversationsModel.isPinned(conversation.id)
        let isUnread = store.conversationsModel.isEffectiveUnread(conversation)

        Button {
            store.togglePin(for: conversation.id)
        } label: {
            Label(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin")
        }
        .help(isPinned ? "Stop pinning this conversation on this Mac" : "Pin this conversation to the top on this Mac")

        Button {
            Task { await store.toggleLocalUnread(for: conversation.id) }
        } label: {
            Label(
                isUnread ? "Mark as Read" : "Mark as Unread",
                systemImage: isUnread ? "envelope.open" : "envelope.badge"
            )
        }
        .help(isUnread ? "Marks the conversation as read" : "Shows an unread dot on this Mac only")

        Button {
            Task { await store.toggleMute(for: conversation.id) }
        } label: {
            Label(
                conversation.isMuted ? "Unmute" : "Mute Notifications",
                systemImage: conversation.isMuted ? "bell" : "bell.slash"
            )
        }

        Button {
            setArchived(!conversation.isArchived, for: conversation)
        } label: {
            Label(
                conversation.isArchived ? "Move to Inbox" : "Archive",
                systemImage: conversation.isArchived ? "tray.and.arrow.up" : "archivebox"
            )
        }

        Divider()

        Button(role: .destructive) {
            store.conversationPendingDeletionID = conversation.id
        } label: {
            Label("Delete Conversation", systemImage: "trash")
        }
    }
}
