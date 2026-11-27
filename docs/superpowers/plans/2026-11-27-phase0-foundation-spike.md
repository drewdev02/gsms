# Phase 0 — Foundation & Gaia Pairing Validation Spike Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stand up the `GSMS` XcodeGen/SwiftPM Clean Architecture skeleton and ship a runnable macOS Phase 0 onboarding & connection spike that signs into Google via an isolated `WKWebView`, completes Gaia emoji pairing (with QR fallback) through `LibGM`, persists credentials in Keychain, and connects to the live Google Messages event stream.

**Architecture:** `GSMSKit` enforces compiler-level boundaries (`GSMSDomain` imports only `Foundation`; `GSMSData` adapts `mweinbach/swift-gmessages` `LibGM` and isolated `WebViewSignIn`). The `GSMS` app target owns `@Observable` state (`ChatStore`) and SwiftUI onboarding/diagnostic views, backed by `FakeBackend` for deterministic unit tests and live `LibGMBackend` for manual phone verification.

**Tech Stack:** Swift 6.0, SwiftUI + AppKit (macOS 15.0+), Xcode 27, XcodeGen, SwiftLint, Swift Testing (`Testing`), `mweinbach/swift-gmessages` (`LibGM`), `WebKit` (`WKWebView` / `WKWebsiteDataStore`).

**Spec:** [`docs/superpowers/specs/2026-11-27-gsms-design.md`](../specs/2026-11-27-gsms-design.md)

## Global Constraints

- Target OS: macOS 15.0+, Swift 6 strict concurrency (`SWIFT_VERSION: "6.0"`).
- License: AGPL-3.0-or-later (`LICENSE` + `NOTICE` attributing `mautrix/gmessages`, `mweinbach/swift-gmessages`, and `cuza/Parley`).
- `GSMSDomain` MUST import only `Foundation` (never `LibGM`, `GMProto`, `WebKit`, `AppKit`, or `SwiftUI`).
- Main `GSMS` app runs unsandboxed with Hardened Runtime (`com.apple.developer.usernotifications.communication`, `com.apple.security.device.audio-input`).
- Debug and Release builds MUST remain isolated (`PRODUCT_BUNDLE_IDENTIFIER` `*.debug`, distinct URL schemes `gsms-debug` vs `gsms`, distinct `WKWebsiteDataStore` UUIDs, distinct Keychain `service` names).
- No plaintext Google cookies, auth tokens, phone numbers, or message bodies may be logged to `OSLog`.
- Generated technical artifacts (code, comments, tests, UI copy) default to English.

## Review Focus

- **Incomplete Google cookies from `WebViewSignIn`:** `LibGM`'s `HTTPClient` builds `SAPISIDHASH` only when `SAPISID` or `__Secure-1PAPISID` is present; capturing cookies early before Google finishes setting auth cookies must not trigger `startGaiaPairing()` prematurely (`Task 4`).
- **Google Sign-In user cancellation or stalled redirect:** Closing the sign-in window mid-flow or landing on a Google intermediate screen must reset `SignInFlow` cleanly to `.idle` without crashing or leaking `WKWebView` tasks (`Task 4`, `Task 5`).
- **Multi-device Gaia account selection:** Accounts with multiple Android phones must surface `deviceSelectionIndex` handling cleanly instead of failing silently (`Task 2`, `Task 5`).
- **Debug/Release credential bleed:** Running a Debug build must never read or overwrite a Release build's Keychain entry or `WKWebsiteDataStore` cookies (`Task 1`, `Task 2`, `Task 4`).
- **Secret/PII leakage in connection error logs:** Any `GMHTTPError` or `ErrorResponse` forwarded to `OSLog` or UI diagnostics must pass through `Redaction` so cookie values or tokens never appear in logs (`Task 2`, `Task 3`).

---

### Task 1: Project Scaffolding, Licensing & XcodeGen Manifest (`GSMS-101`)

