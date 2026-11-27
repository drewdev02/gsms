import Foundation

public struct SessionCookie: Hashable, Sendable, Codable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String
    public let isSecure: Bool
    public let expiresAt: Date?

    public init(
        name: String,
        value: String,
        domain: String,
        path: String,
        isSecure: Bool,
        expiresAt: Date?
    ) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.isSecure = isSecure
        self.expiresAt = expiresAt
    }
}
