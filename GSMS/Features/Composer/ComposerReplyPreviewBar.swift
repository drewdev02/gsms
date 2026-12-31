import AppKit
import SwiftUI

/// The "Replying to …" bar above the composer, with a button to cancel the reply.
struct ComposerReplyPreviewBar: View {
    let title: String
    let quotedText: String
    let fontScale: Double
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 3)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.scaled(.caption1, by: fontScale, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(quotedText)
                    .font(.scaled(.caption1, by: fontScale))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
            .help("Cancel reply")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
        )
    }
}
