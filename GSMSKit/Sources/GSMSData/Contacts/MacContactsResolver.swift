import Contacts
import Foundation
import GSMSDomain

public protocol ContactsResolving: Sendable {
    func fetchContacts() async -> [Contact]
}

public struct MacContactsResolver: ContactsResolving {
    private let authorizationStatusProvider: @Sendable () -> CNAuthorizationStatus
    private let accessRequester: @Sendable () async -> Bool
    private let contactLoader: @Sendable () -> [Contact]

    public init(
        authorizationStatusProvider: @escaping @Sendable () -> CNAuthorizationStatus = {
            CNContactStore.authorizationStatus(for: .contacts)
        },
        accessRequester: @escaping @Sendable () async -> Bool = {
            let store = CNContactStore()
            return (try? await store.requestAccess(for: .contacts)) ?? false
        },
        contactLoader: @escaping @Sendable () -> [Contact] = {
            MacContactsResolver.loadSystemContacts()
        }
    ) {
        self.authorizationStatusProvider = authorizationStatusProvider
        self.accessRequester = accessRequester
        self.contactLoader = contactLoader
    }

    public func fetchContacts() async -> [Contact] {
        let loader = contactLoader
        switch authorizationStatusProvider() {
        case .authorized:
            return await Task.detached(priority: .utility) { loader() }.value
        case .notDetermined:
            guard await accessRequester() else { return [] }
            return await Task.detached(priority: .utility) { loader() }.value
        case .denied, .restricted:
            return []
        @unknown default:
            return []
        }
    }

    public static func deduplicate(_ contacts: [Contact]) -> [Contact] {
        var seenIDs: Set<String> = []
        return contacts.filter { seenIDs.insert($0.id).inserted }
    }

    public static func merge(gmContacts: [Contact], macContacts: [Contact]) -> [Contact] {
        var result = gmContacts
        for mac in macContacts {
            if let index = result.firstIndex(where: {
                PhoneNormalization.hasEquivalentDigits($0.phoneNumber, mac.phoneNumber)
            }) {
                let existing = result[index]
                let enrichedName = shouldReplaceName(existing.name, phone: existing.phoneNumber)
                    ? mac.name
                    : existing.name
                result[index] = Contact(
                    id: existing.id,
                    participantID: existing.participantID,
                    name: enrichedName,
                    phoneNumber: existing.phoneNumber,
                    formattedNumber: existing.formattedNumber ?? mac.formattedNumber,
                    avatarHexColor: existing.avatarHexColor ?? mac.avatarHexColor,
                    imageData: existing.imageData ?? mac.imageData
                )
            } else {
                result.append(mac)
            }
        }
        return result.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func shouldReplaceName(_ name: String, phone: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        return PhoneNormalization.hasEquivalentDigits(trimmed, phone)
    }

    public static func loadSystemContacts() -> [Contact] {
        let store = CNContactStore()
        let keys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactThumbnailImageDataKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        var collected: [Contact] = []
        try? store.enumerateContacts(with: request) { cnContact, _ in
            let fullName = [cnContact.givenName, cnContact.familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let displayName = fullName.isEmpty ? cnContact.organizationName : fullName
            let thumbnail = cnContact.thumbnailImageData
            for labeledPhone in cnContact.phoneNumbers {
                let raw = labeledPhone.value.stringValue
                let normalized = PhoneNormalization.normalize(raw)
                guard !normalized.isEmpty else { continue }
                collected.append(
                    Contact(
                        id: "\(cnContact.identifier)-\(normalized)",
                        participantID: "",
                        name: displayName.isEmpty ? raw : displayName,
                        phoneNumber: normalized,
                        formattedNumber: raw,
                        avatarHexColor: nil,
                        imageData: thumbnail
                    )
                )
            }
        }
        return deduplicate(collected)
    }
}
