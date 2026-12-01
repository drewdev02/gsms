import GSMSDomain
import SwiftUI

struct MainWorkspaceView: View {
    @Bindable var store: ChatStore
    @State private var showSignOutConfirmation = false

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
        } detail: {
            VStack(spacing: 0) {
                ConnectionHealthBanner(store: store)
                detailContent
            }
            .overlay(alignment: .top) {
                OTPToastBanner(store: store)
            }
        }
        .overlay {
            if store.isPresentingQuickSwitcher {
                ZStack {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .onTapGesture {
                            store.isPresentingQuickSwitcher = false
                        }
                    QuickSwitcherModal(store: store) {
                        store.isPresentingQuickSwitcher = false
                    }
                    .padding(.top, 60)
                }
            }
        }
        .onChange(of: store.selectedConversationID) { _, _ in
            store.isPresentingTimelineSearch = false
            store.timelineSearchQuery = ""
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    store.isPresentingNewConversation = true
                } label: {
                    Label("New Message", systemImage: "square.and.pencil")
                }
                .help("New Message (⌘N)")

                Button {
                    Task { await store.refreshConversations() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isSyncing || store.isReconnecting)

                Button {
                    Task { await store.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "bolt.horizontal.circle")
                }
                .disabled(
                    store.isSyncing
                        || store.isReconnecting
                        || store.connectionHealth == .connecting
                        || store.connectionHealth == .reconnecting
                )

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
        .sheet(isPresented: $store.isPresentingNewConversation) {
            NewConversationSheet(store: store)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let conversation = store.selectedConversation {
            VStack(spacing: 0) {
                TimelineView(store: store, conversation: conversation)
                Divider()
                ComposerView(store: store, conversation: conversation)
                    .id(conversation.id)
            }
        } else {
            ContentUnavailableView(
                "Select a Conversation",
                systemImage: "message",
                description: Text("Choose a conversation in the sidebar to read and send SMS/RCS messages.")
            )
        }
    }
}
