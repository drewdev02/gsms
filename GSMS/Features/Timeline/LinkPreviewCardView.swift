import AppKit
import SwiftUI

struct LinkPreviewCardView: View {
    let url: URL
    let isOutgoing: Bool
    let fontScale: Double
    var metadataStore: LinkMetadataStore = .shared

    var body: some View {
        Group {
            if case .loaded(let item) = metadataStore.state(for: url) {
                cardButton(for: item)
            }
        }
        .task(id: url) {
            await metadataStore.loadPreviewIfNeeded(for: url)
        }
    }

    private func cardButton(for item: LinkMetadataStore.PreviewItem) -> some View {
        Button {
            NSWorkspace.shared.open(item.url)
        } label: {
            HStack(spacing: 10) {
                if let data = item.thumbnailData, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(systemName: "link")
                        .font(.body)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.secondary.opacity(0.16))
                        )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.scaled(.caption1, by: fontScale, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(item.host)
                        .font(.scaled(.caption2, by: fontScale))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .foregroundStyle(isOutgoing ? .white : .primary)
            .padding(8)
            .frame(maxWidth: 280, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOutgoing ? Color.black.opacity(0.18) : Color.secondary.opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Link preview: \(item.title), \(item.host)")
        .accessibilityHint("Opens the link in your browser")
    }
}
