import AppKit
import Foundation
import GSMSDomain
import Observation
import OSLog
import WebKit

private let signInLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.gsms.mac",
    category: "signin"
)

public enum SignInBrowserError: Error, LocalizedError, Equatable, Sendable {
    case notPresented
    case notAuthenticated

    public var errorDescription: String? {
        switch self {
        case .notPresented:
            return "Sign-in window is not open."
        case .notAuthenticated:
            return "Google sign-in has not completed yet."
        }
    }
}

@MainActor
public protocol SignInWebData: AnyObject {
    func cookies() async -> [HTTPCookie]
    func removeAll() async
}

extension WKWebsiteDataStore: SignInWebData {
    public func cookies() async -> [HTTPCookie] {
        await httpCookieStore.allCookies()
    }

    public func removeAll() async {
        await removeData(ofTypes: Self.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

extension SessionCookie {
    public init(_ cookie: HTTPCookie) {
        self.init(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
            isSecure: cookie.isSecure,
            expiresAt: cookie.expiresDate
        )
    }
}

@MainActor
public protocol SessionRenewing: AnyObject {
    func renewGoogleCookies(timeout: Duration) async throws -> [SessionCookie]
}

extension SessionRenewing {
    public func renewGoogleCookies() async throws -> [SessionCookie] {
        try await renewGoogleCookies(timeout: .seconds(10))
    }
}

@MainActor
public protocol SignInBrowser: AnyObject {
    var presented: Bool { get }
    func start() async throws
    func close()
    func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie]
    func forget() async
}

@MainActor
@Observable
public final class WebViewSignIn: NSObject, SignInBrowser, SessionRenewing, WKNavigationDelegate, WKUIDelegate {
    #if DEBUG
    public static let storeID = UUID(uuidString: "7B2E41C0-1A2F-4D88-9F02-E5A3C6018D11")!
    #else
    public static let storeID = UUID(uuidString: "7B2E41C0-1A2F-4D88-9F02-E5A3C6018D10")!
    #endif

    nonisolated static let startURL = URL(
        string: "https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fmessages.google.com%2Fweb%2Fconfig"
    )!

    private static let allowInView =
        WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.download.rawValue + 1) ?? .allow

    public private(set) var presented = false
    public private(set) var handingOff = false
    public private(set) var webView: WKWebView?

    @ObservationIgnored private let data: any SignInWebData
    @ObservationIgnored private var activeRenewalID: UUID?

    public init(data: any SignInWebData = WKWebsiteDataStore(forIdentifier: WebViewSignIn.storeID)) {
        self.data = data
    }

    public func start() async throws {
        activeRenewalID = nil
        close()
        signInLog.notice("In-app Google sign-in started")
        startHiddenWebViewIfSupported()
        presented = true
    }

    public func renewGoogleCookies(timeout: Duration) async throws -> [SessionCookie] {
        try await renewGoogleCookies(timeout: timeout, pollInterval: .milliseconds(200))
    }

    func renewGoogleCookies(
        timeout: Duration,
        pollInterval: Duration = .milliseconds(200)
    ) async throws -> [SessionCookie] {
        let renewalID = UUID()
        activeRenewalID = renewalID
        if !presented {
            close()
            startHiddenWebViewIfSupported()
        }
        defer {
            if activeRenewalID == renewalID {
                activeRenewalID = nil
                if !presented {
                    close()
                }
            }
        }
        signInLog.notice("Starting silent Google cookie renewal")

        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let renewed = try? await readAuthenticatedCookies(requireHandOff: true) {
                signInLog.notice("Silent Google cookie renewal succeeded")
                return renewed
            }
            try await Task.sleep(for: pollInterval)
        }
        signInLog.notice("Silent Google cookie renewal timed out; interactive login needed")
        throw SignInBrowserError.notAuthenticated
    }

    var websiteDataStore: WKWebsiteDataStore? { data as? WKWebsiteDataStore }

    private func startHiddenWebViewIfSupported() {
        guard let store = websiteDataStore else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.load(URLRequest(url: Self.startURL))
        webView = web
    }

    public func close() {
        webView?.stopLoading()
        webView = nil
        presented = false
        handingOff = false
    }

    public func forget() async {
        close()
        await data.removeAll()
    }

    public func handleCommittedHost(_ host: String) {
        let lower = host.lowercased()
        if lower == "messages.google.com" {
            handingOff = true
            webView?.stopLoading()
        } else if lower.hasPrefix("accounts.google.") || lower == "accounts.youtube.com" {
            handingOff = false
        }
    }

    public func captureGoogleCookies(bypassHandOffCheck: Bool) async throws -> [SessionCookie] {
        guard presented else { throw SignInBrowserError.notPresented }
        return try await readAuthenticatedCookies(requireHandOff: !bypassHandOffCheck)
    }

    private func readAuthenticatedCookies(requireHandOff: Bool) async throws -> [SessionCookie] {
        let rawCookies = await data.cookies().map(SessionCookie.init)
        let allowed = CookieFilter.filterAllowedCookies(rawCookies)
        let extracted = CookieFilter.extractGoogleAuthCookies(from: allowed)
        guard !requireHandOff || handingOff, CookieFilter.hasMinimumGaiaCookies(extracted) else {
            throw SignInBrowserError.notAuthenticated
        }
        return allowed
    }

    nonisolated public static func isGoogleSignInHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower.hasPrefix("accounts.google.")
            || ["accounts.youtube.com", "messages.google.com"].contains(lower)
    }

    nonisolated public static func staysInView(_ url: URL, linkClick: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "about" { return true }
        guard scheme == "https" else { return false }
        return isGoogleSignInHost(url.host() ?? "") || !linkClick
    }

    nonisolated public static func opensInBrowser(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.targetFrame?.isMainFrame != false {
            guard Self.staysInView(url, linkClick: action.navigationType == .linkActivated) else {
                if Self.opensInBrowser(url) {
                    NSWorkspace.shared.open(url)
                }
                return .cancel
            }
        }
        return Self.allowInView
    }

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let host = webView.url?.host() else { return }
        signInLog.notice("In-app sign-in committed host: \(host.lowercased(), privacy: .public)")
        handleCommittedHost(host)
    }

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url {
            if Self.staysInView(url, linkClick: true) {
                webView.load(URLRequest(url: url))
            } else if Self.opensInBrowser(url) {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }
}
