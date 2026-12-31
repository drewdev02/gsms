import GSMSDomain
import SwiftUI

enum QuickSwitcherDestination: Identifiable, Equatable {
    case conversation(Conversation)
    case contact(Contact)

    var id: String {
        switch self {
        case .conversation(let conv):
            return "conv-\(conv.id.rawValue)"
        case .contact(let contact):
            return "contact-\(contact.id)"
        }
    }

    /// One VoiceOver label per row: name, unread count, archived state, then the last message.
    var accessibilityLabel: String {
        switch self {
        case .conversation(let conv):
            var parts = [conv.title]
            if conv.unreadCount > 0 {
                parts.append("\(conv.unreadCount) unread")
            }
            if conv.isArchived {
                parts.append("Archived")
            }
            if !conv.snippet.isEmpty {
                parts.append(conv.snippet)
            }
            return parts.joined(separator: ", ")
        case .contact(let contact):
            return [contact.name, contact.formattedNumber ?? contact.phoneNumber, "Start chat"]
                .joined(separator: ", ")
        }
    }
}

enum QuickSwitcherFilter {
    static func rank(
        conversations: [Conversation],
        contacts: [Contact],
        query: String,
        pinnedIDs: Set<ConversationID> = []
    ) -> [QuickSwitcherDestination] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return sortConversations(
                conversations.filter { !$0.isArchived },
                pinnedIDs: pinnedIDs
            ).map(QuickSwitcherDestination.conversation)
        }

        let titleMatches = sortConversations(
            conversations.filter { $0.title.localizedStandardContains(trimmed) },
            pinnedIDs: pinnedIDs
        )
        let titleIDs = Set(titleMatches.map(\.id))

        let secondaryMatches = sortConversations(
            conversations.filter { conv in
                guard !titleIDs.contains(conv.id) else { return false }
                if conv.snippet.localizedStandardContains(trimmed) {
                    return true
                }
                return conv.participants.contains { participant in
                    participantMatchesQuery(
                        name: participant.name,
                        formattedNumber: participant.formattedNumber,
                        normalizedNumber: participant.normalizedNumber,
                        query: trimmed
                    )
                }
            },
            pinnedIDs: pinnedIDs
        )

        let contactMatches = matchingContacts(
            contacts: contacts,
            existingConversations: conversations,
            query: trimmed
        )

        return titleMatches.map(QuickSwitcherDestination.conversation)
            + secondaryMatches.map(QuickSwitcherDestination.conversation)
            + contactMatches.map(QuickSwitcherDestination.contact)
    }

    private static func matchingContacts(
        contacts: [Contact],
        existingConversations: [Conversation],
        query: String
    ) -> [Contact] {
        let existingOneToOneNumbers = existingConversations
            .filter { !$0.isGroup }
            .flatMap(\.participants)
            .flatMap { [$0.normalizedNumber, $0.formattedNumber] }
            .filter { !$0.isEmpty }

        return contacts
            .filter { contact in
                let isDuplicateThread = existingOneToOneNumbers.contains { existing in
                    PhoneNormalization.hasEquivalentDigits(existing, contact.phoneNumber)
                }
                guard !isDuplicateThread else { return false }
                return participantMatchesQuery(
                    name: contact.name,
                    formattedNumber: contact.formattedNumber ?? "",
                    normalizedNumber: contact.phoneNumber,
                    query: query
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func sortConversations(
        _ list: [Conversation],
        pinnedIDs: Set<ConversationID>
    ) -> [Conversation] {
        list.sorted { lhs, rhs in
            let lhsPinned = pinnedIDs.contains(lhs.id)
            let rhsPinned = pinnedIDs.contains(rhs.id)
            if lhsPinned != rhsPinned { return lhsPinned }
            if (lhs.unreadCount > 0) != (rhs.unreadCount > 0) { return lhs.unreadCount > 0 }
            return lhs.lastMessageAt > rhs.lastMessageAt
        }
    }

    private static func participantMatchesQuery(
        name: String,
        formattedNumber: String,
        normalizedNumber: String,
        query: String
    ) -> Bool {
        if name.localizedStandardContains(query)
            || formattedNumber.localizedStandardContains(query)
            || normalizedNumber.localizedStandardContains(query) {
            return true
        }
        let queryDigits = query.filter(\.isNumber)
        guard !queryDigits.isEmpty else { return false }
        let numberDigits = normalizedNumber.filter(\.isNumber)
        return numberDigits.contains(queryDigits)
    }
}

/// A modal sheet that owns the keyboard while it is open: typing filters, arrows move the highlight,
/// Return opens, and Escape closes only this sheet.
struct QuickSwitcherModal: View {
    @Bindable var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var isSearchFocused: Bool

    private var results: [QuickSwitcherDestination] {
        QuickSwitcherFilter.rank(
            conversations: store.conversationsModel.all,
            contacts: store.contacts,
            query: query,
            pinnedIDs: store.conversationsModel.pinnedIDs
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Jump to conversation or contact…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isSearchFocused)
                    .onSubmit { openHighlightedResult() }
                    .onKeyPress(.upArrow) {
                        moveSelection(delta: -1)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        moveSelection(delta: 1)
                        return .handled
                    }
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            resultsList
        }
        .frame(width: 500)
        .onAppear {
            selectedIndex = 0
            isSearchFocused = true
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onChange(of: results.isEmpty) { _, isEmpty in
            if isEmpty {
                AccessibilityNotification.Announcement("No results").post()
            }
        }
    }

    @ViewBuilder
    private var resultsList: some View {
        if results.isEmpty {
            ContentUnavailableView(
                "No Matches",
                systemImage: "magnifyingglass",
                description: Text("Try a contact name or phone number.")
            )
            .frame(height: 220)
        } else {
            ScrollViewReader { proxy in
                List(Array(results.enumerated()), id: \.element.id) { index, item in
                    Button {
                        open(item)
                    } label: {
                        resultRow(item, isHighlighted: index == selectedIndex)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.accessibilityLabel)
                    .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                    .id(item.id)
                }
                .listStyle(.plain)
                .frame(maxHeight: 320)
                .onChange(of: selectedIndex) { _, newIndex in
                    if results.indices.contains(newIndex) {
                        proxy.scrollTo(results[newIndex].id, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func resultRow(_ item: QuickSwitcherDestination, isHighlighted: Bool) -> some View {
        rowContent(item)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHighlighted ? Color.accentColor.opacity(0.18) : Color.clear)
            )
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func rowContent(_ item: QuickSwitcherDestination) -> some View {
        switch item {
        case .conversation(let conv):
            HStack(spacing: 10) {
                AvatarView(
                    title: conv.title,
                    hexColor: conv.avatarHexColor,
                    isGroup: conv.isGroup,
                    size: 28,
                    imageData: store.avatarImageData(for: conv)
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(conv.title)
                        .font(.body.weight(.medium))
                    if !conv.snippet.isEmpty {
                        Text(conv.snippet)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if conv.isArchived {
                    Text("Archived")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        case .contact(let contact):
            HStack(spacing: 10) {
                AvatarView(
                    title: contact.name,
                    hexColor: contact.avatarHexColor,
                    isGroup: false,
                    size: 28,
                    imageData: contact.imageData
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name)
                        .font(.body.weight(.medium))
                    Text(contact.formattedNumber ?? contact.phoneNumber)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Start Chat")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
            }
        }
    }

    private func moveSelection(delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(0, selectedIndex + delta), results.count - 1)
        guard results.indices.contains(selectedIndex) else { return }
        AccessibilityNotification.Announcement(results[selectedIndex].accessibilityLabel).post()
    }

    private func openHighlightedResult() {
        guard results.indices.contains(selectedIndex) else { return }
        open(results[selectedIndex])
    }

    private func open(_ item: QuickSwitcherDestination) {
        dismiss()
        Task {
            switch item {
            case .conversation(let conv):
                await store.selectConversation(conv.id)
            case .contact(let contact):
                await store.startNewConversation(numbers: [contact.phoneNumber])
            }
        }
    }
}