**Files:**
- Create: `LICENSE`
- Create: `NOTICE`
- Create: `.gitignore`
- Create: `.swiftlint.yml`
- Create: `.swift-format`
- Create: `project.yml`
- Create: `GSMS/GSMS.entitlements`
- Create: `GSMS/App/GSMSApp.swift`
- Create: `GSMS/Assets.xcassets/Contents.json`
- Create: `GSMS/Assets.xcassets/AccentColor.colorset/Contents.json`
- Create: `GSMS/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create: `GSMS/Assets.xcassets/AppIconDebug.appiconset/Contents.json`
- Create: `GSMSTests/GSMSTests.swift`

**Interfaces:**
- Produces: Buildable `GSMS.xcodeproj` with schemes `GSMS` (targets `GSMS`, `GSMSTests`) and Debug/Release isolation (`com.gsms.mac.debug` vs `com.gsms.mac`, `gsms-debug` vs `gsms`).

- [ ] **Step 1: Add AGPL-3.0 `LICENSE`, `NOTICE`, `.gitignore`, `.swiftlint.yml`, and `.swift-format`**

Create root `LICENSE` (standard GNU AGPLv3 text) and `NOTICE` attributing upstream `mautrix/gmessages`, `mweinbach/swift-gmessages` (AGPL-3.0+), and architectural inspiration from `cuza/Parley` (MIT). Configure `.gitignore` for `.build/`, `*.xcodeproj/`, `DerivedData/`, `.DS_Store`. Configure `.swift-format` (4-space indentation, `lineLength: 120`) and `.swiftlint.yml` compatible with `swift-format` layout.

- [ ] **Step 2: Create `project.yml`, entitlements, minimal `GSMSApp.swift`, and placeholder `GSMSTests.swift`**

Write `project.yml` defining:
- `deploymentTarget.macOS: "15.0"`, `SWIFT_VERSION: "6.0"`, `ENABLE_HARDENED_RUNTIME: YES`
- Target `GSMS` (`type: application`, `platform: macOS`) with `Debug` (`PRODUCT_BUNDLE_IDENTIFIER: com.gsms.mac.debug`, `GSMS_URL_SCHEME: gsms-debug`, `GSMS_DISPLAY_NAME: GSMS Debug`, `AppIconDebug`) and `Release` (`PRODUCT_BUNDLE_IDENTIFIER: com.gsms.mac`, `GSMS_URL_SCHEME: gsms`, `GSMS_DISPLAY_NAME: GSMS`, `AppIcon`)
- Target `GSMSTests` (`type: bundle.unit-test`, `platform: macOS`)
- `GSMS/GSMS.entitlements` with `com.apple.developer.usernotifications.communication` and `com.apple.security.device.audio-input` (`false` sandbox).
*(Keep `GSMSKit` package reference out of `project.yml` until Task 2 creates `GSMSKit/Package.swift` so this task builds independently.)*

- [ ] **Step 3: Write initial smoke test in `GSMSTests/GSMSTests.swift`**

```swift
import Testing

