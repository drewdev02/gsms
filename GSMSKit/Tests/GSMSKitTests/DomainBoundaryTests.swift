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
        #expect(files.count >= 10)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let imports = source
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("import ") }
            #expect(imports == ["import Foundation"], "Unexpected imports in \(file.lastPathComponent): \(imports)")
        }
    }
}
