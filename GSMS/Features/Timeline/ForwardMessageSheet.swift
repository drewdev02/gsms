import GSMSDomain
import SwiftUI

struct ForwardMessageSheet: View {
    @Bindable var store: ChatStore
    let message: Message

    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""
    @FocusState private var isSearchFocused: Bool

    private var candidateConversations: [Conversation] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = store.conversationsModel.all.filter { !$0.isArchived }
        guard !query.isEmpty else { return base }
        return base.filter { conv in
            conv.title.lowercased().contains(query)
                || conv.snippet.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Forward Message")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            previewBanner

            TextField("Search conversations…", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .focused($isSearchFocused)
                .task { isSearchFocused = true }

            List(candidateConversations) { conversation in
                Button {
                    let targetID = conversation.id
                    dismiss()
                    Task {
                        await store.forwardMessage(message, to: targetID)
                    }
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(
                            title: conversation.title,
                            hexColor: conversation.avatarHexColor,
                            isGroup: conversation.isGroup,
                            size: 28,
                            imageData: store.avatarImageData(for: conversation)
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(conversation.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            if !conversation.snippet.isEmpty {
                                Text(conversation.snippet)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Image(systemName: "arrowshape.turn.up.forward")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.inset)
        }
        .padding(16)
        .frame(width: 380, height: 420)
        .defaultFocus($isSearchFocused, true)
    }

    private var previewBanner: some View {
        let trimmed = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary: String = if !trimmed.isEmpty {
            trimmed
        } else if !message.attachments.isEmpty {
            "\(message.attachments.count) attachment(s)"
        } else {
            "Message"
        }

        return HStack(spacing: 8) {
            Image(systemName: "quote.opening")
                .foregroundStyle(.secondary)
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
        )
    }
}