struct SmokeTests {
    @Test func bundleIsolationConfigExists() {
        #expect(Bool(true))
    }
}
```

- [ ] **Step 4: Generate project, lint, and run initial build & test**

Run: `xcodegen generate && swiftlint && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`
Expected: `TEST SUCCEEDED` with 0 SwiftLint errors.

- [ ] **Step 5: Commit**

```bash
git add LICENSE NOTICE .gitignore .swiftlint.yml .swift-format project.yml GSMS GSMSTests
git commit -m "chore: scaffold XcodeGen project, AGPLv3 licensing, and lint config"
```

---

### Task 2: `GSMSKit` Local SwiftPM Package — `GSMSDomain` Contracts & Architecture Guard (`GSMS-102`)

**Files:**
- Create: `GSMSKit/Package.swift`
- Create: `GSMSKit/Sources/GSMSDomain/IDs.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Pairing.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Session.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Conversation.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Message.swift`
- Create: `GSMSKit/Sources/GSMSDomain/ChatEvent.swift`
- Create: `GSMSKit/Sources/GSMSDomain/MessagesBackend.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Redaction.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/DomainBoundaryTests.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/RedactionTests.swift`
- Modify: `project.yml` (wire local package `GSMSKit` and products `GSMSDomain`, `GSMSData` into `GSMS`)

**Interfaces:**
- Produces in `GSMSDomain`:
  - `ConversationID`, `MessageID`, `ParticipantID` (`RawRepresentable`, `Hashable`, `Sendable`, `Codable`)
  - `SessionCookie` (`name`, `value`, `domain`, `path`, `isSecure`, `expiresAt`)
  - `PairingPhase`: `.idle`, `.awaitingSignIn`, `.awaitingEmojiConfirmation(emoji: String, deviceIndex: Int)`, `.awaitingQRScan(url: String)`, `.paired(phoneID: String)`, `.failed(String)`
  - `ConnectionHealth`: `.disconnected`, `.connecting`, `.connected(sessionID: String)`, `.phoneUnreachable`, `.reconnecting`, `.sessionExpired`
  - `ChatEvent`: `.pairing(PairingPhase)`, `.health(ConnectionHealth)`, `.conversation(Conversation)`, `.message(Message, isOld: Bool)`
  - `protocol PairingBackend: Sendable`: `func startGaiaPairing(cookies: [SessionCookie], deviceIndex: Int?) async throws -> String`, `func finishGaiaPairing() async throws -> String`, `func cancelGaiaPairing() async throws`, `func startQRPairing() async throws -> String`, `func unpair() async throws`
  - `protocol ConnectionBackend: Sendable`: `var events: AsyncStream<ChatEvent> { get }`, `var isPaired: Bool { get async }`, `func connect() async throws`, `func disconnect() async`, `func reconnect() async throws`
  - `typealias MessagesBackend = ConnectionBackend & PairingBackend` (expanded in Phase 1 with Timeline/Messaging/Conversation protocols)
  - `enum Redaction`: `static func scrub(_ text: String) -> String` (masks cookies, `SAPISIDHASH`, Bearer tokens, and E.164 phone numbers)

- [ ] **Step 1: Write failing tests in `GSMSKitTests/DomainBoundaryTests.swift` and `RedactionTests.swift`**

```swift
import Foundation
import Testing
@testable import GSMSDomain

struct RedactionTests {
    @Test func scrubsCookiesAndPhoneNumbers() {
        let raw = "SAPISID=secret123; __Secure-1PAPISID=tok999 from +15551234567"
        let clean = Redaction.scrub(raw)
        #expect(!clean.contains("secret123"))
        #expect(!clean.contains("tok999"))
        #expect(!clean.contains("15551234567"))
    }
}

struct DomainBoundaryTests {
    @Test func domainSourceImportsOnlyFoundation() throws {
        let domainDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GSMSDomain")
        let files = try FileManager.default.contentsOfDirectory(at: domainDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        let forbidden = ["LibGM", "GMProto", "GMCrypto", "WebKit", "AppKit", "SwiftUI"]
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for mod in forbidden {
                #expect(!source.contains("import \(mod)"), "Forbidden import \(mod) in \(file.lastPathComponent)")
            }
        }
    }
}
```

- [ ] **Step 2: Create `GSMSKit/Package.swift` (depending on `mweinbach/swift-gmessages` `from: "0.1.0"`) and verify tests fail**

Run: `swift test --package-path GSMSKit`
Expected: FAIL because `GSMSDomain` symbols do not exist yet.

- [ ] **Step 3: Implement `GSMSDomain` models, backend protocols, and `Redaction.scrub(_:)`**

Keep every file in `GSMSDomain` strictly `import Foundation` only.

- [ ] **Step 4: Wire `GSMSKit` in `project.yml`, regenerate project, and run `GSMSKit` tests**

Run: `xcodegen generate && swift test --package-path GSMSKit`
Expected: PASS for `RedactionTests` and `DomainBoundaryTests`.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit project.yml
git commit -m "feat(domain): add GSMSKit domain contracts, redaction helper, and boundary tests"
```

