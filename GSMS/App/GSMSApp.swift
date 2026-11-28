import AppKit
import GSMSData
import GSMSDomain
import SwiftUI

@main
struct GSMSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: ChatStore
    private let isTestHost: Bool

    init() {
        let runningInTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.isTestHost = runningInTests
        let isDemo = runningInTests || CommandLine.arguments.contains("-uiTestingDemo")
        let initiallyPaired = CommandLine.arguments.contains("-uiTestingPaired")
        let longHistory = CommandLine.arguments.contains("-uiTestingLongHistory")
        let backend: any MessagesBackend = isDemo
            ? FakeBackend(initiallyPaired: initiallyPaired, longHistory: longHistory)
            : LibGMBackend()
        let snapshotStore: LaunchSnapshotStore? = runningInTests ? nil : LaunchSnapshotStore()
        let contactsResolver: (any ContactsResolving)? = runningInTests ? nil : MacContactsResolver()
        let preferences = AppPreferences(
            defaults: runningInTests
                ? (UserDefaults(suiteName: "com.gsms.tests.app.\(ProcessInfo.processInfo.processIdentifier)")
                    ?? .standard)
                : .standard
        )

        let createdStore = ChatStore(
            backend: backend,
            browser: WebViewSignIn(),
            snapshotStore: snapshotStore,
            contactsResolver: contactsResolver,
            preferences: preferences
        )
        if !runningInTests {
            createdStore.notifier = Self.makeNotifier(for: createdStore)
        }

        _store = State(initialValue: createdStore)
    }

    private static func makeNotifier(for store: ChatStore) -> SystemNotifier {
        SystemNotifier(
            onSelectConversation: { [weak store] conversationID in
                Task { @MainActor in
                    if let delegate = NSApp.delegate as? AppDelegate {
                        delegate.showMainWindow()
                    } else {
                        NSApp.activate(ignoringOtherApps: true)
                        let targetWindow = NSApp.windows.first {
                            $0.canBecomeMain && $0.sheetParent == nil && !($0 is NSPanel)
                        }
                        targetWindow?.makeKeyAndOrderFront(nil)
                        store?.windowVisibilityChanged(true)
                    }
                    await store?.selectConversation(conversationID)
                }
            },
            onQuickReply: { [weak store] conversationID, replyText in
                await store?.sendQuickReply(text: replyText, to: conversationID)
            },
            onMarkRead: { [weak store] conversationID in
                await store?.markConversationReadIfNeeded(conversationID)
            },
            onCopyOTP: { [weak store] code in
                store?.copyOTPToPasteboard(code)
            }
        )
    }

    var body: some Scene {
        Window("GSMS", id: "main") {
            Group {
                if case .paired = store.pairingPhase {
                    MainWorkspaceView(store: store)
                } else {
                    SignInPairingView(flow: store.signInFlow)
                }
            }
            .frame(minWidth: 780, minHeight: 540)
            .background {
                if !isTestHost {
                    WindowAccessor { window in
                        appDelegate.registerMainWindow(window)
                    }
                }
            }
            .task {
                appDelegate.store = store
                updateDockBadge(count: store.conversationsModel.totalUnreadCount)
                await store.start()
            }
            .onChange(of: store.conversationsModel.totalUnreadCount) { _, newCount in
                updateDockBadge(count: newCount)
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Conversation") {
                    appDelegate.showMainWindow()
                    store.isPresentingNewConversation = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!isPaired)
            }

            CommandMenu("Conversations") {
                Button("Reload Conversations") {
                    Task { await store.refreshConversations() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!isPaired || store.isSyncing)

                Button("Mark Selected as Read") {
                    guard let id = store.selectedConversationID else { return }
                    Task { await store.markConversationReadIfNeeded(id) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!isPaired || store.selectedConversationID == nil)

                Button("Mark All as Read") {
                    Task { await store.markAllConversationsRead() }
                }
                .disabled(!isPaired || store.conversationsModel.totalUnreadCount == 0)

                Divider()

                Button(archiveMenuTitle) {
                    guard let id = store.selectedConversationID else { return }
                    Task { await store.toggleArchive(for: id) }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!isPaired || store.selectedConversationID == nil)
            }
        }
    }

    private var isPaired: Bool {
        if case .paired = store.pairingPhase {
            return true
        }
        return false
    }

    private var archiveMenuTitle: String {
        store.selectedConversation?.isArchived == true ? "Unarchive Conversation" : "Archive Conversation"
    }

    private func updateDockBadge(count: Int) {
        guard !isTestHost else { return }
        NSApp.dockTile.badgeLabel = DockBadgeCoordinator.badgeLabel(for: count)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            onResolve(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onResolve(nsView.window)
        }
    }
}
