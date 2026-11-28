import Foundation

public enum ReactionAction: String, Hashable, Sendable, Codable {
    case add
    case remove
}

public struct MessageReaction: Identifiable, Hashable, Sendable, Codable {
    public var id: String { emoji }
    public let emoji: String
    public let participantIDs: [String]

    public init(emoji: String, participantIDs: [String]) {
        self.emoji = emoji
        self.participantIDs = participantIDs
    }

    public var count: Int {
        participantIDs.count
    }

    public func includes(participantID: String) -> Bool {
        !participantID.isEmpty && participantIDs.contains(participantID)
    }
}
