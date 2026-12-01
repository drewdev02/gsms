import AppKit
import GSMSDomain
import SwiftUI

enum MenuBarBadgeFormatter {
    static func statusTitle(unreadCount: Int) -> String? {
        guard unreadCount > 0 else { return nil }
        return unreadCount > 99 ? "99+" : "\(unreadCount)"
    }

    static func accessibilityLabel(unreadCount: Int) -> String {
        switch unreadCount {
        case ...0:
            return "GSMS"
        case 1:
            return "GSMS: 1 unread message"
        default:
            return "GSMS: \(unreadCount) unread messages"
        }
    }
}

@MainActor
protocol StatusBarItemHosting: AnyObject {
    var isAttached: Bool { get }
    var isPopoverShown: Bool { get }
    func attach()
    func update(title: String?, accessibilityLabel: String)
    func closePopover()
    func detach()
}

@MainActor
final class SystemStatusBarHost: NSObject, StatusBarItemHosting {
    private let makePopoverRoot: () -> AnyView
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?

    var isAttached: Bool {
        statusItem != nil
    }

    var isPopoverShown: Bool {
        popover?.isShown == true
    }

    init(makePopoverRoot: @escaping () -> AnyView) {
        self.makePopoverRoot = makePopoverRoot
        super.init()
    }

    func attach() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let symbol = NSImage(
                systemSymbolName: "message.badge.filled.fill",
                accessibilityDescription: "GSMS"
            ) ?? NSImage(systemSymbolName: "message.fill", accessibilityDescription: "GSMS")
            symbol?.isTemplate = true
            button.image = symbol
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        let createdPopover = NSPopover()
        createdPopover.behavior = .transient
        createdPopover.contentSize = NSSize(width: 340, height: 400)
        popover = createdPopover
        statusItem = item
    }

    func update(title: String?, accessibilityLabel: String) {
        guard let button = statusItem?.button else { return }
        button.title = title.map { " \($0)" } ?? ""
        button.setAccessibilityLabel(accessibilityLabel)
    }

    func closePopover() {
        popover?.performClose(nil)
    }

    func detach() {
        closePopover()
        popover = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.contentViewController = NSHostingController(rootView: makePopoverRoot())
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

@MainActor
final class MenuBarController {
    private let host: any StatusBarItemHosting

    var isPopoverShown: Bool {
        host.isPopoverShown
    }

    init(host: any StatusBarItemHosting) {
        self.host = host
    }

    convenience init(
        store: ChatStore,
        appLock: AppLockController,
        onOpenMainWindow: @escaping @MainActor (ConversationID?) -> Void
    ) {
        weak var weakHost: SystemStatusBarHost?
        let statusHost = SystemStatusBarHost {
            AnyView(
                MenuBarPopoverView(
                    store: store,
                    appLock: appLock,
                    onOpenMainWindow: onOpenMainWindow,
                    onClosePopover: { weakHost?.closePopover() }
                )
            )
        }
        weakHost = statusHost
        self.init(host: statusHost)
    }

    func sync(showMenuBarItem: Bool, unreadCount: Int) {
        guard showMenuBarItem else {
            if host.isAttached {
                host.detach()
            }
            return
        }
        if !host.isAttached {
            host.attach()
        }
        host.update(
            title: MenuBarBadgeFormatter.statusTitle(unreadCount: unreadCount),
            accessibilityLabel: MenuBarBadgeFormatter.accessibilityLabel(unreadCount: unreadCount)
        )
    }

    func detach() {
        if host.isAttached {
            host.detach()
        }
    }
}
