# GSMS — Native macOS Client for Google Messages (Design Specification)

**Date:** 2026-11-27  
**Status:** Proposed (Pending User Approval)  
**Target Platform:** macOS 15.0+ (Swift 6, Xcode 27+)  
**License:** AGPL-3.0-or-later (required by `mweinbach/swift-gmessages` / `LibGM`)

---

## 1. Intent & Why

Android users on macOS lack an authentic, fast, system-integrated desktop client for Google Messages (SMS/MMS/RCS). Existing options fall short:

- **Browser PWAs (Safari "Add to Dock", Chrome apps):** Closing the window ends or hides the session unreliably, App Nap disrupts background syncing, notifications lack inline reply and OTP detection, and there is no Dock/Menu Bar/keyboard craft.
- **Commercial Web Wrappers (e.g., Texty):** Rely on embedded web views (`WKWebView`) and paywall native macOS conveniences like inline notification replies, Dock unread badges, and OTP auto-copy.
- **Existing `LibGM` Starter Clients (e.g., `SwiftGMessages`):** Prove the protocol works in Swift, but currently expose legacy QR pairing (deprecated by Google for new clients) and lack mature macOS ergonomics, decoupled Clean Architecture, and a stubbed test harness.

**GSMS** applies the architectural rigor and native macOS craftsmanship of [`cuza/Parley`](https://github.com/cuza/Parley) (for Google Chat) to Google Messages using [`mweinbach/swift-gmessages`](https://github.com/mweinbach/swift-gmessages) (`LibGM`) as its protocol engine.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **True Native UI:** Built with SwiftUI and AppKit; `WKWebView` is used *exclusively* inside an isolated sign-in window to obtain Google authentication cookies, never to render conversations.
- **Modern Pairing First:** Support Gaia (Google Account + Emoji verification) pairing as the primary onboarding flow, with legacy QR pairing retained as a fallback.
- **macOS-First Ergonomics:** Native `UNUserNotificationCenter` banners with inline Quick Reply, automatic 2FA/OTP detection and clipboard copy, Dock unread badge & contextual menu, Menu Bar popover with global shortcut, `⌘K` conversation switcher, `⌘1`–`⌘9`, `⌘F`, multi-window/tab support, Share Extension, and Shortcuts/Spotlight integration.
- **Offline-Resilient & Testable:** Local launch cache for instant startup and clean `Domain` / `Data` separation with a `FakeBackend` enabling deterministic unit and UI tests with zero network calls.

### Non-Goals (v1)
- Mac App Store distribution (incompatible with AGPL-3.0-or-later `LibGM`; distribution targets signed/notarized Developer ID DMG + Sparkle updates, matching `Parley`).
- iOS, iPadOS, or visionOS targets (macOS-only focus in v1; `GSMSKit` stays portable).
- Multi-account simultaneous logins in v1 (single active Google Messages pairing per profile; Debug/Release builds remain isolated).
- Replacing Android phone connectivity (Google Messages Web protocol still bridges through the paired phone).

### Anti-Goals
- Rendering `messages.google.com` as the main UI inside a `WKWebView` wrapper.
- Uploading SMS/RCS content or credentials to any third-party relay or analytics service.
- Logging PII, phone numbers, message bodies, or Google cookies in plain text to `OSLog` or disk logs.

---

## 3. Technical Constraints & Licensing

- **Toolchain:** Xcode 27+, Swift 6 strict concurrency, `XcodeGen` (`project.yml`), `SwiftLint`, `xcrun swift-format`.
- **Deployment Target:** macOS 15.0+ (guarding macOS 26/27 enhancements such as notification `appEntityIdentifiers` with availability checks).
- **Primary Dependencies (SwiftPM):**
  - `mweinbach/swift-gmessages` (`LibGM`, `GMProto`, `GMCrypto`) — **AGPL-3.0-or-later**.
  - `sparkle-project/Sparkle` — MIT (for GitHub Releases DMG auto-updates; disabled in Debug builds).
- **Licensing Constraint:** Because `LibGM` is AGPL-3.0-or-later (derived from `mautrix/gmessages`), GSMS source code must be distributed under AGPL-3.0-or-later with `LICENSE` and `NOTICE` preserving upstream attributions.
- **Sandbox & Entitlements (Builder Call, matching `Parley`):** The main `GSMS` app runs **unsandboxed** with Hardened Runtime (requiring only `com.apple.developer.usernotifications.communication` and `com.apple.security.device.audio-input` entitlements). This allows direct `Sparkle` updates without XPC workarounds, global hotkey registration via Carbon `RegisterEventHotKey` without TCC prompts, and `GSMSShare` handoff via a named `NSPasteboard` + `gsms://share` URL scheme (like `ParleyShare/ShareHandOff.swift`) without App Group provisioning profiles—keeping unsigned local builds and secret-free CI working cleanly.
- **Debug vs Release Isolation:** Separate `PRODUCT_BUNDLE_IDENTIFIER` (`*.debug`), `CFBundleURLSchemes` (`gsms-debug` vs `gsms`), `WKWebsiteDataStore(forIdentifier:)` UUIDs, named pasteboard prefixes, and Keychain service identifiers so development builds never disrupt a daily-driver install.

---

## 4. Chosen Approach & Alternatives Considered

### Chosen: Pure Native SwiftUI + AppKit with `LibGM` + Parley-Style `SignInFlow`
1. **Protocol Engine (`LibGM`):** Reuses battle-tested Swift Protobuf + E2EE (`GMCrypto`) + long-poll transport (`GMClient`) instead of reimplementing Google's private protocol.
2. **Gaia Auth Bridge (`WebViewSignIn` -> `LibGM`):** Opens an isolated `WKWebView` pointed at Google login with its own `WKWebsiteDataStore`, extracts required Google cookies (`SAPISID`, `__Secure-1PSID`, `__Secure-1PAPISID`, and related Google auth cookies), feeds them to `GMClient.authData.setCookies(...)`, runs `startGaiaPairing()` to display the confirmation emoji natively, and closes the WebView immediately after pairing. Also supports silent background cookie renewal (`SessionRenewing`) via the persisted `WKWebsiteDataStore`.
3. **Parley Clean Architecture:** Compiler-enforced separation between domain contracts (`GSMSDomain`), protocol adapter (`GSMSData`), `@Observable` state (`Store`), feature UI (`Features`), and system integration (`App` / `Intents`).

### Rejected Alternatives
- **Rich `WKWebView` Wrapper around `messages.google.com`:** Avoids AGPL-3.0 and protocol drift, but leaves message list, composer, and theming bound to Google's web DOM/CSS rather than authentic macOS SwiftUI/AppKit controls.
- **From-Scratch Protobuf Client:** Avoids AGPL-3.0, but duplicates months of protocol reverse-engineering and E2EE maintenance already solved by `swift-gmessages`.

---

## 5. Architecture & Module Design

```text
GSMS/
├── project.yml                  # XcodeGen manifest (GSMS + GSMSShare + GSMSTests + GSMSUITests)
├── GSMSKit/                     # Local SwiftPM package enforcing Domain/Data boundary
│   ├── Sources/GSMSDomain/      # Foundation-only models, errors, backend protocols, ChatEvent
│   ├── Sources/GSMSData/        # LibGM adapter, WebViewSignIn, Keychain vault, LaunchCache, Contacts
│   └── Tests/GSMSKitTests/
├── GSMS/                        # Main macOS Application Target
│   ├── App/                     # GSMSApp, AppDelegate, Commands, SystemNotifier, Updates
│   ├── Store/                   # @Observable ChatStore + Conversations/Timeline/Drafts/Connection models
│   ├── Shared/                  # Reusable SwiftUI/AppKit views, avatars, bubbles, formatting
│   ├── Features/                # SignInPairing, Sidebar, Timeline, Composer, Search, Info, OTP, MenuBar, Settings
│   ├── Intents/                 # AppIntents (Shortcuts, Spotlight, FocusFilter)
│   └── Fake/                    # FakeBackend + DemoData + TestHooks
├── GSMSShare/                   # macOS Share Extension -> gsms://share hand-off
├── GSMSTests/                   # Swift Testing unit & architecture boundary tests
└── GSMSUITests/                 # Deterministic XCUITest suite driven by FakeBackend launch flags
```

### Key Layer Responsibilities & Boundaries

1. **`GSMSDomain` (Foundation only — zero `LibGM`, `WebKit`, or `AppKit` imports):**
   - Models: `Conversation` (using `GMStableConversationIdentity`-compatible durable IDs), `Message`, `MessageStatus`, `Participant`, `Attachment`, `Reaction`, `Draft`, `SIMInfo`, `PairingPhase`, `ConnectionHealth`, `ChatNotification`, `OTPDetection`.
   - Protocols: `ConnectionBackend`, `PairingBackend`, `TimelineBackend`, `MessagingBackend`, `ConversationBackend`, `ContactsBackend`, `MediaBackend` composed into `typealias MessagesBackend`.
   - Event stream: `AsyncStream<ChatEvent>` decoupling `LibGM`'s `GMEvent` callbacks from SwiftUI state.

2. **`GSMSData` (`GSMSDomain` + `LibGM` + `WebKit` + `Contacts`):**
   - `LibGMBackend`: Actor wrapping `GMClient`, mapping `Conversations_Conversation`, `Conversations_Message`, `Events_TypingData`, `Settings_Settings`, and connection lifecycle events (`phoneNotResponding`, `phoneRespondingAgain`, `listenTemporaryError`, `listenRecovered`, `gaiaLoggedOut`) into `GSMSDomain` types.
   - `WebViewSignIn`: Isolated `WKWebsiteDataStore(forIdentifier:)` sign-in sheet (`SignInBrowser`) + silent session renewal (`SessionRenewing`), with WebKit's native User-Agent (no UA spoofing during Google Sign-In) and explicit Keychain persistence via `KeychainAuthDataStore`.
   - `LaunchSnapshotStore`: Serialized local disk snapshot of recent conversations, messages, and thumbnails so the UI renders immediately on launch while `GMClient.connect()` catches up.
   - `MacContactsResolver`: Optional `CNContactStore` enrichment mapping normalized E.164 phone numbers to macOS Contact names and photos without mutating remote data.

3. **`Store` (`@MainActor @Observable`):**
   - `ChatStore`: Owns `ConversationsModel`, `TimelineModel`, `DraftsModel`, `ConnectionModel`, `NavigationModel`, `OTPModel`.
   - Applies optimistic updates for outgoing messages/reactions/read state, reconciles `temporaryID` echoes from `LibGM`, suppresses notifications for the currently focused active conversation, and routes incoming live messages (`isOld == false`) through `OTPDetector` before triggering `SystemNotifier`.

4. **`App` & System Integration:**
   - **Window & Dock Lifecycle (`AppDelegate`):** Intercepts window close (`windowShouldClose`) to hide rather than quit (`orderOut`), reopens on Dock click (`applicationShouldHandleReopen`), sets `NSApp.dockTile.badgeLabel` from total unread count, and provides a dynamic Dock menu listing unread conversations plus "Mark All as Read".
   - **Notifications (`SystemNotifier`):** Groups banners per `threadIdentifier`, attaches contact avatars (`NotificationImage`), registers `UNTextInputNotificationAction` ("Reply"), `UNNotificationAction` ("Mark as Read"), and dynamic OTP "Copy Code" action when a verification code is detected.
   - **Menu Bar (`MenuBarController`):** Optional `NSStatusItem` showing unread badge/status with quick popover for unread threads, recent OTP code, and one-click reply, toggleable via global shortcut (`⌘⇧M` configurable).
   - **Background Sync Stability:** Uses `ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, ...)` when connected with hidden windows so App Nap does not kill the long-poll sync loop unnecessarily while respecting system sleep.

---

## 6. Key Design Decisions & Open Builder Latitudes

### Decided in Spec (including Sensible Defaults Adopted for Phase 0+)
1. **Authentication:** Gaia cookie capture (`WebViewSignIn`) -> `startGaiaPairing()` emoji confirmation is the default onboarding path; QR pairing (`startLogin()`) is accessible via "Use QR Code instead".
2. **Distribution & Sandbox (Builder Call):** Unsandboxed Developer ID + Hardened Runtime DMG with Sparkle and named `NSPasteboard` Share Extension handoff (matching `Parley`); Mac App Store out of scope due to AGPL-3.0.
3. **Remote `LibGM` Capabilities Verified:** `LibGM` natively supports `setConversationMuted`, `updateConversationStatus` (archive), `markRead`, `deleteMessage`, `deleteConversation`, `sendReaction`, `replyToMessageID`, `simPayload` (Dual-SIM), and `forceRCS`. It does **not** natively expose `Pin`, `Mark Unread`, or `forceSMS`.
4. **Local Cache Scope (Sensible Default):** Passive cache of recent conversations and viewed threads/media (`LaunchSnapshotStore`) for instant launch and local search, loading older history/attachments lazily from the phone on demand (can expand to opt-in full backfill in Phase 3).
5. **Unbacked Actions (Sensible Default):** Keep a Mac-local metadata overlay for `Pin` and `Mark Unread` (not synced to Android), and omit `forceSMS` in v1 since `LibGM` only exposes `forceRCS`.
6. **Cache Protection at Rest (Sensible Default):** Store all Google cookies, JWK refresh keys, and Tachyon tokens exclusively in macOS Keychain (`KeychainAuthDataStore`), and store `LaunchSnapshotStore` / cached media in Application Support with `0700` directory permissions (relying on macOS FileVault, matching `Parley` and `GMCacheStore`).
7. **Notification Noise Control:** Only live messages (`isOld == false`) from non-muted conversations that are not currently visible in a frontmost active window trigger banners or OTP auto-copy (configurable in Settings if user wants OTP auto-copy even while frontmost).
8. **Testing Discipline:** Every `Store` and `Domain` rule must have fast, network-free unit tests via `FakeBackend`, plus an `ArchitectureTests` guard verifying `GSMSDomain` never leaks data/UI imports.

### Left to Builder / Implementation Plan
- Exact SQLite vs Codable/Protobuf file layout for `LaunchSnapshotStore` (Phase 1).
- Exact UI layout polish (bubble geometry, sidebar density tokens, SF Symbols choices) following native macOS Human Interface Guidelines.
- Exact Carbon `RegisterEventHotKey` wrapper for the global Menu Bar shortcut (Phase 2).
- Exact `Sparkle` EdDSA public key & `appcast.xml` URL placeholder until first release tag (Phase 3).

---

## 7. Phased Roadmap

- **Phase 0 — Validation Spike (Risk Reduction):** Minimal harness verifying `WebViewSignIn` cookie extraction + `GMClient.startGaiaPairing()` emoji flow + `connect()` against a real Android phone running current Google Messages.
- **Phase 1 — Daily-Driver MVP (Epics 1, 2, 3, 5.1, 5.4):** Architecture setup, Gaia/QR pairing, sidebar, timeline, SMS/RCS sending, Dual-SIM support, native notifications, Dock unread badge, hide-on-close lifecycle.
- **Phase 2 — Rich Media, OTP & Power-User Craft (Epics 4, 5.2, 5.3, 6):** Encrypted media upload/download, Quick Look, voice messages, reactions, inline notification reply, 2FA/OTP auto-copy, `⌘K` switcher, Menu Bar popover, Settings & Connection Diagnostics.
- **Phase 3 — Ecosystem & Release (Epics 7, 8):** `AppIntents` (Shortcuts/Spotlight/Focus), `GSMSShare` Share Extension, local HTML/JSON export, Sparkle auto-update, Accessibility & PII logging audit, CI + notarized DMG.