---

### Task 3: `GSMSData` — `LibGMBackend` Adapter & Mappers (`GSMS-102`, `GSMS-202`, `GSMS-203`, `GSMS-204`)

**Files:**
- Create: `GSMSKit/Sources/GSMSData/LibGM/LibGMBackend.swift`
- Create: `GSMSKit/Sources/GSMSData/LibGM/LibGMEventMapper.swift`
- Create: `GSMSKit/Sources/GSMSData/LibGM/CookieFilter.swift`
- Create: `GSMSKit/Sources/GSMSData/Session/KeychainConfig.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/CookieFilterTests.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/LibGMEventMapperTests.swift`

**Interfaces:**
- Consumes: `GSMSDomain` protocols, `LibGM` (`GMClient`, `KeychainAuthDataStore`, `GMEvent`, `PairingSession`).
- Produces in `GSMSData`:
  - `public enum KeychainConfig`: `static func serviceIdentifier(bundleIdentifier: String?) -> String` (isolates Debug vs Release)
  - `public enum CookieFilter`: `static func extractGoogleAuthCookies(from cookies: [SessionCookie]) -> [String: String]`, `static func hasMinimumGaiaCookies(_ cookies: [String: String]) -> Bool` (requires `SAPISID` or `__Secure-1PAPISID`, plus `SID` or `__Secure-1PSID`)
  - `public actor LibGMBackend: MessagesBackend`: wraps `GMClient` + `KeychainAuthDataStore`, holds active `PairingSession?`, emits mapped `ChatEvent`s over `AsyncStream<ChatEvent>`, persists `AuthData` on `.pairSuccessful` and `.authTokenRefreshed`, and clears Keychain on `unpair()`.

- [ ] **Step 1: Write failing tests for `CookieFilter` and `LibGMEventMapper`**

```swift
import Testing
@testable import GSMSData
import GSMSDomain

struct CookieFilterTests {
    @Test func requiresSapisidOr1PapisidAndGoogleDomain() {
        let incomplete = [SessionCookie(name: "SID", value: "abc", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil)]
        #expect(!CookieFilter.hasMinimumGaiaCookies(CookieFilter.extractGoogleAuthCookies(from: incomplete)))

        let valid = incomplete + [SessionCookie(name: "__Secure-1PAPISID", value: "xyz", domain: ".google.com", path: "/", isSecure: true, expiresAt: nil)]
        #expect(CookieFilter.hasMinimumGaiaCookies(CookieFilter.extractGoogleAuthCookies(from: valid)))
    }
}
```

And test `LibGMEventMapper` mapping `.gaiaPairingEmoji`, `.qrCode`, `.phoneNotResponding`, `.phoneRespondingAgain`, `.listenTemporaryError`, `.listenRecovered`, `.gaiaLoggedOut` to `ChatEvent`.

- [ ] **Step 2: Run `swift test --package-path GSMSKit` to confirm failure**

Run: `swift test --package-path GSMSKit --filter CookieFilterTests`
Expected: FAIL (`CookieFilter` undefined).

- [ ] **Step 3: Implement `CookieFilter`, `KeychainConfig`, `LibGMEventMapper`, and `LibGMBackend`**

Ensure `LibGMBackend` saves `AuthData` via `try await client.saveAuthData(to: store)` immediately after `finishGaiaPairing(session:)` and on `.pairSuccessful` / `.authTokenRefreshed`, and scrubs any `GMHTTPError` description with `Redaction.scrub(_:)` before logging via `OSLog`.

- [ ] **Step 4: Run `GSMSKit` tests to verify pass**

