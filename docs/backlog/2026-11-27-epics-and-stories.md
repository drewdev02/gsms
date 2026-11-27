# GSMS — Epics, User Stories & Release Backlog

**Spec Reference:** [`docs/superpowers/specs/2026-11-27-gsms-design.md`](../superpowers/specs/2026-11-27-gsms-design.md)  
**Target Stack:** Swift 6, SwiftUI + AppKit, `GSMSKit` (`LibGM` via `mweinbach/swift-gmessages`), `XcodeGen`, `SwiftLint`, `Sparkle`  
**License:** AGPL-3.0-or-later

---

## Epic Overview

| Epic | Name | Phase | Priority | Goal |
| :--- | :--- | :--- | :--- | :--- |
| **E1** | Architecture, Tooling & Test Harness | Phase 0/1 | MVP | Clean `GSMSKit` boundaries, `XcodeGen` setup, `FakeBackend`, CI lint/test foundation |
| **E2** | Google Sign-In, Gaia Pairing & Session Health | Phase 0/1 | MVP | Isolated Google cookie capture, Gaia emoji pairing, QR fallback, Keychain & reconnect lifecycle |
| **E3** | Conversations, Timeline & Composer | Phase 1 | MVP | Native sidebar, instant-load message timeline, SMS/RCS sending, replies, Dual-SIM & contacts |
| **E4** | Rich Media, Reactions & Message Actions | Phase 2 | P1 | Encrypted attachments, Quick Look, drag/drop, voice notes, reactions, link previews |
| **E5** | Native Notifications, OTP Magic & Dock Lifecycle | Phase 1/2 | MVP/P1 | Banner notifications, inline reply, smart 2FA/OTP copy, Dock badge/menu, hide-on-close |
| **E6** | Keyboard Navigation, Menu Bar & Settings | Phase 2 | P1 | `⌘K` switcher, `⌘1`–`⌘9`, `⌘F`, Menu Bar popover + hotkey, Preferences & Diagnostics |
| **E7** | Deep macOS Integration & Local Archive | Phase 3 | P2 | `AppIntents` (Shortcuts/Spotlight/Focus), `GSMSShare` extension, export & Sparkle updates |
| **E8** | Quality, Privacy, Accessibility & Release | Phase 2/3 | P1/P2 | `XCUITest` suite, PII log redaction guard, VoiceOver/keyboard a11y, signed DMG pipeline |

---

## Detailed Epics & User Stories

### Epic 1 — Architecture, Tooling & Test Harness (`E1`)

* **GSMS-101 — Project Scaffolding & Build Isolation** *(MVP)*
  * **Story:** As a developer, I want an `XcodeGen`-driven project (`project.yml`) with separated Debug and Release bundle identifiers, URL schemes, icons, and AGPL-3.0 licensing so development builds never collide with an installed daily-driver app.
  * **Acceptance Criteria:**
    - `xcodegen generate` creates `GSMS.xcodeproj` targeting macOS 15.0+ with Swift 6 strict concurrency enabled.
    - Debug builds use distinct `PRODUCT_BUNDLE_IDENTIFIER` (`*.debug`), display name (`GSMS Debug`), URL scheme (`gsms-debug`), and Keychain/WebData identifiers.
    - `LICENSE` (AGPL-3.0) and `NOTICE` (attributing `mautrix/gmessages`, `swift-gmessages`, and `Parley`) exist at repo root.
    - `.swiftlint.yml` and `.swift-format` pass with zero errors on initial targets.

* **GSMS-102 — `GSMSKit` Package (`GSMSDomain` & `GSMSData`)** *(MVP)*
  * **Story:** As a developer, I want a local SwiftPM package separating pure domain models/protocols (`GSMSDomain`) from `LibGM` and Apple platform adapters (`GSMSData`) so UI and business logic never couple directly to Protobuf wire types.
  * **Acceptance Criteria:**
    - `GSMSDomain` imports only `Foundation` and defines `MessagesBackend` sub-protocols, `ChatEvent`, and immutable domain entities.
    - `GSMSData` implements `LibGMBackend` wrapping `GMClient` (`actor`) and translates `GMEvent` into `AsyncStream<ChatEvent>`.
    - Swift Testing architecture test fails if `GSMSDomain` imports `LibGM`, `GMProto`, `WebKit`, or `AppKit`.

