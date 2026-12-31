import Contacts
import Foundation
import Testing
@testable import GSMSData
import GSMSDomain

private final class CallRecorder: @unchecked Sendable {
    var requested = false
    var enumerated = false
}

struct MacContactsResolverTests {
    @Test func mergesGMAndMacContactsByNormalizedPhonePreservingParticipantID() {
        let gmContacts = [
            Contact(
                id: "gm-1",
                participantID: "part-1",
                name: "+1 555-123-4567",
                phoneNumber: "+15551234567",
                formattedNumber: "(555) 123-4567",
                avatarHexColor: "#2563EB"
            ),
        ]
        let macContacts = [
            Contact(
                id: "cn-1",
                participantID: "",
                name: "Alex Rivera",
                phoneNumber: "555-123-4567",
                formattedNumber: "(555) 123-4567",
                avatarHexColor: nil
            ),
            Contact(
                id: "cn-2",
                participantID: "",
                name: "Jordan Kim",
                phoneNumber: "+1 (555) 987-6543",
                formattedNumber: "+1 (555) 987-6543",
                avatarHexColor: nil
            ),
        ]

        let merged = MacContactsResolver.merge(gmContacts: gmContacts, macContacts: macContacts)
        #expect(merged.count == 2)
        let alex = merged.first { PhoneNormalization.hasEquivalentDigits($0.phoneNumber, "5551234567") }
        #expect(alex?.name == "Alex Rivera")
        #expect(alex?.participantID == "part-1")
        #expect(alex?.avatarHexColor == "#2563EB")
        #expect(merged.contains { $0.name == "Jordan Kim" })
    }

    @Test func mergeKeepsAddressBookPhotoForEnrichedGoogleContact() {
        let photo = Data([0xAB, 0xCD])
        let gmContacts = [
            Contact(id: "gm-1", participantID: "part-1", name: "+15551234567", phoneNumber: "+15551234567"),
        ]
        let macContacts = [
            Contact(
                id: "cn-1",
                name: "Alex Rivera",
                phoneNumber: "5551234567",
                formattedNumber: "(555) 123-4567",
                imageData: photo
            ),
        ]

        let merged = MacContactsResolver.merge(gmContacts: gmContacts, macContacts: macContacts)
        #expect(merged.count == 1)
        #expect(merged.first?.name == "Alex Rivera")
        #expect(merged.first?.imageData == photo)
        #expect(merged.first?.participantID == "part-1")
    }

    @Test func mergePrefersGoogleContactPhotoWhenBothHaveOne() {
        let googlePhoto = Data([0x01])
        let gmContacts = [
            Contact(id: "gm-1", name: "Alex", phoneNumber: "5551234567", imageData: googlePhoto),
        ]
        let macContacts = [
            Contact(id: "cn-1", name: "Alex Rivera", phoneNumber: "5551234567", imageData: Data([0x02])),
        ]

        let merged = MacContactsResolver.merge(gmContacts: gmContacts, macContacts: macContacts)
        #expect(merged.first?.imageData == googlePhoto)
    }

    @Test func fetchContactsReturnsEmptyGracefullyWhenPermissionDeniedOrRestricted() async {
        let recorder = CallRecorder()
        let deniedResolver = MacContactsResolver(
            authorizationStatusProvider: { .denied },
            accessRequester: {
                recorder.requested = true
                return false
            },
            contactLoader: {
                recorder.enumerated = true
                return []
            }
        )

        let contacts = await deniedResolver.fetchContacts()
        #expect(contacts.isEmpty)
        #expect(!recorder.requested)
        #expect(!recorder.enumerated)
    }

    @Test func deduplicatesSameContactDuplicatePhoneIDsCleanly() {
        let duplicateA = Contact(
            id: "cn-1-+15551234567",
            name: "Alex",
            phoneNumber: "+15551234567"
        )
        let duplicateB = Contact(
            id: "cn-1-+15551234567",
            name: "Alex",
            phoneNumber: "+15551234567"
        )
        let distinct = Contact(
            id: "cn-1-+15559990000",
            name: "Alex",
            phoneNumber: "+15559990000"
        )

        let deduped = MacContactsResolver.deduplicate([duplicateA, duplicateB, distinct])
        #expect(deduped.count == 2)
        #expect(Set(deduped.map(\.id)).count == 2)
    }
}
