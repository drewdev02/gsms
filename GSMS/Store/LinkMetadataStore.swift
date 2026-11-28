import AppKit
import Foundation
@preconcurrency import LinkPresentation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class LinkMetadataStore {
    struct PreviewItem: Equatable, Sendable {
        let url: URL
        let title: String
        let host: String
        let thumbnailData: Data?
    }

    enum CacheState: Equatable {
        case loading
        case loaded(PreviewItem)
        case failed
    }

    static let shared = LinkMetadataStore()

    private var entries: [URL: CacheState] = [:]
    private var insertionOrder: [URL] = []
    private let maxEntries = 64

    nonisolated static func extractFirstHTTPSURL(from text: String, enabled: Bool = true) -> URL? {
        guard enabled, !text.isEmpty else { return nil }
        guard let detector = try? NSDataDetector(
            types: NSTextCheckingResult.CheckingType.link.rawValue
        ) else {
            return nil
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in detector.matches(in: text, options: [], range: range) {
            guard let candidate = match.url,
                  let scheme = candidate.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = candidate.host,
                  !host.isEmpty else {
                continue
            }
            return candidate
        }
        return nil
    }

    func state(for url: URL) -> CacheState? {
        entries[url]
    }

    func loadPreviewIfNeeded(for url: URL) async {
        if let existing = entries[url] {
            switch existing {
            case .loaded, .failed, .loading:
                return
            }
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        recordState(.loading, for: url)
        let fetched = await Self.fetchPreview(for: url)
        recordState(fetched.map(CacheState.loaded) ?? .failed, for: url)
    }

    private func recordState(_ state: CacheState, for url: URL) {
        if entries[url] == nil {
            insertionOrder.append(url)
        }
        entries[url] = state
        while insertionOrder.count > maxEntries {
            let evicted = insertionOrder.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }

    private nonisolated static func fetchPreview(for url: URL) async -> PreviewItem? {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let provider = LPMetadataProvider()
                provider.timeout = 8
                provider.startFetchingMetadata(for: url) { metadata, _ in
                    guard let metadata else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let host = url.host ?? url.absoluteString
                    let title = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let displayTitle = (title?.isEmpty == false) ? (title ?? host) : host

                    if let imageProvider = metadata.imageProvider ?? metadata.iconProvider {
                        imageProvider.loadDataRepresentation(
                            forTypeIdentifier: UTType.image.identifier
                        ) { data, _ in
                            continuation.resume(
                                returning: PreviewItem(
                                    url: url,
                                    title: displayTitle,
                                    host: host,
                                    thumbnailData: data
                                )
                            )
                        }
                    } else {
                        continuation.resume(
                            returning: PreviewItem(
                                url: url,
                                title: displayTitle,
                                host: host,
                                thumbnailData: nil
                            )
                        )
                    }
                }
            }
        }
    }
}
