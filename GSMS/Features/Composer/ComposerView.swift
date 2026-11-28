import GSMSDomain
import SwiftUI

struct ComposerView: View {
    @Bindable var store: ChatStore
    let conversation: Conversation

    @State private var preferRCS = true

    private var draft: Draft {
        store.draftsModel.draft(for: conversation.id)
    }

    private var canSend: Bool {
        !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quotedMessage: Message? {
        guard let replyID = draft.replyToMessageID else { return nil }
        return store.timelineModel.messages(for: conversation.id).first { $0.id == replyID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let replyID = draft.replyToMessageID {
                replyPreviewBar(replyID: replyID)
            }

            HStack(alignment: .bottom, spacing: 8) {
                if store.connectionModel.simCards.count > 1 {
                    simSelectorMenu
                }

                if conversation.isRCS {
                    Button {
                        preferRCS.toggle()
                    } label: {
                        Text(preferRCS ? "RCS" : "SMS")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(
                                    preferRCS ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.14)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preferRCS ? "Sending via RCS when available" : "Prefer SMS fallback")
                }

                inputBox

                Button {
                    submitMessage()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.45))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help("Send Message")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var inputBox: some View {
        let binding = Binding<String>(
            get: { draft.text },
            set: { newValue in
                let oldValue = draft.text
                store.draftsModel.setText(newValue, for: conversation.id)
                store.scheduleSnapshotSave()
                updateTypingState(from: oldValue, to: newValue)
            }
        )
        let placeholder = conversation.isRCS && preferRCS ? "RCS Message" : "Text Message"

        return ZStack(alignment: .topLeading) {
            if draft.text.isEmpty {
                Text(placeholder)
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 9)
                    .padding(.top, 6)
                    .allowsHitTesting(false)
            }

            ComposerTextView(
                conversationID: conversation.id,
                text: binding,
                placeholder: placeholder,
                onSubmit: submitMessage
            )
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
    }

    private var simSelectorMenu: some View {
        let activeSIMNumber = draft.selectedSIMNumber
            ?? conversation.simNumber
            ?? store.connectionModel.simCards.first(where: \.isDefault)?.simNumber
        let activeSIM = store.connectionModel.simCards.first { $0.simNumber == activeSIMNumber }

        return Menu {
            ForEach(store.connectionModel.simCards, id: \.simNumber) { card in
                Button {
                    store.draftsModel.setSIM(card.simNumber, for: conversation.id)
                    store.scheduleSnapshotSave()
                } label: {
                    HStack {
                        Text("\(card.carrierName) (SIM \(card.simNumber))")
                        if card.simNumber == activeSIMNumber {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Label(
                activeSIM.map { "SIM \($0.simNumber)" } ?? "SIM",
                systemImage: "simcard"
            )
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.secondary.opacity(0.14)))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(activeSIM?.carrierName ?? "Select SIM")
    }

    private func replyPreviewBar(replyID: MessageID) -> some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 3)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 1) {
                Text(replyHeaderTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(quotedMessage?.body ?? "Quoted message (\(replyID.rawValue))")
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                store.draftsModel.setReply(nil, for: conversation.id)
                store.scheduleSnapshotSave()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Cancel Reply")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
        )
    }

    private var replyHeaderTitle: String {
        guard let quotedMessage else { return "Replying to message" }
        return quotedMessage.isOutgoing ? "Replying to yourself" : "Replying to \(quotedMessage.senderName)"
    }

    private func submitMessage() {
        guard canSend else { return }
        let sendRCS = conversation.isRCS && preferRCS
        Task {
            await store.sendCurrentDraft(forceRCS: sendRCS)
        }
    }

    private func updateTypingState(from oldValue: String, to newValue: String) {
        let wasEmpty = oldValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isEmpty = newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            if !wasEmpty {
                store.notifyTypingIfNeeded(for: conversation.id, isTyping: false)
            }
        } else if newValue != oldValue {
            store.notifyTypingIfNeeded(for: conversation.id, isTyping: true)
        }
    }
}