Run: `swift test --package-path GSMSKit`
Expected: All tests in `GSMSKitTests` PASS.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit
git commit -m "feat(data): implement LibGMBackend adapter, cookie filter, and event mapper"
```

---

### Task 4: Isolated `WebViewSignIn` & `SignInFlow` (`GSMS-201`)

**Files:**
- Create: `GSMSKit/Sources/GSMSData/Session/WebViewSignIn.swift`
- Create: `GSMS/Features/SignInPairing/SignInFlow.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/WebViewSignInTests.swift`
- Create: `GSMSTests/Features/SignInFlowTests.swift`

**Interfaces:**
- Consumes: `GSMSDomain.SessionCookie`, `GSMSData.CookieFilter`
- Produces:
  - `@MainActor public protocol SignInWebData: AnyObject` (`func cookies() async -> [HTTPCookie]`, `func removeAll() async`)
  - `@MainActor public protocol SignInBrowser: AnyObject` (`var presented: Bool { get }`, `func start() async throws`, `func close()`, `func captureGoogleCookies() async throws -> [SessionCookie]`, `func forget() async`)
  - `@MainActor @Observable public final class WebViewSignIn: NSObject, SignInBrowser, WKNavigationDelegate` using distinct Debug vs Release `WKWebsiteDataStore(forIdentifier: UUID)` and WebKit's native User-Agent (no UA spoofing during Google Sign-In)
  - `@MainActor @Observable final class SignInFlow` handling `.idle`, `.opening`, `.waitingForAuth`, `.pairingEmoji(String)`, `.qrCode(String)`, `.connected`, and clean cancellation/manual fallback ("I've signed in").

- [ ] **Step 1: Write failing tests for `SignInFlow` state transitions using mock `SignInBrowser` + `FakeBackend`**

Test:
1. `startGoogleSignIn()` sets phase `.opening` -> `.waitingForAuth`, captures valid cookies -> triggers `startGaiaPairing`, moves to `.pairingEmoji`.
2. `cancel()` during sign-in closes browser and resets phase to `.idle`.
3. Incomplete cookies throw `SignInError.notAuthenticated` and keep polling / allow manual `confirmSignIn()`.
4. `signOut()` calls `backend.unpair()` and `browser.forget()`.

- [ ] **Step 2: Run tests to verify failure**

Run: `xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`
Expected: FAIL (`SignInFlow` undefined).

- [ ] **Step 3: Implement `WebViewSignIn` in `GSMSData` and `SignInFlow` in `GSMS/Features/SignInPairing/`**

Load `https://messages.google.com/web/authentication` (or Google Accounts login flow redirecting to `messages.google.com`), poll/observe navigation finishes via `WKNavigationDelegate` (`didFinish`) and extract `HTTPCookie`s matching `CookieFilter.hasMinimumGaiaCookies`.

- [ ] **Step 4: Run `GSMSKit` and `GSMSTests` to verify pass**

Run: `swift test --package-path GSMSKit && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit GSMS GSMSTests
git commit -m "feat(auth): add isolated WebViewSignIn cookie extractor and SignInFlow"
```

---

### Task 5: `FakeBackend`, `ChatStore` Core & Phase 0 Spike Onboarding UI (`GSMS-103`, `GSMS-202`, `GSMS-203`, `GSMS-204`)

**Files:**
- Create: `GSMS/Fake/FakeBackend.swift`
- Create: `GSMS/Store/ChatStore.swift`
- Create: `GSMS/Features/SignInPairing/SignInPairingView.swift`
- Create: `GSMS/Features/SignInPairing/QRCodeImage.swift`
- Create: `GSMS/Features/SignInPairing/ConnectedSpikeView.swift`
- Modify: `GSMS/App/GSMSApp.swift`
- Create: `GSMSTests/Store/ChatStoreSpikeTests.swift`

