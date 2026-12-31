import Foundation
import GSMSData
import GSMSDomain
import OSLog
import Observation

let chatStoreLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.gsms.mac",
    category: "chatstore"
)

@MainActor
@Observable
final class ChatStore {
    let conversationsModel = ConversationsModel()
    let timelineModel = TimelineModel()
    let draftsModel = DraftsModel()
    let connectionModel = ConnectionModel()

    private(set) var pairingPhase: PairingPhase = .idle
    private(set) var selectedConversationID: ConversationID?
    private(set) var contacts: [Contact] = []
    private(set) var isSyncing = false
    private(set) var isReconnecting = false
    private(set) var isWindowVisible = true
    private(set) var isFrontmostKey = true
    /// The one-time code banner, or nil when hidden.
    private(set) var otpBanner: OTPBanner?
    /// True after a Google sign-in renewal failed, so the banner offers Pair Again.
    var reauthenticationFailed = false
    var isPresentingNewConversation = false
    var isPresentingQuickSwitcher = false
    var isPresentingTimelineSearch = false
    var timelineSearchQuery = ""
    /// Incremented to return keyboard focus to the find bar when it is already open.
    var timelineSearchFocusTrigger = 0
    var timelineSearchNextTrigger = 0
    var timelineSearchPreviousTrigger = 0
    /// Incremented to move keyboard focus to the sidebar search field.
    var sidebarSearchFocusTrigger = 0
    /// Set to scroll the open timeline to a message; the timeline clears it once handled.
    var timelineScrollTargetID: MessageID?
    /// The message that the Message menu acts on.
    var focusedMessageID: MessageID?
    /// A command from the Message menu; the timeline clears it once handled.
    var messageCommandRequest: MessageCommandRequest?
    /// Set to ask for confirmation before deleting a conversation; the sidebar presents the dialog.
    var conversationPendingDeletionID: ConversationID?
    var isReauthenticating = false

    var connectionHealth: ConnectionHealth { connectionModel.health }
    var conversations: [Conversation] { conversationsModel.all }
    var errorMessage: String? {
        get { connectionModel.errorMessage }
        set { connectionModel.errorMessage = newValue }
    }

    var selectedConversation: Conversation? {
        guard let selectedConversationID else { return nil }
        return conversationsModel.all.first { $0.id == selectedConversationID }
    }

    @ObservationIgnored let backend: any MessagesBackend
    @ObservationIgnored private let sessionRenewer: (any SessionRenewing)?
    @ObservationIgnored let snapshotStore: LaunchSnapshotStore?
    @ObservationIgnored let mediaCacheStore: MediaCacheStore?
    @ObservationIgnored let contactsResolver: (any ContactsResolving)?
    @ObservationIgnored let preferences: AppPreferences
    @ObservationIgnored let pasteboard: any PasteboardWriting
    @ObservationIgnored var notifier: (any NotificationDelivering)?
    @ObservationIgnored var onIncomingNotification: (@MainActor (Message) -> Void)?

    private(set) var signInFlow: SignInFlow!
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var activeConnectTask: Task<Void, Never>?
    @ObservationIgnored private var snapshotSaveTask: Task<Void, Never>?
    @ObservationIgnored var renewalTask: Task<Void, Never>?
    @ObservationIgnored var reauthenticationTask: Task<Void, Never>?
    @ObservationIgnored var otpClearTask: Task<Void, Never>?
    @ObservationIgnored var otpHideTask: Task<Void, Never>?
    @ObservationIgnored var lastCopiedOTP: String?
    @ObservationIgnored var otpClearDelayOverride: Duration?
    /// How long an uncopied code stays in the banner before it hides itself.
    @ObservationIgnored var uncopiedOTPHideDelay: Duration = .seconds(30)
    /// The `forceRCS` used for each outgoing message still in flight or failed, keyed by temporary ID.
    @ObservationIgnored var outgoingForceRCS: [String: Bool] = [:]
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored var hasCompletedInitialSync = false
    @ObservationIgnored private var didAttemptSilentRenewal = false
    @ObservationIgnored var lastTypingSentAt: Date = .distantPast

    init(
        backend: any MessagesBackend = LibGMBackend(),
        browser: any SignInBrowser = WebViewSignIn(),
        sessionRenewer: (any SessionRenewing)? = nil,
        snapshotStore: LaunchSnapshotStore? = nil,
        mediaCacheStore: MediaCacheStore? = nil,
        contactsResolver: (any ContactsResolving)? = nil,
        preferences: AppPreferences? = nil,
        pasteboard: (any PasteboardWriting)? = nil,
        notifier: (any NotificationDelivering)? = nil,
        onIncomingNotification: (@MainActor (Message) -> Void)? = nil
    ) {
        self.backend = backend
        self.sessionRenewer = sessionRenewer ?? (browser as? any SessionRenewing)
        self.snapshotStore = snapshotStore
        self.mediaCacheStore = mediaCacheStore ?? (snapshotStore != nil ? MediaCacheStore() : nil)
        self.contactsResolver = contactsResolver
        self.preferences = preferences ?? Self.makeDefaultPreferences()
        self.pasteboard = pasteboard ?? SystemPasteboardWriter()
        self.notifier = notifier
        self.onIncomingNotification = onIncomingNotification
        self.signInFlow = SignInFlow(browser: browser, backend: backend) { [weak self] phoneID in
            guard let self else { return }
            self.pairingPhase = .paired(phoneID: phoneID)
            await self.connectAndLoad()
            await self.refreshContacts()
        }
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        startListeningIfNeeded()
        await hydrateFromSnapshotIfAvailable()

        if await backend.isPaired {
            if case .idle = pairingPhase {
                pairingPhase = .paired(phoneID: "Keychain Session")
            }
            await connectAndLoad()
            await refreshContacts()
        }
    }

