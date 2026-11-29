import GSMSDomain
import SwiftUI

enum NewConversationRecipientPolicy {
    static func canAddManualNumber(_ query: String, existingIDs: Set<String>) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.rangeOfCharacter(from: .letters) == nil else { return false }
        let key = PhoneNormalization.matchingKey(trimmed)
        guard key.count >= 5, key.allSatisfy(\.isNumber) else { return false }
        return !existingIDs.contains(key)
    }
}

private struct RecipientChip: Identifiable, Equatable {
    let id: String
    let displayName: String
    let phoneNumber: String
}

struct NewConversationSheet: View {
    @Bindable var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var recipients: [RecipientChip] = []
    @State private var groupName = ""
    @State private var preferRCSGroup = true
    @State private var isStarting = false
    @State private var errorMessage: String?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingContacts: [Contact] {
        let selectedKeys = Set(recipients.map(\.id))
        let candidates = store.contacts.filter { contact in
            !selectedKeys.contains(PhoneNormalization.matchingKey(contact.phoneNumber))
        }
        guard !trimmedQuery.isEmpty else { return candidates }
        let queryKey = PhoneNormalization.matchingKey(trimmedQuery)
        return candidates.filter { contact in
            let displayPhone = contact.formattedNumber ?? contact.phoneNumber
            if contact.name.localizedCaseInsensitiveContains(trimmedQuery)
                || displayPhone.localizedCaseInsensitiveContains(trimmedQuery) {
                return true
            }
            return !queryKey.isEmpty
                && PhoneNormalization.matchingKey(contact.phoneNumber).contains(queryKey)
        }
    }

    private var canAddManualNumber: Bool {
        NewConversationRecipientPolicy.canAddManualNumber(
            trimmedQuery,
            existingIDs: Set(recipients.map(\.id))
        )
    }

    private var canStartConversation: Bool {
        (!recipients.isEmpty || canAddManualNumber) && !isStarting
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            recipientEntrySection
            Divider()
            contactsListSection
            errorBanner
            Divider()
            footerBar
        }
        .frame(minWidth: 430, idealWidth: 460, minHeight: 440, idealHeight: 490)
        .task {
            await store.refreshContacts()
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let errorMessage {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.red.opacity(0.08))
        }
    }

    private var headerBar: some View {
        HStack {
            Text("New Conversation")
                .font(.headline)
            Spacer()
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var recipientEntrySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Type a contact name or phone number", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    addFromSubmit()
                }

            if !recipients.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(recipients) { chip in
                            HStack(spacing: 4) {
                                Text(chip.displayName)
                                    .font(.caption.weight(.medium))
                                Button {
                                    recipients.removeAll { $0.id == chip.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        }
                    }
                }
            }

            if recipients.count > 1 {
                HStack(spacing: 8) {
                    Toggle("Create RCS Group", isOn: $preferRCSGroup)
                        .toggleStyle(.checkbox)
                    if preferRCSGroup {
                        TextField("Group Name (optional)", text: $groupName)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var contactsListSection: some View {
        List {
            if canAddManualNumber {
                Button {
                    addManualRecipient()
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text("Add \(trimmedQuery)")
                            .font(.body.weight(.medium))
                        Spacer()
                        Text("Phone Number")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }

            if matchingContacts.isEmpty && !canAddManualNumber {
                ContentUnavailableView(
                    store.contacts.isEmpty ? "Enter a Phone Number" : "No Matching Contacts",
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text("Type a phone number above to start texting even without Contacts access.")
                )
            } else {
                ForEach(matchingContacts) { contact in
                    NewConversationContactRow(contact: contact) {
                        addContact(contact)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private var footerBar: some View {
        HStack {
            Text(footerHint)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                Task { await startConversation() }
            } label: {
                if isStarting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text("Start Chat")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canStartConversation)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var footerHint: String {
        if recipients.isEmpty {
            return canAddManualNumber ? "Ready to start with \(trimmedQuery)" : "Select at least one recipient"
        }
        if recipients.count == 1 {
            return "1 recipient selected"
        }
        return "\(recipients.count) recipients (\(preferRCSGroup ? "RCS Group" : "MMS"))"
    }

    private func addFromSubmit() {
        if canAddManualNumber {
            addManualRecipient()
        } else if let first = matchingContacts.first {
            addContact(first)
        }
    }

    private func addManualRecipient() {
        guard canAddManualNumber else { return }
        let raw = trimmedQuery
        let key = PhoneNormalization.matchingKey(raw)
        recipients.append(RecipientChip(id: key, displayName: raw, phoneNumber: raw))
        query = ""
        errorMessage = nil
    }

    private func addContact(_ contact: Contact) {
        let key = PhoneNormalization.matchingKey(contact.phoneNumber)
        guard !key.isEmpty, !recipients.contains(where: { $0.id == key }) else { return }
        recipients.append(
            RecipientChip(
                id: key,
                displayName: contact.name,
                phoneNumber: contact.phoneNumber
            )
        )
        query = ""
        errorMessage = nil
    }

    private func startConversation() async {
        if recipients.isEmpty && canAddManualNumber {
            addManualRecipient()
        }
        let numbers = recipients.map(\.phoneNumber)
        guard !numbers.isEmpty else { return }

        isStarting = true
        errorMessage = nil
        defer { isStarting = false }

        let cleanedGroupName = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldCreateGroup = numbers.count > 1 && preferRCSGroup
        let created = await store.startNewConversation(
            numbers: numbers,
            rcsGroupName: cleanedGroupName.isEmpty ? nil : cleanedGroupName,
            createRCSGroup: shouldCreateGroup
        )
        if created != nil {
            dismiss()
        } else {
            errorMessage = store.connectionModel.errorMessage
                ?? "Couldn't start conversation. Check your connection and phone number."
        }
    }
}

private struct NewConversationContactRow: View {
    let contact: Contact
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                AvatarView(
                    title: contact.name,
                    hexColor: contact.avatarHexColor,
                    isGroup: false,
                    size: 28
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.name)
                        .font(.body.weight(.medium))
                    Text(contact.formattedNumber ?? contact.phoneNumber)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "plus.circle")
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
