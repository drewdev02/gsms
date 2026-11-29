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

    @Test @MainActor func deliversOTPCategoryAndRespectsSilentPreference() async {
        let center = MockNotificationCenter()
        let notifier = SystemNotifier(center: center, onSelectConversation: { _ in })

        let msg = Message(
            id: MessageID(rawValue: "m-otp"),
            conversationID: ConversationID(rawValue: "c-otp"),
            senderName: "Bank",
            isOutgoing: false,
            body: "Your verification code is 482910.",
            sentAt: Date(),
            status: .delivered
        )
        let candidate = NotificationCandidate(
            message: msg,
            conversationTitle: "Bank",
            isOld: false,
            isMuted: false,
            isConversationActiveAndFrontmost: false,
            otpCode: "482910",
            playSound: false
        )

        await notifier.notifyIfEligible(candidate)
        #expect(center.addedRequests.first?.content.categoryIdentifier == SystemNotifier.otpCategoryID)
        #expect(center.addedRequests.first?.content.userInfo["otpCode"] as? String == "482910")
        #expect(center.addedRequests.first?.content.sound == nil)
        let actionIDs = center.categoriesRegistered.flatMap { $0.actions.map(\.identifier) }
        #expect(actionIDs.contains(SystemNotifier.replyActionID))
        #expect(actionIDs.contains(SystemNotifier.markReadActionID))
        #expect(actionIDs.contains(SystemNotifier.copyOTPActionID))
    }

    @Test @MainActor func routesQuickReplyMarkReadAndCopyOTPActions() async {
        let center = MockNotificationCenter()
        var selectedIDs: [ConversationID] = []
        var replied: [(ConversationID, String)] = []
        var markedReadIDs: [ConversationID] = []
        var copiedCodes: [String] = []

        let notifier = SystemNotifier(
            center: center,
            onSelectConversation: { selectedIDs.append($0) },
            onQuickReply: { replied.append(($0, $1)) },
            onMarkRead: { markedReadIDs.append($0) },
            onCopyOTP: { copiedCodes.append($0) }
        )

        await notifier.handleAction(
            identifier: SystemNotifier.replyActionID,
            userInfo: ["conversationID": "c-otp"],
            inputText: "Thanks!"
        )
        #expect(replied.last?.0 == ConversationID(rawValue: "c-otp"))
        #expect(replied.last?.1 == "Thanks!")
        #expect(selectedIDs.isEmpty)

        await notifier.handleAction(
            identifier: SystemNotifier.markReadActionID,
            userInfo: ["conversationID": "c-otp"],
            inputText: nil
        )
        #expect(markedReadIDs == [ConversationID(rawValue: "c-otp")])

        await notifier.handleAction(
            identifier: SystemNotifier.copyOTPActionID,
            userInfo: ["conversationID": "c-otp", "otpCode": "482910"],
            inputText: nil
        )
        #expect(copiedCodes == ["482910"])
    }

    @Test @MainActor func dismissActionDoesNotSelectConversationWhileDefaultActionSelects() async {
        let center = MockNotificationCenter()
        var selectedIDs: [ConversationID] = []
        let notifier = SystemNotifier(center: center, onSelectConversation: { selectedIDs.append($0) })

        await notifier.handleAction(
            identifier: UNNotificationDismissActionIdentifier,
            userInfo: ["conversationID": "c-1"],
            inputText: nil
        )
        #expect(selectedIDs.isEmpty)

        await notifier.handleAction(
            identifier: UNNotificationDefaultActionIdentifier,
            userInfo: ["conversationID": "c-1"],
            inputText: nil
        )
        #expect(selectedIDs == [ConversationID(rawValue: "c-1")])
    }
}
