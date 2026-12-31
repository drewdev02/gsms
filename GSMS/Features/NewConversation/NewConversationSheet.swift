import GSMSDomain
import SwiftUI

struct NewConversationSheet: View {
    private enum Field: Hashable {
        case recipients
    }

    @Bindable var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    @State private var query = ""
    @State private var recipients: [RecipientChip] = []
    @State private var groupName = ""
    @State private var preferRCSGroup = true
    @State private var isStarting = false
    @State private var errorMessage: String?
    @State private var highlightedSuggestion: NewConversationRecipientPolicy.Suggestion?

    private typealias Policy = NewConversationRecipientPolicy

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingContacts: [Contact] {
        Policy.matchingContacts(
            store.contacts,
            query: trimmedQuery,
            selectedKeys: Set(recipients.map(\.id))
        )
    }

    private var canAddManualNumber: Bool {
        Policy.canAddManualNumber(trimmedQuery, existingIDs: Set(recipients.map(\.id)))
    }

    private var canStartConversation: Bool {
        (!recipients.isEmpty || canAddManualNumber) && !isStarting
    }

    /// The rows of the suggestions list, in display order.
    private var suggestions: [Policy.Suggestion] {
        (canAddManualNumber ? [.typedNumber] : []) + matchingContacts.map { .contact($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            recipientEntrySection
            Divider()
            contactsListSection
            NewConversationFooter(
                hint: footerHint,
                errorMessage: errorMessage,
                isStarting: isStarting,
                canStart: canStartConversation
            ) {
                Task { await startConversation() }
            }
        }
        .frame(minWidth: 430, idealWidth: 460, minHeight: 440, idealHeight: 490)
        .defaultFocus($focusedField, .recipients)
        .task {
            // With keyboard navigation on, the sheet focuses Cancel first; take focus once it is on screen.
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            focusedField = .recipients
        }
        .onChange(of: query) { _, _ in
            highlightedSuggestion = nil
        }
        .task {
            await store.refreshContacts()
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
                .focused($focusedField, equals: .recipients)
                .accessibilityLabel("Recipient")
                .onSubmit {
                    submitFromField()
                }
                .onKeyPress(.downArrow) {
                    moveHighlight(by: 1)
                }
                .onKeyPress(.upArrow) {
                    moveHighlight(by: -1)
                }

            if !recipients.isEmpty {
                RecipientChipsRow(chips: recipients) { chip in
                    recipients.removeAll { $0.id == chip.id }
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
                NewConversationManualRow(
                    query: trimmedQuery,
                    isHighlighted: highlightedSuggestion == .typedNumber
                ) {
                    addManualRecipient()
                }
            }

            if matchingContacts.isEmpty && !canAddManualNumber {
                ContentUnavailableView(
                    store.contacts.isEmpty ? "Enter a Phone Number" : "No Matching Contacts",
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text("Type a phone number above to start texting even without Contacts access.")
                )
            } else {
                ForEach(matchingContacts) { contact in
                    NewConversationContactRow(
                        contact: contact,
                        isHighlighted: highlightedSuggestion == .contact(contact.id)
                    ) {
                        addContact(contact)
                    }
                }
            }
        }
        .listStyle(.inset)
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

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        let ids = suggestions
        guard !ids.isEmpty else { return .ignored }
        highlightedSuggestion = Policy.nextHighlight(current: highlightedSuggestion, in: ids, step: step)
        return .handled
    }

    /// Return activates the highlighted suggestion. Otherwise it adds what was typed,
    /// or starts the chat when nothing is typed.
    private func submitFromField() {
        if let highlighted = highlightedSuggestion, suggestions.contains(highlighted) {
            activate(highlighted)
            return
        }
        let action = Policy.submitAction(
            hasTypedText: !trimmedQuery.isEmpty,
            canAddManualNumber: canAddManualNumber,
            hasFirstMatch: !matchingContacts.isEmpty,
            hasRecipients: !recipients.isEmpty && !isStarting
        )
        switch action {
        case .addTypedNumber:
            addManualRecipient()
        case .addFirstMatch:
            if let first = matchingContacts.first {
                addContact(first)
            }
        case .startChat:
            Task { await startConversation() }
        case .nothing:
            break
        }
    }

    private func activate(_ suggestion: Policy.Suggestion) {
        switch suggestion {
        case .typedNumber:
            addManualRecipient()
        case .contact(let id):
            if let contact = matchingContacts.first(where: { $0.id == id }) {
                addContact(contact)
            }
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