    func connectAndLoad() async {
        if let existing = activeConnectTask {
            await existing.value
            return
        }
        guard !hasCompletedInitialSync else { return }

        let task = Task { [weak self] in
            guard let self else { return }
            await self.performConnectAndLoad()
        }
        activeConnectTask = task
        await task.value
        if activeConnectTask == task {
            activeConnectTask = nil
        }
    }

    func setSyncing(_ syncing: Bool) {
        isSyncing = syncing
    }

    func refreshConversations() async {
        guard !isSyncing && !isReconnecting else { return }
        isSyncing = true
        connectionModel.errorMessage = nil
        defer { isSyncing = false }
        do {
            let folder = conversationsModel.selectedFolder
            let fetched = try await backend.listConversations(count: 50, folder: folder)
            conversationsModel.merge(fetched)
            if let selectedConversationID {
                await loadInitialMessagesIfNeeded(for: selectedConversationID)
            }
            scheduleSnapshotSave()
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func reconnect() async {
        guard !isReconnecting else { return }
        isReconnecting = true
        connectionModel.cancelReconnect()
        connectionModel.errorMessage = nil
        defer { isReconnecting = false }
        do {
            try await backend.reconnect()
            if !hasCompletedInitialSync {
                isSyncing = true
                defer { isSyncing = false }
                await notifier?.requestAuthorizationIfNeeded()
                try await syncInitialData()
                await refreshContacts()
            } else {
                await refreshConversations()
            }
        } catch {
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
        }
    }

    func signOut() async {
        connectionModel.reset()
        activeConnectTask?.cancel()
        activeConnectTask = nil
        isReconnecting = false
        isSyncing = false
        renewalTask?.cancel()
        renewalTask = nil
        reauthenticationTask?.cancel()
        reauthenticationTask = nil
        isReauthenticating = false
        reauthenticationFailed = false
        outgoingForceRCS.removeAll()
        snapshotSaveTask?.cancel()
        snapshotSaveTask = nil
        try? await snapshotStore?.clear()
        try? await signInFlow.signOut()
        conversationsModel.reset()
        timelineModel.reset()
        draftsModel.reset()
        resetPhase2OnSignOut()
        try? await mediaCacheStore?.clear()
        selectedConversationID = nil
        contacts = []
        hasCompletedInitialSync = false
        didAttemptSilentRenewal = false
        pairingPhase = .idle
    }

    func windowVisibilityChanged(_ visible: Bool) {
        isWindowVisible = visible
        if !visible {
            isFrontmostKey = false
        }
        connectionModel.updateActivityAssertion(windowVisible: visible)
    }

    func updateFrontmostKey(_ activeAndKey: Bool) {
        isFrontmostKey = activeAndKey
    }

    func setSilentRenewalAttempted(_ attempted: Bool) {
        didAttemptSilentRenewal = attempted
    }

    var silentRenewalAttempted: Bool { didAttemptSilentRenewal }

    var activeSessionRenewer: (any SessionRenewing)? { sessionRenewer }

    private func startListeningIfNeeded() {
        guard eventTask == nil else { return }
        let stream = backend.events
        eventTask = Task { [weak self] in
            for await event in stream {
                guard let self, !Task.isCancelled else { break }
                self.handleEvent(event)
            }
        }
    }

    func scheduleSnapshotSave() {
        guard let snapshotStore else { return }
        snapshotSaveTask?.cancel()
        snapshotSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            try? await snapshotStore.save(self.makeSnapshot())
        }
    }

    func flushBeforeTermination() async {
        renewalTask?.cancel()
        renewalTask = nil
        snapshotSaveTask?.cancel()
        snapshotSaveTask = nil
        if let snapshotStore {
            try? await snapshotStore.save(makeSnapshot())
        }
        eventTask?.cancel()
        eventTask = nil
        await backend.disconnect()
    }

    private func makeSnapshot() -> LaunchSnapshot {
        buildLaunchSnapshot()
    }

    func applyPairingPhase(_ phase: PairingPhase) {
        pairingPhase = phase
    }

    func updateSelectedConversationID(_ id: ConversationID?) {
        selectedConversationID = id
    }

    func updateContacts(_ newContacts: [Contact]) {
        contacts = newContacts
    }

    func setOTPBanner(_ banner: OTPBanner?) {
        otpBanner = banner
    }
}

/// A one-time code shown in the banner. `isCopied` is false when the code was detected but left on screen only.
struct OTPBanner: Equatable {
    let code: String
    let isCopied: Bool
}
