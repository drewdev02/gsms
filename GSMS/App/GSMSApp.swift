import AppKit
import GSMSData
import GSMSDomain
import SwiftUI

@main
struct GSMSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: ChatStore
    @State private var appLock: AppLockController
    private let isTestHost: Bool
    private let updates: Updates

    init() {
        let runningInTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.isTestHost = runningInTests
        let isDemo = runningInTests || CommandLine.arguments.contains("-uiTestingDemo")
        let initiallyPaired = CommandLine.arguments.contains("-uiTestingPaired")
        let longHistory = CommandLine.arguments.contains("-uiTestingLongHistory")
        let backend: any MessagesBackend =
            isDemo
            ? FakeBackend(initiallyPaired: initiallyPaired, longHistory: longHistory)
            : LibGMBackend()
        let snapshotStore: LaunchSnapshotStore? = isDemo ? nil : LaunchSnapshotStore()
        let mediaCacheStore: MediaCacheStore? =
            if runningInTests {
                nil
            } else if isDemo {
                MediaCacheStore(
                    directoryURL: FileManager.default.temporaryDirectory
                        .appendingPathComponent("gsms-demo-media", isDirectory: true)
                )
            } else {
                nil
            }
        let contactsResolver: (any ContactsResolving)? = isDemo ? nil : MacContactsResolver()
        let demoDefaultsSuite =
            runningInTests
            ? "com.gsms.tests.app.\(ProcessInfo.processInfo.processIdentifier)"
            : "com.gsms.demo"
        let appDefaults = isDemo
            ? (UserDefaults(suiteName: demoDefaultsSuite) ?? .standard)
            : .standard
        let preferences = AppPreferences(defaults: appDefaults)
        let appLock = (isDemo || runningInTests)
            ? AppLockController.isolated(defaults: appDefaults)
            : AppLockController(defaults: appDefaults)

        let createdStore = ChatStore(
            backend: backend,
            browser: WebViewSignIn(),
            snapshotStore: snapshotStore,
            mediaCacheStore: mediaCacheStore,
            contactsResolver: contactsResolver,
            preferences: preferences
        )
        if !runningInTests {
            createdStore.notifier = Self.makeNotifier(for: createdStore, appLock: appLock)
        }

        _store = State(initialValue: createdStore)
        _appLock = State(initialValue: appLock)
        updates = Updates.makeForCurrentLaunch(
            runningInTests: runningInTests,
            arguments: CommandLine.arguments
        )
    }

    private static func makeNotifier(for store: ChatStore, appLock: AppLockController) -> SystemNotifier {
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
                guard !appLock.isLocked else { return }
                await store?.sendQuickReply(text: replyText, to: conversationID)
            },
            onMarkRead: { [weak store] conversationID in
                guard !appLock.isLocked else { return }
                await store?.markConversationReadIfNeeded(conversationID)
            },
            onCopyOTP: { [weak store] code in
                guard !appLock.isLocked else { return }
                store?.copyOTPToPasteboard(code)
            },
            isAppLocked: { appLock.isLocked },
            onOpenApp: {
                (NSApp.delegate as? AppDelegate)?.showMainWindow()
            }
        )
    }

    var body: some Scene {
        Window("GSMS", id: "main") {
            Group {
                if appLock.isLocked {
                    AppLockScreen(appLock: appLock, store: store)
                } else if case .paired = store.pairingPhase {
                    MainWorkspaceView(store: store, appLock: appLock)
                } else {
                    SignInPairingView(flow: store.signInFlow)
                }
            }
            .frame(minWidth: 780, minHeight: 540)
            .preferredColorScheme(store.preferences.appearanceMode.colorScheme)
            .background {
                if !isTestHost {
                    WindowAccessor { window in
                        appDelegate.registerMainWindow(window)
                    }
                    OpenWindowBridgeView { action in
                        appDelegate.openMainWindowHandler = action
                    }
                }
            }
            .task {
                appDelegate.configurePhase2Accessories(store: store, appLock: appLock)
                updateDockBadge(count: appLock.isLocked ? 0 : store.conversationsModel.totalUnreadCount)
                await store.start()
            }
            .onChange(of: store.conversationsModel.totalUnreadCount) { _, newCount in
                updateDockBadge(count: appLock.isLocked ? 0 : newCount)
                appDelegate.syncMenuBarAndHotKey()
            }
            .onChange(of: appLock.isLocked) { _, isLocked in
                updateDockBadge(count: isLocked ? 0 : store.conversationsModel.totalUnreadCount)
            }
            .onChange(of: store.preferences.showMenuBarItem) { _, _ in
                appDelegate.syncMenuBarAndHotKey()
            }
            .onChange(of: store.preferences.globalHotKeyEnabled) { _, _ in
                appDelegate.syncMenuBarAndHotKey()
            }
        }
        .commands {
            AppCommands(
                store: store,
                appLock: appLock,
                appDelegate: appDelegate,
                updates: updates
            )
        }
        .defaultSize(width: 1040, height: 680)
        // Always start with the window: the menu bar icon that could reopen it is off by default.
        .defaultLaunchBehavior(.presented)

        Settings {
            SettingsView(store: store, appLock: appLock)
                .preferredColorScheme(store.preferences.appearanceMode.colorScheme)
        }
    }

    private func updateDockBadge(count: Int) {
        guard !isTestHost else { return }
        NSApp.dockTile.badgeLabel = DockBadgeCoordinator.badgeLabel(for: count)
    }
}

private struct OpenWindowBridgeView: View {
    @Environment(\.openWindow) private var openWindow
    let register: (@escaping @MainActor () -> Void) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                register { openWindow(id: "main") }
            }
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
