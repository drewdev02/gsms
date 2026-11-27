import Foundation
import GSMSDomain

public struct LaunchSnapshot: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let conversations: [Conversation]
    public let messagesByConversation: [ConversationID: [Message]]
    public let simCards: [SIMInfo]
    public let drafts: [ConversationID: Draft]
    public let pinnedConversationIDs: Set<ConversationID>
    public let unreadOverlayIDs: Set<ConversationID>
    public let lastSelectedConversationID: ConversationID?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        conversations: [Conversation] = [],
        messagesByConversation: [ConversationID: [Message]] = [:],
        simCards: [SIMInfo] = [],
        drafts: [ConversationID: Draft] = [:],
        pinnedConversationIDs: Set<ConversationID> = [],
        unreadOverlayIDs: Set<ConversationID> = [],
        lastSelectedConversationID: ConversationID? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.conversations = conversations
        self.messagesByConversation = messagesByConversation
        self.simCards = simCards
        self.drafts = drafts
        self.pinnedConversationIDs = pinnedConversationIDs
        self.unreadOverlayIDs = unreadOverlayIDs
        self.lastSelectedConversationID = lastSelectedConversationID
    }
}

public actor LaunchSnapshotStore {
    public let directoryURL: URL
    public let fileURL: URL

    public init(
        directoryURL: URL = LaunchSnapshotStore.defaultDirectory(
            bundleIdentifier: Bundle.main.bundleIdentifier
        )
    ) {
        self.directoryURL = directoryURL
        self.fileURL = directoryURL.appendingPathComponent("launch-snapshot.json", isDirectory: false)
    }

    public static func defaultDirectory(bundleIdentifier: String?) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        #if DEBUG
        let defaultID = "com.gsms.mac.debug"
        #else
        let defaultID = "com.gsms.mac"
        #endif
        let resolvedID = (bundleIdentifier?.isEmpty == false) ? bundleIdentifier! : defaultID
        return base.appendingPathComponent(resolvedID, isDirectory: true)
            .appendingPathComponent("cache", isDirectory: true)
    }

    public func load() throws -> LaunchSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let snapshot = try decoder.decode(LaunchSnapshot.self, from: data)
            guard snapshot.schemaVersion == LaunchSnapshot.currentSchemaVersion else {
                try? FileManager.default.removeItem(at: fileURL)
                return nil
            }
            return snapshot
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
    }

    public func save(_ snapshot: LaunchSnapshot) throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: directoryURL.path
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
