import AppKit
import GSMSDomain
import SwiftUI

/// The menu bar. Each item calls the same store method as the matching view, so menus and views stay in step.
@MainActor
struct AppCommands: Commands {
    let store: ChatStore
    let appLock: AppLockController
    let appDelegate: AppDelegate
    let updates: Updates
    /// Not the window's undo manager: Edit ▸ Undo shares that one with the composer, and the composer
    /// clears it on every conversation switch, which archiving itself causes.
    let archiveUndoManager: UndoManager

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            CheckForUpdatesItem(updates: updates)
        }

        CommandGroup(replacing: .newItem) {
            Button("New Conversation") {
                appDelegate.showMainWindow()
                store.isPresentingNewConversation = true
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!canAccessWorkspace)
        }

        // Single View menu: the system sidebar toggle, then the text size items.
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            textSizeItems
        }

        CommandMenu("Conversations") {
            conversationMenuItems
        }

        CommandMenu("Message") {
            messageMenuItems
        }

        CommandMenu("Navigate") {
            navigateMenuItems
        }

        CommandMenu("Privacy") {
            Button("Lock GSMS") {
                appLock.lockNow()
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!appLock.isConfigured || appLock.isLocked)
        }
    }

    @ViewBuilder
    private var textSizeItems: some View {
        Button("Increase Text Size") {
            store.preferences.fontScale = AppPreferences.clampFontScale(store.preferences.fontScale + 0.05)
        }
        .keyboardShortcut("=", modifiers: .command)

        Button("Decrease Text Size") {
            store.preferences.fontScale = AppPreferences.clampFontScale(store.preferences.fontScale - 0.05)
        }
        .keyboardShortcut("-", modifiers: .command)

        Button("Actual Size") {
            store.preferences.fontScale = 1.0
        }
        .keyboardShortcut("0", modifiers: .command)
    }

    @ViewBuilder
    private var conversationMenuItems: some View {
        Button("Reload Conversations") {
            Task { await store.refreshConversations() }
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(!canAccessWorkspace || store.isSyncing)

        Button("Mark All as Read") {
            Task { await store.markAllConversationsRead() }
        }
        .disabled(!canAccessWorkspace || store.conversationsModel.totalUnreadCount == 0)

        Divider()

        selectedConversationItems

        Divider()

        Button("Reconnect to Phone") {
            Task { await store.reconnect() }
        }
        .disabled(!canAccessWorkspace || !canReconnect)

        Divider()

        selectConversationItems
    }

    /// Actions for the selected conversation. Titles follow its state, as in the sidebar's context menu.
    @ViewBuilder
    private var selectedConversationItems: some View {
        let conversation = store.selectedConversation
        let isPinned = conversation.map { store.conversationsModel.isPinned($0.id) } ?? false
        let isUnread = conversation.map { store.conversationsModel.isEffectiveUnread($0) } ?? false

        Button(isPinned ? "Unpin (Local)" : "Pin (Local)") {
            guard let id = store.selectedConversationID else { return }
            store.togglePin(for: id)
        }
        .disabled(!canActOnSelection)

        if isUnread {
            Button("Mark as Read") {
                guard let id = store.selectedConversationID else { return }
                Task { await store.toggleLocalUnread(for: id) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!canActOnSelection)
        } else {
            Button("Mark as Unread (Local)") {
                guard let id = store.selectedConversationID else { return }
                Task { await store.toggleLocalUnread(for: id) }
            }
            .disabled(!canActOnSelection)
        }

        Button(conversation?.isMuted == true ? "Unmute" : "Mute Notifications") {
            guard let id = store.selectedConversationID else { return }
            Task { await store.toggleMute(for: id) }
        }
        .disabled(!canActOnSelection)

        Button(conversation?.isArchived == true ? "Unarchive Conversation" : "Archive Conversation") {
            guard let conversation = store.selectedConversation else { return }
            let undoManager = archiveUndoManager
            Task {
                await store.setArchived(!conversation.isArchived, for: conversation.id, undoManager: undoManager)
            }
        }
        .keyboardShortcut("a", modifiers: [.control, .command])
        .disabled(!canActOnSelection)

        Button("Delete Conversation…") {
            guard let id = store.selectedConversationID else { return }
            store.conversationPendingDeletionID = id
        }
        .disabled(!canActOnSelection)
    }

    /// ⌘1–⌘9 jump to the first nine conversations in the sidebar. Names are hidden while the app is locked.
    @ViewBuilder
    private var selectConversationItems: some View {
        let conversations = Array(store.conversationsModel.filtered.prefix(9).enumerated())
        ForEach(conversations, id: \.element.id) { index, conversation in
            let slot = index + 1
            Button(
                ConversationMenuTitle.selectTitle(
                    slot: slot,
                    name: appLock.isLocked ? nil : conversation.title
                )
            ) {
                Task { await store.selectConversation(conversation.id) }
            }
            .keyboardShortcut(KeyEquivalent(Character("\(slot)")), modifiers: .command)
            .disabled(!canAccessWorkspace)
        }
    }

    /// Actions for the focused message, which the timeline sets. ⌘C is left to Edit ▸ Copy.
    @ViewBuilder
    private var messageMenuItems: some View {
        messageButton(.reply, "Reply")
            .keyboardShortcut("r", modifiers: [.option, .command])
        messageButton(.react, "React…")
            .keyboardShortcut("e", modifiers: [.option, .command])
        messageButton(.forward, "Forward…")
            .keyboardShortcut("f", modifiers: [.shift, .command])

        Divider()

        messageButton(.copy, "Copy Message")
        messageButton(.retry, "Retry Send")

        Divider()

        messageButton(.delete, "Delete…")
    }

    private func messageButton(_ command: MessageCommand, _ title: LocalizedStringKey) -> some View {
        Button(title) {
            store.perform(command)
        }
        .disabled(!canAccessWorkspace || !store.canPerform(command))
    }

    @ViewBuilder
    private var navigateMenuItems: some View {
        Button("Quick Switcher") {
            appDelegate.showMainWindow()
            store.isPresentingQuickSwitcher.toggle()
        }
        .keyboardShortcut("k", modifiers: .command)
        .disabled(!canAccessWorkspace)

        Button("Search Conversations") {
            appDelegate.showMainWindow()
            store.sidebarSearchFocusTrigger += 1
        }
        .keyboardShortcut("f", modifiers: [.option, .command])
        .disabled(!canAccessWorkspace)

        Divider()

        Button("Find in Conversation") {
            store.isPresentingTimelineSearch = true
        }
        .keyboardShortcut("f", modifiers: .command)
        .disabled(!canAccessWorkspace || store.selectedConversationID == nil)

        Button("Find Next Match") {
            store.timelineSearchNextTrigger += 1
        }
        .keyboardShortcut("g", modifiers: .command)
        .disabled(!canAccessWorkspace || !store.isPresentingTimelineSearch)

        Button("Find Previous Match") {
            store.timelineSearchPreviousTrigger += 1
        }
        .keyboardShortcut("g", modifiers: [.command, .shift])
        .disabled(!canAccessWorkspace || !store.isPresentingTimelineSearch)
    }

    private var canAccessWorkspace: Bool {
        isPaired && !appLock.isLocked
    }

    private var canActOnSelection: Bool {
        canAccessWorkspace && store.selectedConversation != nil
    }

    private var canReconnect: Bool {
        !(store.isSyncing
            || store.isReconnecting
            || store.connectionHealth == .connecting
            || store.connectionHealth == .reconnecting)
    }

    private var isPaired: Bool {
        if case .paired = store.pairingPhase {
            return true
        }
        return false
    }
}

enum ConversationMenuTitle {
    static let maxNameLength = 32

    /// The title for the conversation in `slot`. Pass a nil name while the app is locked.
    static func selectTitle(slot: Int, name: String?) -> String {
        guard let name else { return "Conversation \(slot)" }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Conversation \(slot)" }
        guard trimmed.count > maxNameLength else { return trimmed }
        return String(trimmed.prefix(maxNameLength - 1)) + "…"
    }
}
