import Foundation
import GSMSData
import GSMSDomain

private enum ReauthenticationError: LocalizedError {
    case timedOut

    var errorDescription: String? {
        "Google sign-in timed out before it finished. Try Sign In Again."
    }
}

extension ChatStore {
    /// True when the backend can take new Google cookies, so Sign In Again can renew the session in place.
    var canReauthenticateInPlace: Bool {
        backend is any SessionRefreshingBackend
    }

    /// Opens Google sign-in in front of the user and renews the session. Conversations, drafts, pins and
    /// cached media are kept. A call made while one is running is ignored.
    func reauthenticate() async {
        guard !isReauthenticating else { return }
        isReauthenticating = true
        reauthenticationFailed = false
        connectionModel.errorMessage = nil
        connectionModel.cancelReconnect()
        // The silent renewal and the visible sign-in both drive the same browser, so let the silent one finish first.
        let pendingSilentRenewal = renewalTask
        renewalTask?.cancel()
        renewalTask = nil
        let task = Task {
            await pendingSilentRenewal?.value
            await self.runReauthentication()
        }
        reauthenticationTask = task
        await task.value
    }

    /// Ends a running Sign In Again. The banner returns to its previous state with no error.
    func cancelReauthentication() {
        reauthenticationTask?.cancel()
    }

    private func runReauthentication() async {
        let browser = signInFlow.browser
        defer {
            browser.close()
            isReauthenticating = false
            reauthenticationTask = nil
        }
        guard let refresher = backend as? any SessionRefreshingBackend else {
            reauthenticationFailed = true
            connectionModel.errorMessage = "This Mac can't renew the Google session. Pair Again to restore messaging."
            return
        }
        do {
            try await browser.start()
            let cookies = try await waitForGoogleCookies(in: browser)
            try await refresher.refreshCookiesAndReconnect(cookies: cookies)
            setSilentRenewalAttempted(false)
            await refreshConversations()
        } catch is CancellationError {
            // Cancelled, or the sign-in window was closed: nothing failed, so the banner stays as it was.
        } catch {
            let safe = Redaction.scrub(error.localizedDescription)
            chatStoreLog.notice("Google sign-in renewal failed: \(safe, privacy: .public)")
            reauthenticationFailed = true
            connectionModel.errorMessage = safe
        }
    }

    /// Polls the open sign-in window until Google hands off to Messages. Ends with CancellationError when the
    /// window is closed.
    private func waitForGoogleCookies(in browser: any SignInBrowser) async throws -> [SessionCookie] {
        let deadline = ContinuousClock.now + .seconds(300)
        while true {
            try Task.checkCancellation()
            guard browser.presented else { throw CancellationError() }
            if let cookies = try? await browser.captureGoogleCookies(bypassHandOffCheck: false) {
                return cookies
            }
            guard ContinuousClock.now < deadline else { throw ReauthenticationError.timedOut }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Archives or unarchives a conversation. On success the opposite change is registered with `undoManager`,
    /// so Undo and Redo both work. If the backend call fails, nothing is registered and the change is rolled back.
    func setArchived(_ archived: Bool, for conversationID: ConversationID, undoManager: UndoManager?) async {
        guard let conversation = conversationsModel.all.first(where: { $0.id == conversationID }),
            conversation.isArchived != archived
        else {
            return
        }
        let previous = conversation.isArchived
        applyArchive(archived, for: conversationID)
        guard await saveArchive(archived, for: conversationID, rollbackTo: previous) else { return }
        registerArchiveUndo(
            restoring: previous,
            for: conversationID,
            actionName: archived ? "Archive Conversation" : "Unarchive Conversation",
            undoManager: undoManager
        )
    }

    private func registerArchiveUndo(
        restoring archived: Bool,
        for conversationID: ConversationID,
        actionName: String,
        undoManager: UndoManager?
    ) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { [weak undoManager] store in
            store.replayArchive(archived, for: conversationID, actionName: actionName, undoManager: undoManager)
        }
        undoManager.setActionName(actionName)
    }

    /// Runs an Undo or Redo of an archive change. UndoManager records a Redo only while it is undoing, so the
    /// opposite change is registered here, before the backend call finishes. If that call fails the change is
    /// rolled back, and the Redo already recorded just sets the state it already has.
    private func replayArchive(
        _ archived: Bool,
        for conversationID: ConversationID,
        actionName: String,
        undoManager: UndoManager?
    ) {
        guard let conversation = conversationsModel.all.first(where: { $0.id == conversationID }),
            conversation.isArchived != archived
        else {
            return
        }
        let previous = conversation.isArchived
        registerArchiveUndo(restoring: previous, for: conversationID, actionName: actionName, undoManager: undoManager)
        applyArchive(archived, for: conversationID)
        Task {
            await self.saveArchive(archived, for: conversationID, rollbackTo: previous)
        }
    }

    /// Changes the archive state locally at once. Archiving the open conversation clears the selection;
    /// unarchiving never selects anything.
    private func applyArchive(_ archived: Bool, for conversationID: ConversationID) {
        conversationsModel.updateArchived(archived, for: conversationID)
        if archived, selectedConversationID == conversationID {
            updateSelectedConversationID(nil)
        }
        scheduleSnapshotSave()
    }

    /// Saves the archive state to the phone. On failure, restores `previous` and reports the error.
    @discardableResult
    private func saveArchive(
        _ archived: Bool,
        for conversationID: ConversationID,
        rollbackTo previous: Bool
    ) async -> Bool {
        do {
            try await backend.setConversationArchived(conversationID: conversationID, archived: archived)
            // Re-apply after the call: change events from the phone can arrive mid-call with the old state.
            conversationsModel.updateArchived(archived, for: conversationID)
            return true
        } catch {
            conversationsModel.updateArchived(previous, for: conversationID)
            connectionModel.errorMessage = Redaction.scrub(error.localizedDescription)
            scheduleSnapshotSave()
            return false
        }
    }
}
