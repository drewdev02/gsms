import GSMSDomain
import SwiftUI

struct MainWorkspaceView: View {
    @Bindable var store: ChatStore
    @State private var showSignOutConfirmation = false
    @State private var showNewConversationNotice = false

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
        } detail: {
            VStack(spacing: 0) {
                ConnectionHealthBanner(store: store)
                detailContent
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    showNewConversationNotice = true
                } label: {
                    Label("New Message", systemImage: "square.and.pencil")
                }
                .help("New Message")

                Button {
                    Task { await store.refreshConversations() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isSyncing)

                Button {
                    Task { await store.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "bolt.horizontal.circle")
                }

                Button(role: .destructive) {
                    showSignOutConfirmation = true
                } label: {
                    Label("Sign Out & Unpair", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
        .navigationTitle(store.selectedConversation?.title ?? "GSMS")
        .confirmationDialog(
            "Sign out and unpair this Mac from Google Messages?",
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out & Unpair", role: .destructive) {
                Task { await store.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New Conversation", isPresented: $showNewConversationNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The New Conversation composer sheet will be wired in Task 10.")
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let conversation = store.selectedConversation {
            VStack(spacing: 12) {
                Text(conversation.title)
                    .font(.title2.weight(.semibold))
                Text("\(store.timelineModel.messages(for: conversation.id).count) message(s) loaded")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(
                "Select a Conversation",
                systemImage: "message",
                description: Text("Choose a conversation in the sidebar to read and send SMS/RCS messages.")
            )
        }
    }
}