**Interfaces:**
- Consumes: `GSMSDomain.MessagesBackend`, `GSMSData.LibGMBackend`, `GSMSData.WebViewSignIn`, `SignInFlow`
- Produces:
  - `@MainActor @Observable final class ChatStore`: routes `ChatEvent` stream, owns `pairingPhase`, `connectionHealth`, `conversations` preview list, `signOut()`.
  - `SignInPairingView`: native macOS welcome screen with:
    1. Primary **"Sign in with Google"** button -> embedded `WebViewSignIn` sheet -> native **Emoji Verification** prompt (`gaiaPairingEmoji`) + device index switcher when multiple phones exist.
    2. Secondary **"Use QR Code instead"** -> native `CoreImage` QR renderer (`QRCodeImage`).
  - `ConnectedSpikeView`: displays live connection status banner (`phoneNotResponding`, `reconnecting`, `connected`), live-synced conversation count/titles proving the tunnel works end-to-end, and **"Sign Out & Unpair"** action.
  - Launch argument `-uiTestingDemo` switches `GSMSApp` to `FakeBackend` for offline testing.

- [ ] **Step 1: Write failing tests in `GSMSTests/Store/ChatStoreSpikeTests.swift`**

Test `ChatStore` against `FakeBackend`:
1. Launching with unpaired backend stays on onboarding (`pairingPhase == .idle`).
2. Completing Gaia pairing transitions to `.paired`, triggers `connect()`, and updates `connectionHealth` to `.connected` + populates incoming `.conversation` events.
3. Receiving `.health(.phoneUnreachable)` updates banner state; `.health(.connected)` clears it.
4. `signOut()` resets `conversations`, clears state, and returns to `.idle`.

- [ ] **Step 2: Run test to verify failure**

Run: `xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`
Expected: FAIL (`ChatStore` undefined).

- [ ] **Step 3: Implement `FakeBackend`, `ChatStore`, `QRCodeImage`, `SignInPairingView`, `ConnectedSpikeView`, and wire `GSMSApp.swift`**

Add `project.yml` regeneration if new folders need XcodeGen sync (`xcodegen generate`).

- [ ] **Step 4: Run full lint + `GSMSKit` tests + `GSMSTests`**

Run: `xcodegen generate && swiftlint && swift test --package-path GSMSKit && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`
Expected: All unit & boundary tests PASS, build succeeds cleanly.

- [ ] **Step 5: Manual Live Spike Verification (User + Android Phone)**

Run `GSMS` Debug scheme in Xcode, click **Sign in with Google**, authenticate in the isolated window, confirm the emoji on your Android phone's Google Messages prompt, verify `ConnectedSpikeView` reports live conversations synced and survives an app restart using Keychain credentials without re-login.

- [ ] **Step 6: Commit**

```bash
git add GSMS GSMSTests project.yml
git commit -m "feat(spike): complete Phase 0 Gaia pairing UI, FakeBackend, and live connection check"
```

---

## Next Planned Implementation Documents (After Phase 0 Spike Passes)

1. **Plan 2 — Phase 1 MVP Messaging Core:** `LaunchSnapshotStore`, Conversation Sidebar (`E3`), Native Timeline & Composer (`E3`), Dual-SIM & macOS Contacts (`GSMS-304`), Basic Notifications (`GSMS-501`) & Hide-on-Close Dock Lifecycle (`GSMS-504`).
2. **Plan 3 — Phase 2 Rich Media, OTP & Power UX:** Encrypted Media & Quick Look (`E4`), Inline Reply & Smart 2FA/OTP Auto-Copy (`GSMS-502`, `GSMS-503`), `⌘K` Quick Switcher, Menu Bar Popover + Global Hotkey & Settings (`E6`).
3. **Plan 4 — Phase 3 Ecosystem & Release:** `AppIntents`/Spotlight/Focus, `GSMSShare`, Archive Export, Sparkle, `XCUITest`, Privacy/A11y Audit & Notarized DMG CI (`E7`, `E8`).
