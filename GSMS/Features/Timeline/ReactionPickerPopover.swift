import AppKit
import SwiftUI

struct ReactionPickerPopover: View {
    static let quickEmojis = ["❤️", "👍", "👎", "😂", "😮", "😢"]

    let onSelectEmoji: (String) -> Void

    @State private var showCustomInput = false
    @State private var customEmoji = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Self.quickEmojis, id: \.self) { emoji in
                    Button {
                        onSelectEmoji(emoji)
                    } label: {
                        Text(emoji)
                            .font(.title3)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showCustomInput.toggle()
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .help("Custom Emoji")
            }

            if showCustomInput {
                HStack(spacing: 6) {
                    TextField("Paste emoji", text: $customEmoji)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                        .onSubmit { submitCustom() }

                    Button("Add") {
                        submitCustom()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(customEmoji.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        NSApp.orderFrontCharacterPalette(nil)
                    } label: {
                        Image(systemName: "face.smiling")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Open Emoji Picker")
                }
            }
        }
        .padding(10)
    }

    private func submitCustom() {
        let trimmed = customEmoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return }
        onSelectEmoji(String(first))
    }
}
