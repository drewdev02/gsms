import Foundation
import GMProto

/// A BotGuard token minted by a web view signed in to Messages for Web.
///
/// Google asks for one by failing `SignInGaia` with `GMHTTPError.isAttestationRequired`.
/// The request carrying it must present the identity of the web view that minted it.
public struct BotGuardToken: Sendable, Equatable {
    public var snapshot: String
    public var salt: String
    public var isRetry: Bool
    public var userAgent: String
    public var secCHUA: String?
    public var secCHUAMobile: String?
    public var secCHUAPlatform: String?

    public init(
        snapshot: String,
        salt: String,
        isRetry: Bool,
        userAgent: String,
        secCHUA: String? = nil,
        secCHUAMobile: String? = nil,
        secCHUAPlatform: String? = nil
    ) {
        self.snapshot = snapshot
        self.salt = salt
        self.isRetry = isRetry
        self.userAgent = userAgent
        self.secCHUA = secCHUA
        self.secCHUAMobile = secCHUAMobile
        self.secCHUAPlatform = secCHUAPlatform
    }

    var proto: Authentication_BotGuardToken {
        var token = Authentication_BotGuardToken()
        token.snapshot = snapshot
        token.salt = Data(salt.utf8)
        token.unknownInt3 = 1
        token.isRetry = isRetry ? 1 : 0
        return token
    }

    /// Nil values remove the default Chrome hints, which WebKit does not send.
    var headerOverrides: [String: String?] {
        [
            "user-agent": userAgent,
            "sec-ch-ua": secCHUA,
            "sec-ch-ua-mobile": secCHUAMobile,
            "sec-ch-ua-platform": secCHUAPlatform,
        ]
    }
}
