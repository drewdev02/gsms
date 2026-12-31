import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ContactAvatarIndexTests {
    private static let photo = Data([0x01, 0x02])
    private static let otherPhoto = Data([0x03, 0x04])

    private static func contact(_ id: String, number: String, imageData: Data?) -> Contact {
        Contact(id: id, name: id, phoneNumber: number, imageData: imageData)
    }

    @Test @MainActor func lookupMatchesNumbersByLastTenDigits() {
        let index = ContactAvatarIndex(contacts: [
            Self.contact("a", number: "+15551234567", imageData: Self.photo),
            Self.contact("b", number: "5559876543", imageData: Self.otherPhoto),
        ])

        #expect(index.imageData(forNumber: "5551234567") == Self.photo)
        #expect(index.imageData(forNumber: "+1 (555) 123-4567") == Self.photo)
        #expect(index.imageData(forNumber: "15559876543") == Self.otherPhoto)
        #expect(index.imageData(forNumber: "5550000000") == nil)
    }

    @Test @MainActor func firstContactWithAPhotoWinsAndContactsWithoutPhotosAreSkipped() {
        let index = ContactAvatarIndex(contacts: [
            Self.contact("no-photo", number: "5551234567", imageData: nil),
            Self.contact("first", number: "5551234567", imageData: Self.photo),
            Self.contact("second", number: "+15551234567", imageData: Self.otherPhoto),
        ])

        #expect(index.imageData(forNumber: "5551234567") == Self.photo)
    }

    @Test @MainActor func shortAndEmailNumbersMatchOnlyExactly() {
        let index = ContactAvatarIndex(contacts: [
            Self.contact("short", number: "5551234", imageData: Self.photo),
            Self.contact("mail", number: "Pat@Example.com", imageData: Self.otherPhoto),
        ])

        #expect(index.imageData(forNumber: "5551234") == Self.photo)
        #expect(index.imageData(forNumber: "9551234") == nil)
        #expect(index.imageData(forNumber: "pat@example.com") == Self.otherPhoto)
    }

    @Test @MainActor func rebuildReplacesThePreviousContacts() {
        let index = ContactAvatarIndex(contacts: [Self.contact("a", number: "5551234567", imageData: Self.photo)])
        index.rebuild([])
        #expect(index.imageData(forNumber: "5551234567") == nil)
        #expect(index.imageDataByNumberKey.isEmpty)
    }

    @Test @MainActor func avatarImageDataIsLookedUpFromTheStoreContacts() async {
        let store = ChatStore(backend: FakeBackend(initiallyPaired: true))
        store.updateContacts([Self.contact("a", number: "5551234567", imageData: Self.photo)])

        let oneToOne = Conversation(
            id: ConversationID(rawValue: "c-1"),
            title: "Alex",
            snippet: "",
            lastMessageAt: Date(timeIntervalSince1970: 0),
            unreadCount: 0,
            isMuted: false,
            isRCS: true,
            isGroup: false,
            participants: [
                Participant(
                    id: ParticipantID(rawValue: "p-1"),
                    name: "Alex",
                    formattedNumber: "(555) 123-4567",
                    normalizedNumber: "+15551234567",
                    isMe: false,
                    isVisible: true
                ),
            ]
        )
        #expect(store.avatarImageData(for: oneToOne) == Self.photo)

        store.updateContacts([])
        // The index follows `contacts` after the observation callback runs.
        for _ in 0..<50 where store.avatarImageData(for: oneToOne) != nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.avatarImageData(for: oneToOne) == nil)
    }
}
