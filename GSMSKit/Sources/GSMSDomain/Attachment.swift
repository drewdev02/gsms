import Foundation

public enum MediaKind: String, Hashable, Sendable, Codable {
    case image
    case video
    case audio
    case document
    case other
}

public enum MediaLoadSource: Hashable, Sendable, Codable {
    case inline(Data)
    case remote(mediaID: String, decryptionKey: Data, needsFullSizeRequest: Bool)
    case unavailable
}

public struct Attachment: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let actionMessageID: String?
    public let kind: MediaKind
    public let fileName: String
    public let mimeType: String
    public let byteSize: Int64?
    public let width: Int?
    public let height: Int?
    public let source: MediaLoadSource
    public let thumbnailSource: MediaLoadSource?

    public init(
        id: String,
        actionMessageID: String? = nil,
        kind: MediaKind,
        fileName: String,
        mimeType: String,
        byteSize: Int64? = nil,
        width: Int? = nil,
        height: Int? = nil,
        source: MediaLoadSource,
        thumbnailSource: MediaLoadSource? = nil
    ) {
        self.id = id
        self.actionMessageID = actionMessageID
        self.kind = kind
        self.fileName = fileName
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.source = source
        self.thumbnailSource = thumbnailSource
    }

    public var preferredExtension: String {
        let fromName = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        if !fromName.isEmpty {
            return fromName
        }
        return Self.extensionByMIME[mimeType.lowercased()] ?? "bin"
    }

    private static let extensionByMIME: [String: String] = [
        "image/jpeg": "jpg",
        "image/jpg": "jpg",
        "image/png": "png",
        "image/gif": "gif",
        "image/webp": "webp",
        "video/mp4": "mp4",
        "video/quicktime": "mov",
        "video/3gpp": "3gpp",
        "video/webm": "webm",
        "audio/mp4": "m4a",
        "audio/m4a": "m4a",
        "audio/aac": "aac",
        "audio/mpeg": "mp3",
        "audio/mp3": "mp3",
        "audio/ogg": "ogg",
        "audio/amr": "amr",
        "application/pdf": "pdf",
        "text/plain": "txt",
        "text/vcard": "vcf",
    ]
}

public struct OutgoingAttachment: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let fileName: String
    public let mimeType: String
    public let data: Data
    public let kind: MediaKind

    public init(
        id: UUID = UUID(),
        fileName: String,
        mimeType: String,
        data: Data,
        kind: MediaKind
    ) {
        self.id = id
        self.fileName = fileName
        self.mimeType = mimeType
        self.data = data
        self.kind = kind
    }
}
