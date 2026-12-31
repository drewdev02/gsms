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
    /// Where the attachment is in its download.
    enum LoadState: Equatable {
        case loading
        case loaded(URL)
        case failed
    }

    @Bindable var store: ChatStore
    let message: Message
    let attachment: Attachment
    let isOutgoing: Bool

    @State var loadState: LoadState = .loading
    @State var decodedImage: NSImage?

    var needsFullSize: Bool {
        if case .remote(_, _, let flag) = attachment.source {
            return flag
        }
        return false
    }

    var localURL: URL? {
        if case .loaded(let url) = loadState { return url }
        return nil
    }

    var fontScale: Double { store.preferences.fontScale }

    var accessibleName: String {
        MessagePresentation.attachmentLabel(
            kind: attachment.kind,
            senderName: message.senderName,
            isOutgoing: isOutgoing
        )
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
            if let decodedImage, let localURL {
                Button {
                    QuickLookCoordinator.shared.preview(url: localURL)
                } label: {
                    Image(nsImage: decodedImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .draggable(localURL)
                .contextMenu { attachmentContextMenu(for: localURL) }
                .accessibilityLabel(accessibleName)
                .accessibilityHint("Opens in Quick Look")
            } else {
                imagePlaceholder(size: size)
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
    private func imagePlaceholder(size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.secondary.opacity(0.16))
            .frame(width: size.width, height: size.height)
            .overlay {
                switch loadState {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Loading photo")
                case .failed:
                    failureContent(for: .image)
                case .loaded:
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
    }

    @ViewBuilder
    func attachmentContextMenu(for url: URL) -> some View {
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

    func loadAttachment() async {
        loadState = .loading
        let url = await store.loadAttachmentURL(for: attachment)
        // A cancelled load (the row scrolled away) is not a failure; the next appearance tries again.
        if Task.isCancelled { return }
        guard let url else {
            loadState = .failed
            return
        }
        guard attachment.kind == .image else {
            loadState = .loaded(url)
            return
        }
        let image = await Task.detached(priority: .userInitiated) {
            NSImage(contentsOf: url)
        }.value
        if Task.isCancelled { return }
        decodedImage = image
        loadState = image == nil ? .failed : .loaded(url)
    }

    func saveAttachment(from sourceURL: URL) {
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
