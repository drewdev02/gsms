import GSMSDomain
import SwiftUI

struct MainWorkspaceView: View {
    @Bindable var store: ChatStore
    @Bindable var appLock: AppLockController
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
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
            .sheet(isPresented: $store.isPresentingQuickSwitcher) {
                QuickSwitcherModal(store: store)
            }
        }
        .onChange(of: store.selectedConversationID) { _, _ in
            store.isPresentingTimelineSearch = false
            store.timelineSearchQuery = ""
            store.focusedMessageID = nil
            store.messageCommandRequest = nil
        }
        .onChange(of: store.sidebarSearchFocusTrigger) { _, _ in
            columnVisibility = .all
        }
        .toolbar {
            ToolbarItemGroup {
                if appLock.isConfigured {
                    Button {
                        appLock.lockNow()
                    } label: {
                        Label("Lock GSMS", systemImage: "lock.fill")
                    }
                    .disabled(appLock.isLocked)
                    .help("Lock GSMS (⌘L)")
                }

                Button {
                    store.isPresentingNewConversation = true
                } label: {
                    Label("New Message", systemImage: "square.and.pencil")
                }
                .help("New Message (⌘N)")
            }
        }
        .navigationTitle(store.selectedConversation?.title ?? "GSMS")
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
