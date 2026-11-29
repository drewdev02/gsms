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
    let otpCode: String?
    let playSound: Bool

    init(
        message: Message,
        conversationTitle: String,
        isOld: Bool,
        isMuted: Bool,
        isConversationActiveAndFrontmost: Bool,
        otpCode: String? = nil,
        playSound: Bool = true
    ) {
        self.message = message
        self.conversationTitle = conversationTitle
        self.isOld = isOld
        self.isMuted = isMuted
        self.isConversationActiveAndFrontmost = isConversationActiveAndFrontmost
        self.otpCode = otpCode
        self.playSound = playSound
    }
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
    static let otpCategoryID = "GSMS_MESSAGE_OTP"
    static let replyActionID = "GSMS_REPLY"
    static let markReadActionID = "GSMS_MARK_READ"
    static let copyOTPActionID = "GSMS_COPY_OTP"

    private let center: any NotificationCenterClient
    private let onSelectConversation: @MainActor (ConversationID) -> Void
    private let onQuickReply: (@MainActor (ConversationID, String) async -> Void)?
    private let onMarkRead: (@MainActor (ConversationID) async -> Void)?
    private let onCopyOTP: (@MainActor (String) -> Void)?
    private var didRegisterCategories = false
    private var didRequestAuth = false

    override convenience init() {
        self.init(onSelectConversation: { _ in })
    }

    convenience init(
        onSelectConversation: @escaping @MainActor (ConversationID) -> Void,
        onQuickReply: (@MainActor (ConversationID, String) async -> Void)? = nil,
        onMarkRead: (@MainActor (ConversationID) async -> Void)? = nil,
        onCopyOTP: (@MainActor (String) -> Void)? = nil
    ) {
        let adapter = UserNotificationCenterAdapter()
        self.init(
            center: adapter,
            onSelectConversation: onSelectConversation,
            onQuickReply: onQuickReply,
            onMarkRead: onMarkRead,
            onCopyOTP: onCopyOTP
        )
        adapter.setDelegate(self)
    }

    init(
        center: any NotificationCenterClient,
        onSelectConversation: @escaping @MainActor (ConversationID) -> Void,
        onQuickReply: (@MainActor (ConversationID, String) async -> Void)? = nil,
        onMarkRead: (@MainActor (ConversationID) async -> Void)? = nil,
        onCopyOTP: (@MainActor (String) -> Void)? = nil
    ) {
        self.center = center
        self.onSelectConversation = onSelectConversation
        self.onQuickReply = onQuickReply
        self.onMarkRead = onMarkRead
        self.onCopyOTP = onCopyOTP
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
        content.body = notificationBody(for: request.message)
        content.sound = request.playSound ? .default : nil
        content.threadIdentifier = request.message.conversationID.rawValue
        content.categoryIdentifier = request.otpCode == nil ? Self.messageCategoryID : Self.otpCategoryID
        var info: [String: String] = ["conversationID": request.message.conversationID.rawValue]
        if let otpCode = request.otpCode {
            info["otpCode"] = otpCode
        }
        content.userInfo = info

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

    func handleAction(
        identifier: String,
        userInfo: [AnyHashable: Any],
        inputText: String?
    ) async {
        let rawConvID = userInfo["conversationID"] as? String
        let rawOTP = userInfo["otpCode"] as? String

        switch identifier {
        case Self.replyActionID:
            guard let rawConvID, !rawConvID.isEmpty,
                  let trimmed = inputText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else {
                return
            }
            await onQuickReply?(ConversationID(rawValue: rawConvID), trimmed)
        case Self.markReadActionID:
            guard let rawConvID, !rawConvID.isEmpty else { return }
            await onMarkRead?(ConversationID(rawValue: rawConvID))
        case Self.copyOTPActionID:
            guard let rawOTP, !rawOTP.isEmpty else { return }
            onCopyOTP?(rawOTP)
        case UNNotificationDismissActionIdentifier:
            return
        case UNNotificationDefaultActionIdentifier:
            if let rawConvID, !rawConvID.isEmpty {
                onSelectConversation(ConversationID(rawValue: rawConvID))
            }
        default:
            break
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionID = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        let convID = userInfo["conversationID"] as? String
        let otpCode = userInfo["otpCode"] as? String
        let replyText = (response as? UNTextInputNotificationResponse)?.userText
        let box = SendableCompletion(call: completionHandler)
        Task { @MainActor [weak self] in
            var safeInfo: [String: String] = [:]
            if let convID { safeInfo["conversationID"] = convID }
            if let otpCode { safeInfo["otpCode"] = otpCode }
            await self?.handleAction(identifier: actionID, userInfo: safeInfo, inputText: replyText)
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

    private func notificationBody(for message: Message) -> String {
        let trimmed = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return message.body
        }
        if let first = message.attachments.first {
            return "Attachment: \(first.fileName)"
        }
        return "New message"
    }

    private func registerCategoriesIfNeeded() {
        guard !didRegisterCategories else { return }
        didRegisterCategories = true

        let replyAction = UNTextInputNotificationAction(
            identifier: Self.replyActionID,
            title: "Reply",
            options: [],
            textInputButtonTitle: "Send",
            textInputPlaceholder: "Reply…"
        )
        let markReadAction = UNNotificationAction(
            identifier: Self.markReadActionID,
            title: "Mark as Read",
            options: []
        )
        let copyOTPAction = UNNotificationAction(
            identifier: Self.copyOTPActionID,
            title: "Copy Code",
            options: []
        )

        let standard = UNNotificationCategory(
            identifier: Self.messageCategoryID,
            actions: [replyAction, markReadAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let otp = UNNotificationCategory(
            identifier: Self.otpCategoryID,
            actions: [copyOTPAction, replyAction, markReadAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([standard, otp])
    }
}
