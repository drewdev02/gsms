import GSMSDomain

/// Recipient rules for the New Conversation sheet. Pure, so the sheet's keyboard behaviour can be tested.
enum NewConversationRecipientPolicy {
    /// What Return does in the recipient field. Typed text is added first; with nothing typed, Return starts the chat.
    enum SubmitAction: Equatable {
        case addTypedNumber
        case addFirstMatch
        case startChat
        case nothing
    }

    /// A row in the suggestions list that Up/Down can highlight and Return can activate.
    enum Suggestion: Hashable {
        case typedNumber
        case contact(String)
    }

    static func canAddManualNumber(_ query: String, existingIDs: Set<String>) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.rangeOfCharacter(from: .letters) == nil else { return false }
        let key = PhoneNormalization.matchingKey(trimmed)
        guard key.count >= 5, key.allSatisfy(\.isNumber) else { return false }
        return !existingIDs.contains(key)
    }

    /// Contacts not yet selected whose name, formatted number or digits match the trimmed query.
    static func matchingContacts(_ contacts: [Contact], query: String, selectedKeys: Set<String>) -> [Contact] {
        let candidates = contacts.filter { contact in
            !selectedKeys.contains(PhoneNormalization.matchingKey(contact.phoneNumber))
        }
        guard !query.isEmpty else { return candidates }
        let queryKey = PhoneNormalization.matchingKey(query)
        return candidates.filter { contact in
            let displayPhone = contact.formattedNumber ?? contact.phoneNumber
            if contact.name.localizedCaseInsensitiveContains(query)
                || displayPhone.localizedCaseInsensitiveContains(query) {
                return true
            }
            return !queryKey.isEmpty
                && PhoneNormalization.matchingKey(contact.phoneNumber).contains(queryKey)
        }
    }

    static func submitAction(
        hasTypedText: Bool,
        canAddManualNumber: Bool,
        hasFirstMatch: Bool,
        hasRecipients: Bool
    ) -> SubmitAction {
        if hasTypedText {
            if canAddManualNumber { return .addTypedNumber }
            return hasFirstMatch ? .addFirstMatch : .nothing
        }
        return hasRecipients ? .startChat : .nothing
    }

    /// Moves the highlight one step through the suggestions, stopping at either end.
    /// With nothing highlighted, Down picks the first suggestion and Up picks the last.
    static func nextHighlight<ID: Equatable>(current: ID?, in ids: [ID], step: Int) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else {
            return step >= 0 ? ids.first : ids.last
        }
        return ids[min(max(index + step, 0), ids.count - 1)]
    }
}
