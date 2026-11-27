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
}
