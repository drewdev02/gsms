import GSMSDomain
import Observation

/// How the composer sends a message. `preferRCS` sends with the RCS flag set; `automatic`
/// leaves the choice to the phone, which may send RCS or SMS.
enum ComposerSendMethod: Equatable {
    case automatic
    case preferRCS
}

/// Remembers each conversation's send method while the app runs. The composer is recreated
/// for every conversation, so the choice can't live in its view state.
@MainActor
@Observable
final class ComposerSendMethodMemory {
    static let shared = ComposerSendMethodMemory()

    /// Only conversations switched to automatic are stored; Prefer RCS is the default.
    private var automaticConversationIDs: Set<ConversationID> = []

    func method(for conversationID: ConversationID) -> ComposerSendMethod {
        automaticConversationIDs.contains(conversationID) ? .automatic : .preferRCS
    }

    func setMethod(_ method: ComposerSendMethod, for conversationID: ConversationID) {
        switch method {
        case .automatic:
            automaticConversationIDs.insert(conversationID)
        case .preferRCS:
            automaticConversationIDs.remove(conversationID)
        }
    }
}
