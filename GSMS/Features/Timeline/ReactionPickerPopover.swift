import AppKit
import SwiftUI

struct ReactionPickerPopover: View {
    struct QuickEmoji: Identifiable {
        let emoji: String
        let name: String
        var id: String { emoji }
    }

    static let quickEmojis: [QuickEmoji] = [
        QuickEmoji(emoji: "❤️", name: "Red heart"),
        QuickEmoji(emoji: "👍", name: "Thumbs up"),
        QuickEmoji(emoji: "👎", name: "Thumbs down"),
        QuickEmoji(emoji: "😂", name: "Face with tears of joy"),
        QuickEmoji(emoji: "😮", name: "Face with open mouth"),
        QuickEmoji(emoji: "😢", name: "Crying face"),
    ]

    let onSelectEmoji: (String) -> Void

    @State private var isShowingPicker = false
    @State private var pickedText = ""
    @FocusState private var isCaptureFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Self.quickEmojis) { item in
                    Button {
                        onSelectEmoji(item.emoji)
                    } label: {
                        Text(item.emoji)
                            .font(.title3)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                    .help(item.name)
                }

                Button("More…") {
                    isShowingPicker = true
                    NSApp.orderFrontCharacterPalette(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Choose another emoji in the emoji picker")
            }

            if isShowingPicker {
                TextField("Emoji from the picker", text: $pickedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .focused($isCaptureFocused)
                    .task { isCaptureFocused = true }
                    .onChange(of: pickedText) { _, newText in
                        guard let emoji = MessagePresentation.pickedEmoji(from: newText) else { return }
                        pickedText = ""
                        onSelectEmoji(emoji)
                    }
            }
        }
        .padding(10)
    }
}
