import AppKit
import GSMSDomain
import SwiftUI
import UniformTypeIdentifiers

enum AttachmentPresentation {
    static func fittingSize(
        width: Int?,
        height: Int?,
        maxWidth: CGFloat = 320,
        maxHeight: CGFloat = 280
    ) -> CGSize {
        guard let width, let height, width > 0, height > 0 else {
            return CGSize(width: min(240, maxWidth), height: min(160, maxHeight))
        }
        let rawWidth = CGFloat(width)
        let rawHeight = CGFloat(height)
        let scale = min(maxWidth / rawWidth, maxHeight / rawHeight, 1.0)
        return CGSize(
            width: (rawWidth * scale).rounded(),
            height: (rawHeight * scale).rounded()
        )
    }

    static func displaySubtitle(for attachment: Attachment) -> String {
        guard let bytes = attachment.byteSize else {
            return attachment.mimeType
        }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let ext = attachment.preferredExtension
        let label = ext == "bin" ? attachment.mimeType : ext.uppercased()
        return "\(label) · \(sizeText)"
    }
}

struct AttachmentBubbleView: View {
    @Bindable var store: ChatStore
    let message: Message
    let attachment: Attachment
    let isOutgoing: Bool

    @State private var localURL: URL?
    @State private var decodedImage: NSImage?
    @State private var isLoading = false

    private var needsFullSize: Bool {
        if case .remote(_, _, let flag) = attachment.source {
            return flag
        }
        return false
    }

    var body: some View {
        Group {
            switch attachment.kind {
            case .image:
                imageContent
            case .audio:
                audioContent
            case .video, .document, .other:
                fileCardContent
            }
        }
        .task(id: "\(attachment.id)-\(needsFullSize)") {
            await loadAttachment()
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        let size = AttachmentPresentation.fittingSize(
            width: attachment.width,
            height: attachment.height
        )
        ZStack(alignment: .bottomTrailing) {
            if let decodedImage {
                let imageView = Image(nsImage: decodedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onTapGesture {
                        if let localURL {
                            QuickLookCoordinator.shared.preview(url: localURL)
                        }
                    }

                if let localURL {
                    imageView
                        .draggable(localURL)
                        .contextMenu { attachmentContextMenu(for: localURL) }
                } else {
                    imageView
                }
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.secondary.opacity(0.16))
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "photo")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
            }

            if needsFullSize {
                Button("Load HD") {
                    Task { await store.requestFullSizeImage(for: message, attachment: attachment) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .padding(8)
            }
        }
    }

    @ViewBuilder
    private var audioContent: some View {
        if let localURL {
            AudioPlayerBubbleView(url: localURL, isOutgoing: isOutgoing)
                .contextMenu { attachmentContextMenu(for: localURL) }
        } else if isLoading {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading audio…")
                    .font(.caption)
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.85) : .secondary)
            }
            .padding(.vertical, 6)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "waveform.slash")
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.85) : .secondary)
                Text("Audio unavailable")
                    .font(.caption)
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.85) : .secondary)
                Button("Retry") {
                    Task { await loadAttachment() }
                }
                .buttonStyle(.link)
                .font(.caption.weight(.semibold))
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var fileCardContent: some View {
        let card = HStack(spacing: 10) {
            Image(systemName: attachment.kind == .video ? "film" : "doc.fill")
                .font(.title3)
                .foregroundStyle(isOutgoing ? .white : Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.fileName)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(isOutgoing ? .white : .primary)
                    .lineLimit(1)
                Text(AttachmentPresentation.displaySubtitle(for: attachment))
                    .font(.caption2)
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.8) : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isLoading {
                ProgressView()
                    .controlSize(.small)
            } else if let localURL {
                Button {
                    saveAttachment(from: localURL)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(isOutgoing ? .white : Color.accentColor)
                }
                .buttonStyle(.plain)
                .help("Save File")
            }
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
                .onTapGesture { QuickLookCoordinator.shared.preview(url: localURL) }
                .draggable(localURL)
                .contextMenu { attachmentContextMenu(for: localURL) }
        } else {
            card
        }
    }

    @ViewBuilder
    private func attachmentContextMenu(for url: URL) -> some View {
        Button {
            QuickLookCoordinator.shared.preview(url: url)
        } label: {
            Label("Quick Look", systemImage: "eye")
        }

        Button {
            saveAttachment(from: url)
        } label: {
            Label("Save As…", systemImage: "square.and.arrow.down")
        }
    }

    private func loadAttachment() async {
        isLoading = true
        defer { isLoading = false }
        let url = await store.loadAttachmentURL(for: attachment)
        localURL = url
        if attachment.kind == .image, let url {
            let loaded = await Task.detached(priority: .userInitiated) {
                NSImage(contentsOf: url)
            }.value
            decodedImage = loaded
        }
    }

    private func saveAttachment(from sourceURL: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.fileName
        if let type = UTType(mimeType: attachment.mimeType) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try? FileManager.default.copyItem(at: sourceURL, to: destination)
    }
}
