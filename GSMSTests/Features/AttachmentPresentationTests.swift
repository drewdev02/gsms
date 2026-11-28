import CoreGraphics
import Foundation
import GSMSDomain
import Testing
@testable import GSMS

struct AttachmentPresentationTests {
    @Test func fittingSizePreservesAspectRatioWithinBoundsAndHandlesMissingDimensions() {
        let wide = AttachmentPresentation.fittingSize(width: 1600, height: 800, maxWidth: 320, maxHeight: 280)
        #expect(wide == CGSize(width: 320, height: 160))

        let tall = AttachmentPresentation.fittingSize(width: 400, height: 1000, maxWidth: 320, maxHeight: 280)
        #expect(tall == CGSize(width: 112, height: 280))

        let small = AttachmentPresentation.fittingSize(width: 120, height: 80, maxWidth: 320, maxHeight: 280)
        #expect(small == CGSize(width: 120, height: 80))

        let unknown = AttachmentPresentation.fittingSize(width: nil, height: nil, maxWidth: 320, maxHeight: 280)
        #expect(unknown == CGSize(width: 240, height: 160))
    }

    @Test func displaySubtitleFormatsSizeAndDocumentMetadata() {
        let doc = Attachment(
            id: "d-1",
            kind: .document,
            fileName: "Statement.pdf",
            mimeType: "application/pdf",
            byteSize: 2_048,
            source: .unavailable
        )
        let subtitle = AttachmentPresentation.displaySubtitle(for: doc)
        #expect(subtitle.contains("PDF") || subtitle.contains("application/pdf"))
        #expect(subtitle.contains("KB"))

        let noSize = Attachment(
            id: "d-2",
            kind: .other,
            fileName: "notes.txt",
            mimeType: "text/plain",
            byteSize: nil,
            source: .unavailable
        )
        #expect(AttachmentPresentation.displaySubtitle(for: noSize) == "text/plain")
    }
}