* **GSMS-103 — `FakeBackend` & Deterministic Test Fixtures** *(MVP)*
  * **Story:** As a developer, I want an in-memory `FakeBackend` implementing all `MessagesBackend` protocols so unit tests and UI tests run deterministically without a live Android phone or Google account.
  * **Acceptance Criteria:**
    - `FakeBackend` simulates pairing, initial conversation sync, live incoming messages, typing indicators, phone disconnect/reconnect events, reactions, and media bytes.
    - Launch arguments (e.g., `-uiTestingDemo`, `-uiTestingLongHistory`, `-uiTestingManyConversations`) boot the app directly into `FakeBackend` mode.

---

### Epic 2 — Google Sign-In, Gaia Pairing & Session Health (`E2`)

* **GSMS-201 — Validation Spike & Isolated `WebViewSignIn`** *(MVP — Phase 0)*
  * **Story:** As a user, I want to sign in to my Google Account inside a dedicated, isolated sign-in window so GSMS can obtain session cookies without touching my default browser or exposing credentials to disk logs.
  * **Acceptance Criteria:**
    - `WebViewSignIn` uses an isolated `WKWebsiteDataStore(forIdentifier:)` (different UUIDs for Debug vs Release).
    - Captures required cookies (`SAPISID`, `__Secure-1PSID`, `__Secure-1PAPISID`, and associated Google session cookies) upon login completion and immediately closes the WebView window.
    - Supports `SessionRenewing` to refresh expired cookies silently when Google still trusts the stored WebView session.
    - Handles sign-in cancellation cleanly and exposes a manual "I've signed in" fallback if automatic redirect detection stalls.

* **GSMS-202 — Gaia Account Pairing with Emoji Verification** *(MVP)*
  * **Story:** As an Android user, I want to pair my phone using my Google Account and emoji verification directly in a native SwiftUI onboarding flow so I don't depend on deprecated QR pairing.
  * **Acceptance Criteria:**
    - Feeds captured Google cookies into `GMClient.authData.setCookies(...)` and invokes `startGaiaPairing()`.
    - Displays the verification emoji clearly in native UI while awaiting `finishGaiaPairing(session:)`.
    - Supports multi-device accounts via `setGaiaDeviceSwitcher(_:)` when more than one Android device is associated with the account.
    - Persists paired credentials via `KeychainAuthDataStore` and transitions straight to the main chat workspace upon `.pairSuccessful`.

* **GSMS-203 — Legacy QR Code Pairing Fallback** *(MVP)*
  * **Story:** As a user whose Google Messages client still uses QR pairing or who prefers not to sign in with Google cookies, I want an optional QR code pairing screen so I can link my device via camera scan.
  * **Acceptance Criteria:**
    - Onboarding offers a secondary "Pair with QR code" option calling `GMClient.startLogin()`.
    - Renders the `.qrCode(url:)` string cleanly as a high-contrast native `CoreImage` QR code with a refresh/retry state if it expires.

* **GSMS-204 — Connection Health, Reconnection & Sign Out** *(MVP)*
  * **Story:** As a user, I want clear status feedback when my Android phone loses battery or internet—and reliable automatic recovery—so I never silently think a text was sent when my phone is unreachable.
  * **Acceptance Criteria:**
    - Maps `phoneNotResponding`, `phoneRespondingAgain`, `listenTemporaryError`, `listenRecovered`, and `gaiaLoggedOut` to non-intrusive status banners in the main window.
    - Exponential backoff / manual "Reconnect" button on transient failures; prompts re-pairing on `listenFatalError` or `gaiaLoggedOut`.
    - "Sign Out & Unpair" calls `client.unpair()`, clears Keychain data, wipes the isolated `WKWebsiteDataStore`, and purges local conversation caches.

---

### Epic 3 — Conversations, Timeline & Composer (`E3`)

