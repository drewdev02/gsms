import AppKit
import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct ComposerAttachmentsTests {
    @Test func fromURLMapsPNGAudioAndPDFWithAccurateMIMEAndMediaKind() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-composer-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pngURL = dir.appendingPathComponent("photo.png")
        let m4aURL = dir.appendingPathComponent("voice.m4a")
        let pdfURL = dir.appendingPathComponent("doc.pdf")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]).write(to: pngURL)
        try Data([0x00, 0x00, 0x00, 0x20, 0x66, 0x74, 0x79, 0x70]).write(to: m4aURL)
        try Data("%PDF-1.4\n".utf8).write(to: pdfURL)

        let png = try ComposerAttachmentLoader.fromURL(pngURL)
        #expect(png.kind == .image)
        #expect(png.mimeType == "image/png")
        #expect(png.fileName == "photo.png")

        let audio = try ComposerAttachmentLoader.fromURL(m4aURL)
        #expect(audio.kind == .audio)
        #expect(audio.mimeType == "audio/mp4" || audio.mimeType == "audio/m4a" || audio.mimeType == "audio/x-m4a")
        #expect(audio.fileName == "voice.m4a")

        let pdf = try ComposerAttachmentLoader.fromURL(pdfURL)
        #expect(pdf.kind == .document)
        #expect(pdf.mimeType == "application/pdf")
        #expect(pdf.fileName == "doc.pdf")
    }

    @Test func fromURLRejectsMissingFilesAndOversizedFiles() throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).png")
        #expect(throws: ComposerAttachmentError.fileNotFound) {
            _ = try ComposerAttachmentLoader.fromURL(missing)
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-size-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let bigURL = dir.appendingPathComponent("huge.bin")
        try Data(repeating: 0xAA, count: 64).write(to: bigURL)

        #expect(throws: ComposerAttachmentError.fileTooLarge(maxMegabytes: 100)) {
            _ = try ComposerAttachmentLoader.fromURL(bigURL, maxBytes: 16)
        }
        #expect(ComposerAttachmentLoader.maxAttachmentBytes == 100 * 1024 * 1024)
    }

    @Test func fromImageDataConvertsTIFFToPNGAndRejectsCorruptData() throws {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 2,
                pixelsHigh: 2,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let tiffData = try #require(rep.tiffRepresentation)
        let attachment = try ComposerAttachmentLoader.fromImageData(tiffData, fileName: "clip.png")

        #expect(attachment.kind == .image)
        #expect(attachment.mimeType == "image/png")
        #expect(attachment.fileName == "clip.png")
        #expect(attachment.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))

        #expect(throws: ComposerAttachmentError.invalidImageData) {
            _ = try ComposerAttachmentLoader.fromImageData(Data("not an image".utf8))
        }
    }

    @Test @MainActor func loadFromPasteboardHandlesImagesAndReturnsNilForPlainText() throws {
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        board.setString("Hello plain clipboard", forType: .string)
        #expect(ComposerAttachmentLoader.load(fromPasteboard: board) == nil)

        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 2,
                pixelsHigh: 2,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let png = try #require(rep.representation(using: .png, properties: [:]))
        board.clearContents()
        board.setData(png, forType: .png)

        let loaded = try #require(ComposerAttachmentLoader.load(fromPasteboard: board))
        #expect(loaded.errors.isEmpty)
        #expect(loaded.attachments.count == 1)
        #expect(loaded.attachments.first?.mimeType == "image/png")
    }
}
