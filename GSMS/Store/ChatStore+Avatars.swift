import Foundation
import GSMSDomain
import Observation

/// Contact photos keyed by phone number, so a conversation row finds its photo without scanning every contact.
/// Numbers match the same way as `PhoneNormalization.hasEquivalentDigits`: by their last ten digits.
@MainActor
@Observable
final class ContactAvatarIndex {
    private(set) var imageDataByNumberKey: [String: Data] = [:]

    init(contacts: [Contact]) {
        rebuild(contacts)
    }

    func rebuild(_ contacts: [Contact]) {
        var index: [String: Data] = [:]
        for contact in contacts {
            guard let data = contact.imageData else { continue }
            let key = Self.lookupKey(for: contact.phoneNumber)
            if !key.isEmpty, index[key] == nil {
                index[key] = data
            }
        }
        imageDataByNumberKey = index
    }

    func imageData(forNumber number: String) -> Data? {
        imageDataByNumberKey[Self.lookupKey(for: number)]
    }

    static func lookupKey(for number: String) -> String {
        let key = PhoneNormalization.matchingKey(number)
        guard key.count >= 10, key.allSatisfy(\.isNumber) else { return key }
        return String(key.suffix(10))
    }
}

/// Holds one index per store. A store's entry is removed when the store goes away.
@MainActor
private enum ContactAvatarIndexRegistry {
    private static let indexes = NSMapTable<ChatStore, ContactAvatarIndex>.weakToStrongObjects()

    static func index(for store: ChatStore) -> ContactAvatarIndex {
        if let existing = indexes.object(forKey: store) {
            return existing
        }
        let index = ContactAvatarIndex(contacts: store.contacts)
        indexes.setObject(index, forKey: store)
        observeContacts(of: store, into: index)
        return index
    }

    /// Re-arms observation after each change, so the index follows `store.contacts`.
    private static func observeContacts(of store: ChatStore, into index: ContactAvatarIndex) {
        withObservationTracking {
            _ = store.contacts
        } onChange: { [weak store, weak index] in
            Task { @MainActor in
                guard let store, let index else { return }
                index.rebuild(store.contacts)
                observeContacts(of: store, into: index)
            }
        }
    }
}

extension ChatStore {
    /// The contact photo for a one-to-one conversation, if the Mac has one.
    func avatarImageData(for conversation: Conversation) -> Data? {
        guard !conversation.isGroup,
            let participant = conversation.participants.first(where: { !$0.isMe })
        else {
            return nil
        }
        return ContactAvatarIndexRegistry.index(for: self).imageData(forNumber: participant.normalizedNumber)
    }
}