* **GSMS-301 — Conversation Sidebar & Organization** *(MVP)*
  * **Story:** As a user, I want a native macOS sidebar showing my SMS/RCS conversations sorted by recency with unread badges, mute/archive actions, and SMS/RCS indicators so navigating threads feels like Apple Messages.
  * **Acceptance Criteria:**
    - Displays contact/group avatar, display name, snippet preview, relative timestamp, unread dot/count, mute icon, and RCS/SMS badge.
    - Tracks conversations using durable `GMStableConversationIdentity` across reconnects.
    - Supports instant local filtering by contact name, phone number, or message snippet, plus right-click actions backed by `LibGM` (`setConversationMuted`, `updateConversationStatus` Archive, `markRead`, `deleteConversation`). *(Local-only Pin / Mark Unread pending user decision.)*

* **GSMS-302 — Native Message Timeline & Instant Launch Cache** *(MVP)*
  * **Story:** As a user, I want my message history to appear instantly when I open GSMS and render smoothly with native bubbles, delivery/read receipts, and typing indicators.
  * **Acceptance Criteria:**
    - `LaunchSnapshotStore` hydrates the sidebar and last active thread before live sync finishes.
    - Timeline groups consecutive messages by sender and timestamp, shows outgoing delivery/read/failed states, and animates incoming typing indicators (`Events_TypingData`).
    - Supports lazy pagination for older history, date dividers, selectable/copyable text, and a "Jump to Latest" button when scrolled up.

* **GSMS-303 — Native Composer, Replies & Dual-SIM Selection** *(MVP)*
  * **Story:** As a user, I want a responsive native message composer supporting multiline text, inline quote-replies, draft saving, and Dual-SIM selection so texting from Mac matches all capabilities of my phone.
  * **Acceptance Criteria:**
    - `Return` sends (with `Shift+Return` for newline); optimistic pending bubble renders immediately and reconciles via `temporaryID`.
    - Preserves unsent drafts per conversation in `DraftsModel`.
    - Supports replying to a specific message (`GMSendMessageOptions.replyToMessageID`) with visual quote preview above the composer.
    - Allows choosing SIM slot (`Settings_SIMPayload`) when the paired phone reports multiple SIMs, and respects `LibGM` `forceRCS` option (note: `LibGM` does not expose a per-message `forceSMS` flag).

* **GSMS-304 — New Conversation & macOS Contacts Enrichment** *(MVP)*
  * **Story:** As a user, I want to start a new SMS/RCS or group thread by typing a name or phone number enriched with both Google Messages contacts and my macOS Contacts app.
  * **Acceptance Criteria:**
    - `⌘N` opens a native New Message composer bar/sheet with recipient token field.
    - Autocompletes recipients from `LibGM` contacts and optionally macOS `CNContactStore` (with graceful behavior if Contacts permission is denied).
    - Calls `getOrCreateConversation(numbers:rcsGroupName:createRCSGroup:)` for 1:1 or group threads.

---

### Epic 4 — Rich Media, Reactions & Message Actions (`E4`)

* **GSMS-401 — Encrypted Media Playback, Quick Look & Downloads** *(P1)*
  * **Story:** As a user, I want photos, videos, GIFs, and files sent via MMS/RCS to decrypt seamlessly, preview inline, open in macOS Quick Look, and drag-out or save to Disk.
  * **Acceptance Criteria:**
    - Downloads and decrypts attachments on demand via `LibGM.downloadMedia(mediaID:decryptionKey:)` with local disk caching.
    - Supports inline image/GIF rendering, Spacebar / double-click `QLPreviewPanel` (Quick Look), and dragging files out of bubbles into Finder/Desktop.

* **GSMS-402 — Media, File Drag-and-Drop & Voice Notes** *(P1)*
  * **Story:** As a user, I want to attach files, drag screenshots into a chat, paste images from the clipboard, and record voice messages directly from my Mac.
  * **Acceptance Criteria:**
    - Supports file picker, drag-and-drop onto the timeline/composer, and `⌘V` image paste with removable attachment chips before sending.
    - Uploads attachments via `uploadMedia` + `sendMediaMessage` with progress/retry indicator on failure.
    - Records microphone audio (`NSMicrophoneUsageDescription`) and plays incoming/outgoing audio clips with waveform/scrubber UI.

* **GSMS-403 — Reactions, Link Previews & Message Actions** *(P1)*
  * **Story:** As a user, I want to react to messages with emojis, see rich link previews, and manage individual messages just like on Android.
  * **Acceptance Criteria:**
    - Hover/context menu offers quick emoji reactions + full Unicode picker, displaying grouped reaction pills and who reacted.
    - Renders safe clickable link previews (`LPMetadataProvider` / metadata cache) opening external URLs in default browser.
    - Context menu supports Copy Text, Reply, Forward to another chat, and Delete Message.

