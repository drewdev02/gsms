import SwiftUI

/// The bar above the timeline for finding messages in the open conversation.
struct TimelineFindBar: View {
    @Binding var query: String
    let matchCount: Int
    let activeIndex: Int
    let focusTrigger: Int
    let onStep: (Int) -> Void
    let onDone: () -> Void

    @FocusState private var isFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("Find in conversation…", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .focused($isFieldFocused)
                .accessibilityLabel("Find in conversation")
                .onSubmit { onStep(1) }
                .task(id: focusTrigger) {
                    // The field isn't in the window yet when the bar first appears, and focus set then is lost.
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled else { return }
                    isFieldFocused = true
                }

            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(matchCount == 0 ? "No matches" : "\(min(activeIndex + 1, matchCount)) of \(matchCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                onStep(-1)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(matchCount == 0)
            .accessibilityLabel("Previous match")
            .help("Previous match")

            Button {
                onStep(1)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(matchCount == 0)
            .accessibilityLabel("Next match")
            .help("Next match")

            Spacer()

            Button("Done", action: onDone)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
