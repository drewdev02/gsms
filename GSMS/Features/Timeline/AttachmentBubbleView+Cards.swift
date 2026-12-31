import GSMSDomain
import SwiftUI

/// Audio and file cards, plus the failure state and Retry button shared by all attachment kinds.
extension AttachmentBubbleView {
    @ViewBuilder
    var audioContent: some View {
        switch loadState {
        case .loaded(let url):
            AudioPlayerBubbleView(url: url, isOutgoing: isOutgoing, fontScale: fontScale)
                .contextMenu { attachmentContextMenu(for: url) }
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading audio…")
                    .font(.scaled(.caption1, by: fontScale))
                    .foregroundStyle(isOutgoing ? Color.white : .secondary)
            }
            .padding(.vertical, 6)
        case .failed:
            failureContent(for: .audio)
                .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    var fileCardContent: some View {
        let card = HStack(spacing: 10) {
            Button {
                if let localURL {
                    QuickLookCoordinator.shared.preview(url: localURL)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: attachment.kind == .video ? "film" : "doc.fill")
                        .font(.title3)
                        .foregroundStyle(isOutgoing ? .white : Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(attachment.fileName)
                            .font(.scaled(.callout, by: fontScale, weight: .medium))
                            .foregroundStyle(isOutgoing ? .white : .primary)
                            .lineLimit(1)
                        Text(fileSubtitle)
                            .font(.scaled(.caption2, by: fontScale))
                            .foregroundStyle(isOutgoing ? Color.white : .secondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(localURL == nil)
            .accessibilityLabel("\(accessibleName): \(attachment.fileName)")
            .accessibilityHint(localURL == nil ? "" : "Opens in Quick Look")

            Spacer(minLength: 8)

            trailingControl
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 210, maxWidth: 290)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isOutgoing ? Color.black.opacity(0.16) : Color.secondary.opacity(0.12))
        )

        if let localURL {
            card
                .draggable(localURL)
                .contextMenu { attachmentContextMenu(for: localURL) }
        } else {
            card
        }
    }

    var fileSubtitle: String {
        if loadState == .failed {
            return MessagePresentation.loadFailureText(for: attachment.kind)
        }
        return AttachmentPresentation.displaySubtitle(for: attachment)
    }

    @ViewBuilder
    var trailingControl: some View {
        switch loadState {
        case .loading:
            ProgressView()
                .controlSize(.small)
        case .loaded(let url):
            Button {
                saveAttachment(from: url)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(isOutgoing ? .white : Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save File")
            .help("Save File")
        case .failed:
            retryButton
        }
    }

    /// Shown in place of media that could not be loaded, with a Retry button.
    @ViewBuilder
    func failureContent(for kind: MediaKind) -> some View {
        VStack(spacing: 6) {
            Image(systemName: kind == .audio ? "waveform.slash" : "exclamationmark.triangle")
                .foregroundStyle(isOutgoing ? Color.white : .secondary)
            Text(MessagePresentation.loadFailureText(for: kind))
                .font(.scaled(.caption1, by: fontScale))
                .foregroundStyle(isOutgoing ? Color.white : .secondary)
                .multilineTextAlignment(.center)
            retryButton
        }
        .padding(8)
    }

    var retryButton: some View {
        Button("Retry") {
            Task { await loadAttachment() }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.scaled(.caption1, by: fontScale, weight: .semibold))
        .help("Try downloading again")
    }
}
