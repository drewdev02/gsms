import CryptoKit
import Foundation

public actor MediaCacheStore {
    public static let defaultMaxBytes: Int64 = 250 * 1024 * 1024

    public let directoryURL: URL
    public let maxBytes: Int64

    public init(
        directoryURL: URL = MediaCacheStore.defaultDirectory(
            bundleIdentifier: Bundle.main.bundleIdentifier
        ),
        maxBytes: Int64 = MediaCacheStore.defaultMaxBytes
    ) {
        self.directoryURL = directoryURL
        self.maxBytes = max(1, maxBytes)
    }

    public static func defaultDirectory(bundleIdentifier: String?) -> URL {
        LaunchSnapshotStore.defaultDirectory(bundleIdentifier: bundleIdentifier)
            .deletingLastPathComponent()
            .appendingPathComponent("media-cache", isDirectory: true)
    }

    public func cachedURL(forKey key: String, fileExtension: String) -> URL? {
        let url = fileURL(forKey: key, fileExtension: fileExtension)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    public func store(data: Data, forKey key: String, fileExtension: String) throws -> URL {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directoryURL.path)

        let url = fileURL(forKey: key, fileExtension: fileExtension)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        pruneIfNeeded(preserving: url)
        return url
    }

    public func clear() throws {
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return }
        try FileManager.default.removeItem(at: directoryURL)
    }

    private func fileURL(forKey key: String, fileExtension: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        let cleanedExt = fileExtension
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        let ext = cleanedExt.isEmpty ? "bin" : cleanedExt
        return directoryURL.appendingPathComponent("\(name).\(ext)", isDirectory: false)
    }

    private func pruneIfNeeded(preserving protectedURL: URL) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        struct Entry {
            let url: URL
            let size: Int64
            let modifiedAt: Date
        }

        var entries: [Entry] = []
        var totalSize: Int64 = 0

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                continue
            }
            let size = Int64(values.fileSize ?? 0)
            let modifiedAt = values.contentModificationDate ?? .distantPast
            totalSize += size
            entries.append(Entry(url: url, size: size, modifiedAt: modifiedAt))
        }

        guard totalSize > maxBytes else { return }
        let candidates = entries
            .filter { $0.url.standardizedFileURL != protectedURL.standardizedFileURL }
            .sorted { $0.modifiedAt < $1.modifiedAt }

        for entry in candidates where totalSize > maxBytes {
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                totalSize -= entry.size
            }
        }
    }
}
