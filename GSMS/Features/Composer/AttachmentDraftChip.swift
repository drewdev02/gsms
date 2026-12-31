import AppKit
import GSMSDomain
import SwiftUI

struct AttachmentDraftChip: View {
    let attachment: OutgoingAttachment
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            previewBadge

            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.fileName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .frame(maxWidth: 130, alignment: .leading)
                Text(byteCountLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(attachment.fileName)")
            .help("Remove attachment")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
        )
    }

    @ViewBuilder
    private var previewBadge: some View {
        if attachment.kind == .image, let nsImage = NSImage(data: attachment.data) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: iconName)
                .font(.body)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        }
    }

    private var iconName: String {
        switch attachment.kind {
        case .image: "photo"
        case .video: "video.fill"
        case .audio: "waveform"
        case .document: "doc.text.fill"
        case .other: "paperclip"
        }
    }

    private var byteCountLabel: String {
        ByteCountFormatter.string(fromByteCount: Int64(attachment.data.count), countStyle: .file)
    }
}
