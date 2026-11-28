import Foundation
import Testing
@testable import GSMSData

struct MediaCacheStoreTests {
    private static func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-media-cache-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func storesWithRestrictivePermissionsAndEvictsOldestOverCap() async throws {
        let dir = Self.makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = MediaCacheStore(directoryURL: dir, maxBytes: 250)
        let firstURL = try await store.store(
            data: Data(repeating: 0x11, count: 140),
            forKey: "media-a",
            fileExtension: "png"
        )
        #expect(firstURL.pathExtension == "png")
        #expect(await store.cachedURL(forKey: "media-a", fileExtension: "png") == firstURL)

        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dir.path)
        let fileAttrs = try FileManager.default.attributesOfItem(atPath: firstURL.path)
        #expect((dirAttrs[.posixPermissions] as? Int) == 0o700)
        #expect((fileAttrs[.posixPermissions] as? Int) == 0o600)

        try await Task.sleep(for: .milliseconds(20))
        let secondURL = try await store.store(
            data: Data(repeating: 0x22, count: 150),
            forKey: "media-b",
            fileExtension: "m4a"
        )
        #expect(FileManager.default.fileExists(atPath: secondURL.path))
        #expect(await store.cachedURL(forKey: "media-a", fileExtension: "png") == nil)
    }
}