---

### Epic 5 — Native Notifications, OTP Magic & Dock Lifecycle (`E5`)

* **GSMS-501 — Native macOS Notifications & Focus Compliance** *(MVP)*
  * **Story:** As a user, I want incoming SMS/RCS messages to trigger genuine macOS notifications grouped by conversation with sender avatars and Focus Mode respect.
  * **Acceptance Criteria:**
    - Requests `UNUserNotificationCenter` authorization cleanly and groups alerts via `threadIdentifier`.
    - Suppresses banners for backlog (`isOld == true`), muted chats, and the conversation currently active in the frontmost window.
    - Clicking a banner brings GSMS to front and navigates straight to that conversation; reading the thread clears its delivered banners.

* **GSMS-502 — Inline Quick Reply & Mark Read from Banners** *(P1)*
  * **Story:** As a user, I want to reply to an SMS or mark it as read straight from the macOS notification banner without switching apps.
  * **Acceptance Criteria:**
    - Registers `UNTextInputNotificationAction` ("Reply") and `UNNotificationAction` ("Mark as Read").
    - Dispatches replies via `ChatStore` + `LibGM` even when the main window is hidden.

* **GSMS-503 — Smart 2FA / OTP Code Detector & Auto-Copy** *(P1)*
  * **Story:** As a user receiving bank/login SMS verification codes on my Android phone, I want GSMS to detect the OTP code automatically and copy it to my Mac clipboard so I can paste it instantly with `⌘V`.
  * **Acceptance Criteria:**
    - Parses incoming live messages (`isOld == false`) using hardened OTP extraction heuristics (supporting common 4–8 digit/alphanumeric verification formats across English/Spanish SMS templates without false-positiving phone numbers/prices).
    - Adds a "Copy Code: `<code >`" action button on the notification banner.
    - Optional user setting for automatic clipboard copy (with optional auto-clear after N minutes and non-intrusive toast/HUD confirmation).

* **GSMS-504 — Native Window Behavior, Multi-Window & Dock Integration** *(MVP)*
  * **Story:** As a Mac user, I want closing the GSMS window to hide it like Apple Messages—while keeping sync alive, updating the Dock unread badge, and letting me jump to unread chats from the Dock menu.
  * **Acceptance Criteria:**
    - Clicking the red close button hides the window (`orderOut`) without quitting or disconnecting `GMClient`; `⌘Q` quits cleanly.
    - Clicking the Dock icon reopens/focuses the window (`applicationShouldHandleReopen`).
    - Updates `NSApp.dockTile.badgeLabel` accurately with total unread count; right-click Dock menu lists unread conversations and "Mark All Read".
    - Allows opening individual conversations in separate windows or native macOS window tabs (`P1`).

---

### Epic 6 — Keyboard Navigation, Menu Bar & Settings (`E6`)

* **GSMS-601 — Quick Switcher (`⌘K`), Shortcuts & Search** *(P1)*
  * **Story:** As a keyboard-centric Mac user, I want `⌘K` to jump to any chat, `⌘1`–`⌘9` for top threads, and `⌘F` to search inside a conversation or across history.
  * **Acceptance Criteria:**
    - `⌘K` opens a spotlight-style conversation/contact switcher modal with fuzzy search and arrow-key navigation.
    - `⌘1`–`⌘9` switch to the first 9 pinned/recent threads.
    - `⌘F` opens in-thread search highlighting matches and jumping to context; global search filters across cached/synced messages.

* **GSMS-602 — Menu Bar Popover & Global Hotkey** *(P1)*
  * **Story:** As a user, I want an optional Menu Bar icon and global shortcut (`⌘⇧M`) so I can glance at unread texts, copy the latest OTP, or send a quick reply from any Space or fullscreen app.
  * **Acceptance Criteria:**
    - Toggleable `NSStatusItem` displaying unread badge/dot and opening a compact SwiftUI popover.
    - Configurable global hotkey opens either the Menu Bar popover or focuses the main window.

