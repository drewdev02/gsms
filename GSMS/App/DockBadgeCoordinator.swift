import AppKit
import Foundation
import GSMSDomain

struct DockUnreadItem: Equatable, Identifiable {
    let id: ConversationID
    let title: String
    let unreadCount: Int
}

enum DockBadgeCoordinator {
    static let maxDisplayedCount = 99
    static let defaultMenuLimit = 5

    static func badgeLabel(for totalUnreadCount: Int) -> String? {
        guard totalUnreadCount > 0 else { return nil }
        if totalUnreadCount > maxDisplayedCount {
            return "\(maxDisplayedCount)+"
        }
        return "\(totalUnreadCount)"
    }

    static func buildDockMenuModel(
        from conversations: [Conversation],
        unreadOverlayIDs: Set<ConversationID> = [],
        limit: Int = defaultMenuLimit
    ) -> [DockUnreadItem] {
        guard limit > 0 else { return [] }

        let unread = conversations.compactMap { conv -> (Conversation, DockUnreadItem)? in
            guard !conv.isArchived, !conv.isMuted else { return nil }
            let count = conv.unreadCount > 0
                ? conv.unreadCount
                : (unreadOverlayIDs.contains(conv.id) ? 1 : 0)
            guard count > 0 else { return nil }
            let item = DockUnreadItem(
                id: conv.id,
                title: sanitizedTitle(conv.title),
                unreadCount: count
            )
            return (conv, item)
        }

        let sorted = unread.sorted { lhs, rhs in
            if lhs.0.lastMessageAt != rhs.0.lastMessageAt {
                return lhs.0.lastMessageAt > rhs.0.lastMessageAt
            }
            return lhs.0.id.rawValue < rhs.0.id.rawValue
        }

        return Array(sorted.prefix(limit).map(\.1))
    }

    @MainActor
    static func makeDockMenu(
        items: [DockUnreadItem],
        onSelectConversation: @escaping @MainActor (ConversationID) -> Void,
        onMarkAllRead: @escaping @MainActor () -> Void,
        onNewConversation: @escaping @MainActor () -> Void
    ) -> NSMenu {
        let menu = NSMenu(title: "GSMS")

        if !items.isEmpty {
            let header = NSMenuItem(title: "Unread Conversations", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)

            for entry in items {
                let title = "\(entry.title) (\(entry.unreadCount))"
                let menuItem = makeActionMenuItem(title: title) {
                    onSelectConversation(entry.id)
                }
                menu.addItem(menuItem)
            }

            menu.addItem(.separator())
            menu.addItem(makeActionMenuItem(title: "Mark All as Read", action: onMarkAllRead))
            menu.addItem(.separator())
        }

        menu.addItem(makeActionMenuItem(title: "New Conversation…", action: onNewConversation))
        return menu
    }

    @MainActor
    private static func makeActionMenuItem(
        title: String,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let target = ClosureMenuTarget(handler: action)
        let item = NSMenuItem(
            title: title,
            action: #selector(ClosureMenuTarget.invoke(_:)),
            keyEquivalent: ""
        )
        item.target = target
        item.representedObject = target
        return item
    }

    private static func sanitizedTitle(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            if CharacterSet.newlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) {
                return " "
            }
            return Character(scalar)
        }
        let collapsed = String(scalars)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed.isEmpty ? "Conversation" : collapsed
    }
}

@MainActor
private final class ClosureMenuTarget: NSObject {
    private let handler: @MainActor () -> Void

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}
