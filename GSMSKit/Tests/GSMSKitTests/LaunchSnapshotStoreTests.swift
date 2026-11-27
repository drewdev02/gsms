import Foundation
import Testing
@testable import GSMSData
import GSMSDomain

struct LaunchSnapshotStoreTests {
    private static func makeSampleSnapshot() -> LaunchSnapshot {
        let convID = ConversationID(rawValue: "conv-1")
        return LaunchSnapshot(
            conversations: [
                Conversation(
                    id: convID,
                    stableID: "dm:1",
                    title: "Alex Rivera",
                    snippet: "See you at 5",
                    lastMessageAt: Date(timeIntervalSince1970: 1_700_000_000),
                    unreadCount: 1,
                    isMuted: false,
                    isRCS: true,
                    isGroup: false
                ),
            ],
            messagesByConversation: [
                convID: [
                    Message(
                        id: MessageID(rawValue: "m-1"),
                        conversationID: convID,
                        senderName: "Alex Rivera",
                        isOutgoing: false,
                        body: "See you at 5",
                        sentAt: Date(timeIntervalSince1970: 1_700_000_000),
                        status: .delivered
                    ),
                ],
            ],
            simCards: [
                SIMInfo(simNumber: 1, carrierName: "Carrier", formattedNumber: "+15551234567", isDefault: true),
            ],
            drafts: [
                convID: Draft(
                    conversationID: convID,
                    text: "Draft text",
                    updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
                ),
            ],
            pinnedConversationIDs: [convID],
            unreadOverlayIDs: [convID],
            lastSelectedConversationID: convID
        )
    }

    @Test func savesWithRestrictivePermissionsAndLoadsExactSnapshot() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-cache-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = LaunchSnapshotStore(directoryURL: dir)
        let snapshot = Self.makeSampleSnapshot()

        try await store.save(snapshot)
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dir.path)
        let fileAttrs = try FileManager.default.attributesOfItem(atPath: await store.fileURL.path)
        #expect((dirAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        #expect((fileAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        let loaded = try await store.load()
        #expect(loaded == snapshot)
    }

    @Test func returnsNilAndClearsCorruptOrUnsupportedSchemaSnapshot() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-corrupt-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = LaunchSnapshotStore(directoryURL: dir)
        #expect(try await store.load() == nil)

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{corrupt json".utf8).write(to: await store.fileURL)
        #expect(try await store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: await store.fileURL.path))

        let oldSchema = LaunchSnapshot(schemaVersion: LaunchSnapshot.currentSchemaVersion + 99)
        try await store.save(oldSchema)
        #expect(try await store.load() == nil)
    }

    @Test func defaultDirectoryIsolatesDebugAndReleaseBundles() {
        let debugDir = LaunchSnapshotStore.defaultDirectory(bundleIdentifier: "com.gsms.mac.debug")
        let releaseDir = LaunchSnapshotStore.defaultDirectory(bundleIdentifier: "com.gsms.mac")
        #expect(debugDir != releaseDir)
        #expect(debugDir.path.contains("com.gsms.mac.debug"))
        #expect(releaseDir.path.contains("com.gsms.mac"))
    }
}
