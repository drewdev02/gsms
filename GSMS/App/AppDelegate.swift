import AppKit
import Foundation
import GSMSDomain

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var store: ChatStore?
    var openMainWindowHandler: (@MainActor () -> Void)?
    private weak var mainWindow: NSWindow?
    private var isExplicitQuit = false
    private var menuBarController: MenuBarController?
    private var hotKeyManager: GlobalHotKeyManager?

    private var isTestHost: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func configurePhase2Accessories(store: ChatStore) {
        self.store = store
        guard !isTestHost else { return }
        store.preferences.onAccessoryPreferencesChanged = { [weak self] in
            self?.syncMenuBarAndHotKey()
        }
        if menuBarController == nil {
            menuBarController = MenuBarController(store: store) { [weak self, weak store] conversationID in
                self?.showMainWindow()
                if let conversationID {
                    Task { await store?.selectConversation(conversationID) }
                }
            }
        }
        if hotKeyManager == nil {
            hotKeyManager = GlobalHotKeyManager { [weak self] in
                self?.toggleMainWindowFromHotKey()
            }
        }
        syncMenuBarAndHotKey()
    }

    func syncMenuBarAndHotKey() {
        guard !isTestHost, let store else { return }
        menuBarController?.sync(
            showMenuBarItem: store.preferences.showMenuBarItem,
            unreadCount: store.conversationsModel.totalUnreadCount
        )
        hotKeyManager?.setEnabled(store.preferences.globalHotKeyEnabled)
    }

    private func toggleMainWindowFromHotKey() {
        if let window = mainWindow, NSApp.isActive, window.isVisible, window.isKeyWindow {
            window.orderOut(nil)
            store?.windowVisibilityChanged(false)
        } else {
            showMainWindow()
        }
    }

    func registerMainWindow(_ window: NSWindow?) {
        guard !isTestHost, let window else { return }
        guard window.sheetParent == nil, !(window is NSPanel) else { return }
        if mainWindow !== window {
            mainWindow = window
            window.isReleasedWhenClosed = false
            window.delegate = self
            store?.windowVisibilityChanged(window.isVisible)
            syncFocusState()
        }
    }

    func showMainWindow() {
        let window = mainWindow ?? NSApp.windows.first {
            $0.canBecomeMain && $0.sheetParent == nil && !($0 is NSPanel)
        }
        NSApp.activate(ignoringOtherApps: true)
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else if let openMainWindowHandler, mainWindow == nil || window?.isVisible == false {
            openMainWindowHandler()
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.makeKeyAndOrderFront(nil)
        }
        store?.windowVisibilityChanged(true)
        syncFocusState()
    }

    static func shouldHideOnClose(
        isExplicitQuit: Bool,
        isTestHost: Bool,
        isMainWindow: Bool,
        hideWindowOnClose: Bool
    ) -> Bool {
        !isExplicitQuit && !isTestHost && isMainWindow && hideWindowOnClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let shouldHide = Self.shouldHideOnClose(
            isExplicitQuit: isExplicitQuit,
            isTestHost: isTestHost,
            isMainWindow: sender === mainWindow,
            hideWindowOnClose: store?.preferences.hideWindowOnClose ?? true
        )
        store?.windowVisibilityChanged(false)
        guard shouldHide else {
            return true
        }
        sender.orderOut(nil)
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        store?.windowVisibilityChanged(true)
        syncFocusState()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        syncFocusState()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        store?.windowVisibilityChanged(false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        store?.windowVisibilityChanged(true)
        syncFocusState()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        syncFocusState()
    }

    func applicationDidResignActive(_ notification: Notification) {
        syncFocusState()
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        showMainWindow()
        return false
    }

    private func syncFocusState() {
        guard !isTestHost else { return }
        if menuBarController?.isPopoverShown == true {
            store?.appFocusChanged(false)
            return
        }
        let isVisible = mainWindow?.isVisible ?? false
        let isActiveAndKey = NSApp.isActive && isVisible && (mainWindow?.isKeyWindow ?? false)
        store?.appFocusChanged(isActiveAndKey)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let store, case .paired = store.pairingPhase else { return nil }
        let items = DockBadgeCoordinator.buildDockMenuModel(
            from: store.conversationsModel.all,
            unreadOverlayIDs: store.conversationsModel.unreadOverlayIDs
        )
        return DockBadgeCoordinator.makeDockMenu(
            items: items,
            onSelectConversation: { [weak self, weak store] id in
                self?.showMainWindow()
                Task { await store?.selectConversation(id) }
            },
            onMarkAllRead: { [weak store] in
                Task { await store?.markAllConversationsRead() }
            },
            onNewConversation: { [weak self, weak store] in
                self?.showMainWindow()
                store?.isPresentingNewConversation = true
            }
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        menuBarController?.detach()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isExplicitQuit = true
        guard !isTestHost, let store else {
            return .terminateNow
        }

        Task { @MainActor in
            var replied = false
            let replyOnce: () -> Void = {
                guard !replied else { return }
                replied = true
                sender.reply(toApplicationShouldTerminate: true)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                replyOnce()
            }
            await store.flushBeforeTermination()
            replyOnce()
        }
        return .terminateLater
    }
}
