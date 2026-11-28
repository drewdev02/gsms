import GSMSDomain
import SwiftUI

struct SidebarView: View {
    @Bindable var store: ChatStore
    @State private var pendingDeleteConversation: Conversation?

    var body: some View {
        let model = store.conversationsModel
        List(selection: selectionBinding) {
            ForEach(model.filtered) { conversation in
                ConversationRowView(
                    conversation: conversation,
                    isPinned: model.isPinned(conversation.id),
                    isUnread: model.isEffectiveUnread(conversation),
                    density: store.preferences.messageDensity
                )
                .tag(conversation.id)
                .contextMenu {
                    contextMenuItems(for: conversation)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(
            text: Binding(
                get: { model.searchQuery },
                set: { model.searchQuery = $0 }
            ),
            prompt: "Search messages or contacts"
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            folderPicker
        }
        .overlay {
            emptyOverlay
        }
        .alert(
            "Delete Conversation?",
            isPresented: deleteConfirmationBinding,
            presenting: pendingDeleteConversation
        ) { conversation in
            Button("Delete", role: .destructive) {
                Task { await store.deleteConversation(conversation.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { conversation in
            Text("Delete \"\(conversation.title)\" from Google Messages on your phone?")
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

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingDeleteConversation != nil },
            set: { isPresented in
                if !isPresented { pendingDeleteConversation = nil }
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var emptyOverlay: some View {
        if store.conversationsModel.filtered.isEmpty {
            ContentUnavailableView(
                store.isSyncing ? "Syncing conversations..." : "No conversations",
                systemImage: "bubble.left.and.bubble.right",
                description: Text(emptyDescription)
            )
        }
    }

    private var emptyDescription: String {
        if !store.conversationsModel.searchQuery.isEmpty {
            return "No matching conversations or contacts."
        }
        return store.conversationsModel.selectedFolder == .archived
            ? "Archived conversations will appear here."
            : "Start a new conversation or wait for your phone to sync."
    }

    @ViewBuilder
    private func contextMenuItems(for conversation: Conversation) -> some View {
        let isPinned = store.conversationsModel.isPinned(conversation.id)
        let isUnread = store.conversationsModel.isEffectiveUnread(conversation)

        Button {
            store.togglePin(for: conversation.id)
        } label: {
            Label(isPinned ? "Unpin (Local)" : "Pin (Local)", systemImage: isPinned ? "pin.slash" : "pin")
        }

        Button {
            Task { await store.toggleLocalUnread(for: conversation.id) }
        } label: {
            Label(
                isUnread ? "Mark as Read" : "Mark as Unread (Local)",
                systemImage: isUnread ? "envelope.open" : "envelope.badge"
            )
        }

        Button {
            Task { await store.toggleMute(for: conversation.id) }
        } label: {
            Label(
                conversation.isMuted ? "Unmute" : "Mute Notifications",
                systemImage: conversation.isMuted ? "bell" : "bell.slash"
            )
        }

        Button {
            Task { await store.toggleArchive(for: conversation.id) }
        } label: {
            Label(
                conversation.isArchived ? "Move to Inbox" : "Archive",
                systemImage: conversation.isArchived ? "tray.and.arrow.up" : "archivebox"
            )
        }

        Divider()

        Button(role: .destructive) {
            pendingDeleteConversation = conversation
        } label: {
            Label("Delete Conversation", systemImage: "trash")
        }
    }
}
