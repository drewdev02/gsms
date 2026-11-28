import AppKit
import Foundation
import GSMSDomain
import UniformTypeIdentifiers

enum ComposerAttachmentError: LocalizedError, Equatable {
    case fileNotFound
    case unreadableFile
    case fileTooLarge(maxMegabytes: Int)
    case invalidImageData

    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "The selected file could not be found."
        case .unreadableFile:
            return "The selected file could not be read."
        case .fileTooLarge(let maxMegabytes):
            return "Attachments must be \(maxMegabytes) MB or smaller."
        case .invalidImageData:
            return "Could not decode image data from the clipboard or drop."
        }
    }
}

enum ComposerAttachmentLoader {
    static let maxAttachmentBytes = 100 * 1024 * 1024

    static func fromURL(_ url: URL, maxBytes: Int = maxAttachmentBytes) throws -> OutgoingAttachment {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ComposerAttachmentError.fileNotFound
        }

        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentTypeKey])
        if values?.isDirectory == true {
            throw ComposerAttachmentError.unreadableFile
        }
        let maxMB = max(1, maxAttachmentBytes / (1024 * 1024))
        if let fileSize = values?.fileSize, fileSize > maxBytes {
            throw ComposerAttachmentError.fileTooLarge(maxMegabytes: maxMB)
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw ComposerAttachmentError.unreadableFile
        }
        guard data.count <= maxBytes else {
            throw ComposerAttachmentError.fileTooLarge(maxMegabytes: maxMB)
        }

        let contentType = values?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        let mimeType = resolvedMIME(for: contentType, pathExtension: url.pathExtension)
        let kind = resolvedKind(for: contentType, mimeType: mimeType)

        return OutgoingAttachment(
            fileName: url.lastPathComponent,
            mimeType: mimeType,
            data: data,
            kind: kind
        )
    }

    static func fromImageData(
        _ data: Data,
        fileName: String? = nil,
        maxBytes: Int = maxAttachmentBytes
    ) throws -> OutgoingAttachment {
        guard let rep = NSBitmapImageRep(data: data),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            throw ComposerAttachmentError.invalidImageData
        }
        let maxMB = max(1, maxAttachmentBytes / (1024 * 1024))
        guard pngData.count <= maxBytes else {
            throw ComposerAttachmentError.fileTooLarge(maxMegabytes: maxMB)
        }

        let name = fileName ?? "Image-\(Int(Date().timeIntervalSince1970)).png"
        return OutgoingAttachment(
            fileName: name,
            mimeType: "image/png",
            data: pngData,
            kind: .image
        )
    }

    static func load(
        fromURLs urls: [URL],
        maxBytes: Int = maxAttachmentBytes
    ) -> (attachments: [OutgoingAttachment], errors: [String]) {
        var attachments: [OutgoingAttachment] = []
        var errors: [String] = []
        for url in urls {
            do {
                attachments.append(try fromURL(url, maxBytes: maxBytes))
            } catch {
                errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (attachments, errors)
    }

    @MainActor
    static func load(fromPasteboard pasteboard: NSPasteboard = .general) -> (
        attachments: [OutgoingAttachment],
        errors: [String]
    )? {
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        if let urls, !urls.isEmpty {
            return load(fromURLs: urls)
        }

        guard pasteboard.canReadItem(withDataConformingToTypes: [UTType.image.identifier]) else {
            return nil
        }

        let rawImageData = pasteboard.data(forType: .png)
            ?? pasteboard.data(forType: .tiff)
            ?? NSImage(pasteboard: pasteboard)?.tiffRepresentation
        guard let rawImageData else { return nil }

        do {
            return ([try fromImageData(rawImageData)], [])
        } catch {
            return ([], [error.localizedDescription])
        }
    }

    @MainActor
    static func handleDrop(
        providers: [NSItemProvider],
        onLoaded: @MainActor @escaping ([OutgoingAttachment], [String]) -> Void
    ) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                loadFileProvider(provider, onLoaded: onLoaded)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                loadImageProvider(provider, onLoaded: onLoaded)
            }
        }
        return handled
    }

    @MainActor
    private static func loadFileProvider(
        _ provider: NSItemProvider,
        onLoaded: @MainActor @escaping ([OutgoingAttachment], [String]) -> Void
    ) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL? = if let data = item as? Data {
                URL(dataRepresentation: data, relativeTo: nil)
            } else if let directURL = item as? URL {
                directURL
            } else {
                nil
            }
            guard let url else { return }
            let result = load(fromURLs: [url])
            Task { @MainActor in
                onLoaded(result.attachments, result.errors)
            }
        }
    }

    @MainActor
    private static func loadImageProvider(
        _ provider: NSItemProvider,
        onLoaded: @MainActor @escaping ([OutgoingAttachment], [String]) -> Void
    ) {
        let typeID = provider.registeredTypeIdentifiers.first {
            UTType($0)?.conforms(to: .image) == true
        } ?? UTType.png.identifier
        provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, error in
            let result: (attachments: [OutgoingAttachment], errors: [String])
            if let data {
                do {
                    result = ([try fromImageData(data)], [])
                } catch {
                    result = ([], [error.localizedDescription])
                }
            } else {
                result = ([], [error?.localizedDescription ?? "Dropped image could not be read."])
            }
            Task { @MainActor in
                onLoaded(result.attachments, result.errors)
            }
        }
    }

    private static func resolvedMIME(for contentType: UTType?, pathExtension: String) -> String {
        let ext = pathExtension.lowercased()
        switch ext {
        case "m4a", "mp4a":
            return "audio/mp4"
        case "aac":
            return "audio/aac"
        case "mp3":
            return "audio/mpeg"
        case "ogg", "oga":
            return "audio/ogg"
        default:
            break
        }

        if let preferred = contentType?.preferredMIMEType?.lowercased() {
            if preferred == "audio/x-m4a" || preferred == "audio/m4a" {
                return "audio/mp4"
            }
            return preferred
        }
        return "application/octet-stream"
    }

    private static func resolvedKind(for contentType: UTType?, mimeType: String) -> MediaKind {
        if let contentType {
            if contentType.conforms(to: .image) { return .image }
            if contentType.conforms(to: .audio) { return .audio }
            if contentType.conforms(to: .movie) || contentType.conforms(to: .video) { return .video }
            if contentType.conforms(to: .pdf)
                || contentType.conforms(to: .text)
                || contentType.conforms(to: .spreadsheet)
                || contentType.conforms(to: .presentation) {
                return .document
            }
        }
        if mimeType.hasPrefix("image/") { return .image }
        if mimeType.hasPrefix("audio/") { return .audio }
        if mimeType.hasPrefix("video/") { return .video }
        if mimeType == "application/pdf" || mimeType.hasPrefix("text/") { return .document }
        return .other
    }
}
