import GSMSDomain
import SwiftUI

struct RecipientChip: Identifiable, Equatable {
    let id: String
    let displayName: String
    let phoneNumber: String
}

/// The selected recipients as removable chips.
struct RecipientChipsRow: View {
    let chips: [RecipientChip]
    let onRemove: (RecipientChip) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chips) { chip in
                    HStack(spacing: 4) {
                        Text(chip.displayName)
                            .font(.caption.weight(.medium))
                        Button {
                            onRemove(chip)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(chip.displayName)")
                        .help("Remove recipient")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                }
            }
        }
    }
}

/// "Add <typed number>" at the top of the suggestions list.
struct NewConversationManualRow: View {
    let query: String
    let isHighlighted: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Add \(query)")
                    .font(.body.weight(.medium))
                Spacer()
                Text("Phone Number")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .suggestionHighlight(isHighlighted)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

struct NewConversationContactRow: View {
    let contact: Contact
    let isHighlighted: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                AvatarView(
                    title: contact.name,
                    hexColor: contact.avatarHexColor,
                    isGroup: false,
                    size: 28,
                    imageData: contact.imageData
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.name)
                        .font(.body.weight(.medium))
                    Text(contact.formattedNumber ?? contact.phoneNumber)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                // The icon changes too, so the highlight isn't conveyed by colour alone.
                Image(systemName: isHighlighted ? "arrow.turn.down.left" : "plus.circle")
                    .foregroundStyle(.secondary)
            }
            .suggestionHighlight(isHighlighted)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// Error banner, divider and the Start Chat button.
struct NewConversationFooter: View {
    let hint: String
    let errorMessage: String?
    let isStarting: Bool
    let canStart: Bool
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 0) {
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
            Divider()
            HStack {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onStart) {
                    if isStarting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Start Chat")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canStart)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }
}

private extension View {
    func suggestionHighlight(_ isHighlighted: Bool) -> some View {
        padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHighlighted ? Color.accentColor.opacity(0.15) : Color.clear)
            )
            .contentShape(Rectangle())
    }
}
