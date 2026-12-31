import GSMSDomain

/// Which conversation a quick reply goes to. The list reorders when messages arrive, so once the
/// user starts typing or picks a conversation, that choice stays pinned until the message is sent,
/// the field is emptied, or the user picks another. Nothing changes the target silently.
struct QuickReplyTargetPin: Equatable {
    private(set) var pinnedID: ConversationID?

    /// The conversation a reply goes to: the pinned one, or the one shown while nothing is pinned.
    func target(shownID: ConversationID?) -> ConversationID? {
        pinnedID ?? shownID
    }

    /// The first character pins the conversation shown right then. Emptying the field releases the pin.
    mutating func noteTextChanged(to newText: String, shownID: ConversationID?) {
        if newText.isEmpty {
            pinnedID = nil
        } else if pinnedID == nil {
            pinnedID = shownID
        }
    }

    /// An explicit pick from the menu replaces any earlier pin.
    mutating func choose(_ conversationID: ConversationID) {
        pinnedID = conversationID
    }

    /// Called after a send, so the next message starts from the shown conversation again.
    mutating func reset() {
        pinnedID = nil
    }
}
