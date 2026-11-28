import Foundation
import GSMSDomain
import Testing
import UserNotifications
@testable import GSMS

@MainActor
private final class MockNotificationCenter: NotificationCenterClient {
    var requestedAuthCount = 0
    var addedRequests: [UNNotificationRequest] = []
    var deliveredThreadIdentifiers: [(identifier: String, threadID: String)] = []
    var removedIdentifiers: [String] = []
    var categoriesRegistered: Set<UNNotificationCategory> = []

    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestedAuthCount += 1
        return true
    }
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        categoriesRegistered = categories
    }
    func add(_ request: UNNotificationRequest) async throws {
        addedRequests.append(request)
    }
    func deliveredNotificationIDs(matchingThreadID threadID: String) async -> [String] {
        deliveredThreadIdentifiers.filter { $0.threadID == threadID }.map(\.identifier)
    }
    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedIdentifiers.append(contentsOf: identifiers)
    }
}

struct SystemNotifierTests {
    private static func makeCandidate(
        isOutgoing: Bool = false,
        isTombstone: Bool = false,
        isOld: Bool = false,
        isMuted: Bool = false,
        frontmost: Bool = false
    ) -> NotificationCandidate {
        let msg = Message(
            id: MessageID(rawValue: "m-1"),
            conversationID: ConversationID(rawValue: "c-1"),
            senderName: "Alex Rivera",
            isOutgoing: isOutgoing,
            body: "See you soon",
            sentAt: Date(),
            status: .delivered,
            isTombstone: isTombstone
        )
        return NotificationCandidate(
            message: msg,
            conversationTitle: "Alex Rivera",
            isOld: isOld,
            isMuted: isMuted,
            isConversationActiveAndFrontmost: frontmost
        )
    }

    @Test func shouldDeliverFiltersBacklogOutgoingTombstoneMutedAndFrontmost() {
        #expect(!SystemNotifier.shouldDeliver(Self.makeCandidate(isOld: true)))
        #expect(!SystemNotifier.shouldDeliver(Self.makeCandidate(isOutgoing: true)))
        #expect(!SystemNotifier.shouldDeliver(Self.makeCandidate(isTombstone: true)))
        #expect(!SystemNotifier.shouldDeliver(Self.makeCandidate(isMuted: true)))
        #expect(!SystemNotifier.shouldDeliver(Self.makeCandidate(frontmost: true)))
        #expect(SystemNotifier.shouldDeliver(Self.makeCandidate()))
    }

    @Test @MainActor func deliversGroupedNotificationClearsThreadAndHandlesDeepLink() async {
        let center = MockNotificationCenter()
        center.deliveredThreadIdentifiers = [("m-1", "c-1"), ("m-2", "c-2")]
        var selectedID: ConversationID?
        let notifier = SystemNotifier(center: center) { convID in
            selectedID = convID
        }

        await notifier.notifyIfEligible(Self.makeCandidate())
        #expect(center.addedRequests.count == 1)
        #expect(center.addedRequests.first?.content.threadIdentifier == "c-1")
        #expect(center.addedRequests.first?.content.userInfo["conversationID"] as? String == "c-1")

        await notifier.clearDelivered(for: ConversationID(rawValue: "c-1"))
        #expect(center.removedIdentifiers == ["m-1"])

        notifier.handleNotificationResponse(userInfo: ["conversationID": "c-1"])
        #expect(selectedID == ConversationID(rawValue: "c-1"))
    }
}
