import Foundation
import GSMSDomain
import WebKit

@MainActor
public protocol AttestationMinting: AnyObject {
    func mintAttestation() async throws -> AttestationToken
}

enum BotGuardMinterError: Error, LocalizedError, Equatable {
    case unsupportedStore
    case pageLoadFailed(String)
    case notSignedIn
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedStore:
            return "No web session is available."
        case .pageLoadFailed(let detail):
            return "Messages for Web did not load: \(detail)"
        case .notSignedIn:
            return "Messages for Web redirected to sign-in."
        case .scriptFailed(let detail):
            return "BotGuard script failed: \(detail)"
        }
    }
}

/// Runs Google's BotGuard script in a hidden web view that shares the signed-in session.
@MainActor
final class BotGuardMinter: NSObject, WKNavigationDelegate {
    private static let pageHost = "messages.google.com"
    private static let pageURL = URL(string: "https://messages.google.com/web/config")!

    private let webView: WKWebView
    private var loadResult: Result<Void, BotGuardMinterError>?

    init(store: WKWebsiteDataStore) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    func mint(loadTimeout: Duration = .seconds(15)) async throws -> AttestationToken {
        defer { webView.stopLoading() }
        webView.load(URLRequest(url: Self.pageURL))

        let deadline = ContinuousClock.now + loadTimeout
        while loadResult == nil {
            guard ContinuousClock.now < deadline else {
                throw BotGuardMinterError.pageLoadFailed("timed out")
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        try loadResult?.get()
        guard webView.url?.host()?.lowercased() == Self.pageHost else {
            throw BotGuardMinterError.notSignedIn
        }

        let result: Any?
        do {
            result = try await webView.callAsyncJavaScript(Self.script, contentWorld: .page)
        } catch {
            throw BotGuardMinterError.scriptFailed(error.localizedDescription)
        }
        return try Self.parse(result as? String)
    }

    static func parse(_ json: String?) throws -> AttestationToken {
        struct Output: Decodable {
            var token: String?
            var salt: String?
            var userAgent: String?
            var error: String?
        }
        guard let json, let output = try? JSONDecoder().decode(Output.self, from: Data(json.utf8)) else {
            throw BotGuardMinterError.scriptFailed("unreadable result")
        }
        if let error = output.error {
            throw BotGuardMinterError.scriptFailed(error)
        }
        guard let token = output.token, !token.isEmpty,
              let salt = output.salt, !salt.isEmpty,
              let userAgent = output.userAgent, !userAgent.isEmpty else {
            throw BotGuardMinterError.scriptFailed("empty token")
        }
        return AttestationToken(snapshot: token, salt: salt, userAgent: userAgent)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadResult = .success(())
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadResult = .failure(.pageLoadFailed(error.localizedDescription))
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        loadResult = .failure(.pageLoadFailed(error.localizedDescription))
    }

    /// Adapted from mautrix-gmessages `pkg/libgm/botguard.js` (AGPL-3.0, Copyright (C) 2026 Tulir Asokan),
    /// including the interpreter fixes proposed in mautrix/gmessages#229.
    static let script = #"""
    const mint = async () => {
        let config
        try {
            config = JSON.parse(document.body.innerText)
        } catch {
            config = await (await fetch("/web/config", { credentials: "include" })).json()
        }
        const email = config[4]?.[1]
        const requestKey = config[3]?.[0]?.find((flag) => flag[0] === "E7HgEf")?.[1]?.[2]
        if (!email || !requestKey) {
            return { error: "missing account or request key in config" }
        }
        const createResp = await fetch("https://waa-pa.googleapis.com/$rpc/google.internal.waa.v1.Waa/Create", {
            method: "POST",
            headers: {
                "Content-Type": "application/json+protobuf",
                "X-Goog-Api-Key": "AIzaSyBGb5fGAyC-pRcRU6MUHb__b_vKha71HRE",
                "X-User-Agent": "grpc-web-javascript/0.1",
            },
            body: JSON.stringify([requestKey]),
        })
        const created = await createResp.json()
        let challenge = created[0]
        if (!challenge && created[1]) {
            const shifted = Uint8Array.from(atob(created[1]), (c) => (c.charCodeAt(0) + 97) & 0xff)
            challenge = JSON.parse(new TextDecoder().decode(shifted))
        }
        const scriptURL = challenge?.[2]?.[3]
        const program = challenge?.[4]
        const globalName = challenge?.[5]
        if (!scriptURL || !program || !globalName) {
            return { error: `unexpected Waa/Create response (status ${createResp.status})` }
        }
        const src = new URL(scriptURL, "https://www.google.com").href
        const policy = globalThis.trustedTypes?.createPolicy("botguard-js-src", { createScriptURL: () => src })
        await new Promise((resolve, reject) => {
            const script = document.createElement("script")
            script.src = policy ? policy.createScriptURL(src) : src
            script.onload = resolve
            script.onerror = () => reject(new Error("failed to load BotGuard interpreter"))
            ;(document.head || document.documentElement).appendChild(script)
        })
        const snapshot = await new Promise((resolve) => {
            globalThis[globalName].a(
                program, resolve, true, undefined, () => {}, [[], []], undefined, false,
                [() => {}, () => {}, () => {}, () => {}]
            )
        })
        const salt = crypto.randomUUID().toUpperCase()
        const hash = async (value) => Array.from(
            new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value + salt))),
            (b) => b.toString(16).padStart(2, "0"),
        ).join("")
        const bindings = { selfId: await hash(email), salt: await hash("") }
        const token = await new Promise((resolve) => snapshot(resolve, [bindings]))
        if (typeof token !== "string" || !token) {
            return { error: "BotGuard returned an empty token" }
        }
        if (token === program) {
            return { error: "BotGuard interpreter did not accept the program" }
        }
        return { token, salt, userAgent: navigator.userAgent }
    }
    const timeout = new Promise((resolve) => setTimeout(() => resolve({ error: "timed out" }), 25000))
    return JSON.stringify(await Promise.race([mint().catch((err) => ({ error: String(err) })), timeout]))
    """#
}

extension WebViewSignIn: AttestationMinting {
    public func mintAttestation() async throws -> AttestationToken {
        guard let store = websiteDataStore else { throw BotGuardMinterError.unsupportedStore }
        return try await BotGuardMinter(store: store).mint()
    }
}
