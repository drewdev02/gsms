import Foundation
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class MockStatusBarHost: StatusBarItemHosting {
    private(set) var isAttached = false
    var isPopoverShown: Bool { false }
    private(set) var lastTitle: String?
    private(set) var lastAccessibilityLabel: String?
    private(set) var detachCount = 0

    func attach() {
        isAttached = true
    }

    func update(title: String?, accessibilityLabel: String) {
        lastTitle = title
        lastAccessibilityLabel = accessibilityLabel
    }

    func closePopover() {}

    func detach() {
        isAttached = false
        detachCount += 1
    }
}

struct MenuBarStateTests {
    @Test func badgeFormatterFormatsZeroPositiveAndOverflowCounts() {
        #expect(MenuBarBadgeFormatter.statusTitle(unreadCount: 0) == nil)
        #expect(MenuBarBadgeFormatter.statusTitle(unreadCount: 3) == "3")
        #expect(MenuBarBadgeFormatter.statusTitle(unreadCount: 99) == "99")
        #expect(MenuBarBadgeFormatter.statusTitle(unreadCount: 142) == "99+")

        #expect(MenuBarBadgeFormatter.accessibilityLabel(unreadCount: 0) == "GSMS")
        #expect(MenuBarBadgeFormatter.accessibilityLabel(unreadCount: 1) == "GSMS: 1 unread message")
        #expect(MenuBarBadgeFormatter.accessibilityLabel(unreadCount: 3) == "GSMS: 3 unread messages")
    }

    @Test @MainActor func togglingShowMenuBarItemDetachesStatusItemCleanly() {
        let suite = UserDefaults(suiteName: "com.gsms.tests.menubar.\(UUID().uuidString)")!
        let prefs = AppPreferences(defaults: suite)
        prefs.showMenuBarItem = true

        let host = MockStatusBarHost()
        let controller = MenuBarController(host: host)
        controller.sync(showMenuBarItem: prefs.showMenuBarItem, unreadCount: 3)

        #expect(host.isAttached == true)
        #expect(host.lastTitle == "3")
        #expect(host.lastAccessibilityLabel == "GSMS: 3 unread messages")

        prefs.showMenuBarItem = false
        controller.sync(showMenuBarItem: prefs.showMenuBarItem, unreadCount: 3)

        #expect(host.isAttached == false)
        #expect(host.detachCount == 1)
    }
}

struct QuickReplyTargetPinTests {
    private let ana = ConversationID(rawValue: "ana")
    private let bo = ConversationID(rawValue: "bo")
    private let cy = ConversationID(rawValue: "cy")

    @Test func unpinnedTargetFollowsTheShownConversation() {
        let pin = QuickReplyTargetPin()
        #expect(pin.target(shownID: ana) == ana)
        #expect(pin.target(shownID: bo) == bo)
    }

    @Test func reorderWhileTypingDoesNotChangeTheTarget() {
        var pin = QuickReplyTargetPin()
        pin.noteTextChanged(to: "h", shownID: ana)
        // A new message moved Bo to the top of the list.
        #expect(pin.target(shownID: bo) == ana)

        pin.noteTextChanged(to: "hi", shownID: bo)
        #expect(pin.target(shownID: bo) == ana)
    }

    @Test func pinnedTargetIsKeptWhenItDropsOutOfTheRecentList() {
        var pin = QuickReplyTargetPin()
        pin.noteTextChanged(to: "h", shownID: ana)
        // Nothing is shown any more, so there is no fallback to switch to.
        #expect(pin.target(shownID: nil) == ana)
    }

    @Test func explicitPickReplacesThePinAndSticksWhileTyping() {
        var pin = QuickReplyTargetPin()
        pin.noteTextChanged(to: "h", shownID: ana)
        pin.choose(cy)
        #expect(pin.target(shownID: bo) == cy)

        pin.noteTextChanged(to: "hi", shownID: bo)
        #expect(pin.target(shownID: bo) == cy)
    }

    @Test func pickingWithAnEmptyFieldPinsTheChoice() {
        var pin = QuickReplyTargetPin()
        pin.choose(cy)
        pin.noteTextChanged(to: "h", shownID: ana)
        #expect(pin.target(shownID: ana) == cy)
    }

    @Test func emptyingTheFieldReleasesThePin() {
        var pin = QuickReplyTargetPin()
        pin.noteTextChanged(to: "h", shownID: ana)
        pin.noteTextChanged(to: "", shownID: bo)
        #expect(pin.pinnedID == nil)
        #expect(pin.target(shownID: bo) == bo)
    }

    @Test func sendingResetsThePinSoTheNextMessageUsesTheShownConversation() {
        var pin = QuickReplyTargetPin()
        pin.noteTextChanged(to: "h", shownID: ana)
        pin.reset()
        #expect(pin.target(shownID: bo) == bo)
    }
}
