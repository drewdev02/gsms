import Foundation
import Testing
@testable import GSMSDomain

struct DomainBoundaryTests {
    @Test func domainSourceImportsOnlyFoundation() throws {
        let domainDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GSMSDomain")
        let files = try FileManager.default.contentsOfDirectory(at: domainDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(files.count >= 8)
        let forbidden = ["LibGM", "GMProto", "GMCrypto", "WebKit", "AppKit", "SwiftUI"]
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for mod in forbidden {
                #expect(!source.contains("import \(mod)"), "Forbidden import \(mod) in \(file.lastPathComponent)")
            }
        }
    }
}
