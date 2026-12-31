import SwiftUI

/// Offered once, after pairing, while the menu bar icon is off. The answer is remembered either way.
struct MenuBarOfferCard: View {
    let preferences: AppPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keep GSMS in the menu bar?")
                .font(.headline)
            Text("The menu bar icon shows your unread count and opens GSMS from anywhere.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Not Now") {
                    preferences.hasAnsweredMenuBarPrompt = true
                }
                .keyboardShortcut(.cancelAction)
                Button("Show in Menu Bar") {
                    preferences.showMenuBarItem = true
                    preferences.hasAnsweredMenuBarPrompt = true
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(10)
    }
}
