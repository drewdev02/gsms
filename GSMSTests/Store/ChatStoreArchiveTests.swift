import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
struct ChatStoreArchiveTests {
    private static let archivedID = ConversationID(rawValue: "demo-2")
    private static let otherID = ConversationID(rawValue: "demo-3")

    private static func makeLoadedStore(backend: FakeBackend) async throws -> ChatStore {
        let store = ChatStore(backend: backend)
        await store.start()
        try await Task.sleep(for: .milliseconds(30))
        return store
    }

    private static func isArchived(_ store: ChatStore, _ id: ConversationID) -> Bool? {
        store.conversations.first { $0.id == id }?.isArchived
    }

    private static func archivedOnPhone(_ backend: FakeBackend) async throws -> [ConversationID] {
        try await backend.listConversations(count: 100, folder: .archived).map(\.id)
    }

    @Test @MainActor func undoAndRedoOfAnArchiveReachTheBackend() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = try await Self.makeLoadedStore(backend: backend)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        undoManager.beginUndoGrouping()
        await store.setArchived(true, for: Self.archivedID, undoManager: undoManager)
        undoManager.endUndoGrouping()
        #expect(Self.isArchived(store, Self.archivedID) == true)
        #expect(undoManager.undoActionName == "Archive Conversation")

        undoManager.undo()
        #expect(Self.isArchived(store, Self.archivedID) == false)
        #expect(undoManager.canRedo)
        #expect(undoManager.redoActionName == "Archive Conversation")
        try await Task.sleep(for: .milliseconds(30))
        #expect(try await Self.archivedOnPhone(backend).isEmpty)

        undoManager.redo()
        #expect(Self.isArchived(store, Self.archivedID) == true)
        #expect(undoManager.canUndo)
        try await Task.sleep(for: .milliseconds(30))
        #expect(try await Self.archivedOnPhone(backend) == [Self.archivedID])
    }

    @Test @MainActor func unarchiveIsNamedAndUndoesBackToArchived() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = try await Self.makeLoadedStore(backend: backend)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await store.setArchived(true, for: Self.archivedID, undoManager: nil)
        undoManager.beginUndoGrouping()
        await store.setArchived(false, for: Self.archivedID, undoManager: undoManager)
        undoManager.endUndoGrouping()
        #expect(undoManager.undoActionName == "Unarchive Conversation")

        undoManager.undo()
        #expect(Self.isArchived(store, Self.archivedID) == true)
    }

    @Test @MainActor func failedArchiveRegistersNothingAndRollsBack() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = try await Self.makeLoadedStore(backend: backend)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        await backend.setNextArchiveError(PairingFailure.transport("Offline"))

        await store.setArchived(true, for: Self.archivedID, undoManager: undoManager)

        #expect(Self.isArchived(store, Self.archivedID) == false)
        #expect(!undoManager.canUndo)
        #expect(store.errorMessage != nil)
    }

    @Test @MainActor func undoOfArchiveDoesNotStealTheSelection() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = try await Self.makeLoadedStore(backend: backend)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        await store.selectConversation(Self.archivedID)
        undoManager.beginUndoGrouping()
        await store.setArchived(true, for: Self.archivedID, undoManager: undoManager)
        undoManager.endUndoGrouping()
        #expect(store.selectedConversationID == nil)

        await store.selectConversation(Self.otherID)
        undoManager.undo()
        #expect(Self.isArchived(store, Self.archivedID) == false)
        #expect(store.selectedConversationID == Self.otherID)
    }

    @Test @MainActor func toggleArchiveStillFlipsTheStateWithoutUndo() async throws {
        let backend = FakeBackend(initiallyPaired: true)
        let store = try await Self.makeLoadedStore(backend: backend)

        await store.toggleArchive(for: Self.archivedID)
        #expect(Self.isArchived(store, Self.archivedID) == true)
        await store.toggleArchive(for: Self.archivedID)
        #expect(Self.isArchived(store, Self.archivedID) == false)
    }
}
