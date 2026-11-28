import Foundation
import GSMSDomain
import OSLog
import UserNotifications

private struct SendableCompletion: @unchecked Sendable {
    let call: () -> Void
}

private let notificationLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.gsms.mac",
    category: "notifications"
)

struct NotificationCandidate: Sendable, Equatable {
    let message: Message
    let conversationTitle: String
    let isOld: Bool
    let isMuted: Bool
    let isConversationActiveAndFrontmost: Bool
}

@MainActor
protocol NotificationDelivering: AnyObject {
    func requestAuthorizationIfNeeded() async
    func notifyIfEligible(_ request: NotificationCandidate) async
    func clearDelivered(for conversationID: ConversationID) async
}

@MainActor
protocol NotificationCenterClient: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
    func add(_ request: UNNotificationRequest) async throws
    func deliveredNotificationIDs(matchingThreadID threadID: String) async -> [String]
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

@MainActor
private final class UserNotificationCenterAdapter: NotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func setDelegate(_ delegate: any UNUserNotificationCenterDelegate) {
        center.delegate = delegate
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        center.setNotificationCategories(categories)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func deliveredNotificationIDs(matchingThreadID threadID: String) async -> [String] {
        let delivered = await center.deliveredNotifications()
        return delivered
            .filter { $0.request.content.threadIdentifier == threadID }
            .map(\.request.identifier)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

@MainActor
final class SystemNotifier: NSObject, NotificationDelivering, UNUserNotificationCenterDelegate {
    static let messageCategoryID = "GSMS_MESSAGE"

    private let center: any NotificationCenterClient
    private let onSelectConversation: @MainActor (ConversationID) -> Void
    private var didRegisterCategories = false
    private var didRequestAuth = false

    override convenience init() {
        self.init(onSelectConversation: { _ in })
    }

    convenience init(onSelectConversation: @escaping @MainActor (ConversationID) -> Void) {
        let adapter = UserNotificationCenterAdapter()
        self.init(center: adapter, onSelectConversation: onSelectConversation)
        adapter.setDelegate(self)
    }

    init(
        center: any NotificationCenterClient,
        onSelectConversation: @escaping @MainActor (ConversationID) -> Void
    ) {
        self.center = center
        self.onSelectConversation = onSelectConversation
        super.init()
    }

    nonisolated static func shouldDeliver(_ candidate: NotificationCandidate) -> Bool {
        guard !candidate.isOld,
              !candidate.message.isOutgoing,
              !candidate.message.isTombstone,
              !candidate.isMuted,
              !candidate.isConversationActiveAndFrontmost else {
            return false
        }
        return true
    }

    func requestAuthorizationIfNeeded() async {
        registerCategoriesIfNeeded()
        guard !didRequestAuth else { return }
        didRequestAuth = true
        let status = await center.authorizationStatus()
        guard status == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func notifyIfEligible(_ request: NotificationCandidate) async {
        guard Self.shouldDeliver(request) else { return }
        registerCategoriesIfNeeded()

        let content = UNMutableNotificationContent()
        content.title = request.conversationTitle
        content.body = request.message.body
        content.sound = .default
        content.threadIdentifier = request.message.conversationID.rawValue
        content.categoryIdentifier = Self.messageCategoryID
        content.userInfo = ["conversationID": request.message.conversationID.rawValue]

        let item = UNNotificationRequest(
            identifier: request.message.id.rawValue,
            content: content,
            trigger: nil
        )
        do {
            try await center.add(item)
            notificationLog.notice("Delivered message notification banner")
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            notificationLog.error("Failed to deliver notification: \(safe, privacy: .public)")
        }
    }

    func clearDelivered(for conversationID: ConversationID) async {
        let ids = await center.deliveredNotificationIDs(matchingThreadID: conversationID.rawValue)
        guard !ids.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func handleNotificationResponse(userInfo: [AnyHashable: Any]) {
        guard let rawID = userInfo["conversationID"] as? String, !rawID.isEmpty else { return }
        onSelectConversation(ConversationID(rawValue: rawID))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let rawID = response.notification.request.content.userInfo["conversationID"] as? String
        let box = SendableCompletion(call: completionHandler)
        Task { @MainActor [weak self] in
            if let rawID, !rawID.isEmpty {
                self?.onSelectConversation(ConversationID(rawValue: rawID))
            }
            box.call()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    private func registerCategoriesIfNeeded() {
        guard !didRegisterCategories else { return }
        didRegisterCategories = true
        let category = UNNotificationCategory(
            identifier: Self.messageCategoryID,
            actions: [],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }
}