* **GSMS-603 — Settings, Appearance & Connection Diagnostics** *(P1)*
  * **Story:** As a user, I want a standard macOS `⌘,` Settings window to customize appearance, notifications, OTP behavior, Launch at Login, and inspect connection diagnostics when troubleshooting my phone link.
  * **Acceptance Criteria:**
    - Tabs: General (Launch at Login, Menu Bar, Close behavior), Appearance (System/Light/Dark, density, zoom `⌘+`/`⌘-`/`⌘0`), Notifications & OTP (sounds, Dock bounce, auto-copy OTP), Account & Pairing (paired phone info, SIMs, Sign Out), Diagnostics (connection state, last sync, redacted log export).

---

### Epic 7 — Deep macOS Ecosystem Integration & Local Archive (`E7`)

* **GSMS-701 — Shortcuts (`AppIntents`), Spotlight & Focus Filters** *(P2)*
  * **Story:** As a macOS power user, I want Shortcuts actions, Spotlight search for my conversations, and Focus Filters so GSMS integrates seamlessly with macOS automation.
  * **Acceptance Criteria:**
    - `AppIntents` for "Send Message via GSMS", "Open Conversation", and "Search Messages".
    - `CSSearchableIndex` indexes conversation titles/participants securely (respecting user opt-out in Settings).
    - `SetFocusFilterIntent` lets macOS Focus modes silence/filter specific conversations or non-favorite notifications.

* **GSMS-702 — Share Extension (`GSMSShare`) & macOS Services** *(P2)*
  * **Story:** As a user, I want to right-click any file in Finder or click Share in Safari to send text, links, or attachments straight into a GSMS conversation draft.
  * **Acceptance Criteria:**
    - `GSMSShare` app extension accepts text, URLs, images, movies, and up to 20 files, handing off to the main app via named `NSPasteboard` (`ShareHandOff`) + URL scheme (`gsms://share`), matching `ParleyShare`.
    - Registers macOS `NSServices` ("Send to GSMS") for highlighted text and selected files.

* **GSMS-703 — Local Archive Export & Sparkle Auto-Updates** *(P2)*
  * **Story:** As a user, I want to export a conversation archive with attachments and receive automatic app updates when new versions ship on GitHub Releases.
  * **Acceptance Criteria:**
    - One-click export of selected or all conversations to standalone HTML (with embedded/linked attachments) or JSON.
    - Integrates `Sparkle` (`SUFeedURL` + EdDSA verification) for signed release builds (disabled in Debug).

---

### Epic 8 — Quality, Privacy, Accessibility & Release (`E8`)

* **GSMS-801 — Unit & UI Test Automation** *(P1)*
  * **Story:** As a maintainer, I want comprehensive Swift Testing unit tests and `XCUITest` flows backed by `FakeBackend` so regressions in pairing, timeline, OTP detection, and keyboard shortcuts are caught automatically.
  * **Acceptance Criteria:**
    - Unit test coverage across `GSMSDomain`, `GSMSData` mappers, `ChatStore`, `OTPDetector`, and architecture dependency rules.
    - `GSMSUITests` verifies onboarding, sending/receiving, `⌘K`, search, and notification/OTP toggles using launch flags.

* **GSMS-802 — Privacy Guard & Accessibility Audit** *(P1/P2)*
  * **Story:** As a user handling sensitive SMS/2FA data, I want assurance that no message bodies, numbers, or cookies leak into system logs, and that GSMS works cleanly with VoiceOver and keyboard-only navigation.
  * **Acceptance Criteria:**
    - Centralized `Redaction` helper + unit tests ensuring `OSLog` outputs scrub tokens, cookies, phone numbers, and message bodies.
    - VoiceOver labels/hints across pairing, sidebar, timeline bubbles, reactions, and composer; full Tab/keyboard focus navigation.

* **GSMS-803 — CI Pipeline & Notarized Release Packaging** *(P2)*
  * **Story:** As a maintainer, I want a GitHub Actions workflow and release script so every PR is linted/tested and releases produce signed, notarized DMGs.
  * **Acceptance Criteria:**
    - `.github/workflows/ci.yml` runs `swift-format` check, `swiftlint`, `xcodegen generate`, and `xcodebuild test -only-testing:GSMSTests` without requiring signing secrets.
    - Release documentation/script covers Developer ID signing, notarization (`notarytool`), DMG creation, and Sparkle `appcast.xml` generation.
