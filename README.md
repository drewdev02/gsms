# GSMS

A native macOS client for Google Messages (SMS, MMS, and RCS) built with SwiftUI, AppKit, and [`swift-gmessages`](https://github.com/mweinbach/swift-gmessages) (`LibGM`).

GSMS renders conversations, media, notifications, and system integrations natively on macOS instead of wrapping `messages.google.com` in a web view. `WKWebView` is used only inside an isolated sign-in sheet to capture Google authentication cookies for Gaia pairing.

![GSMS main workspace showing RCS conversations, quote replies, image attachments, reactions, and Dual-SIM composer](Screenshots/home.png)

| Group RCS & attachments, in dark mode | Starting a new conversation |
| --- | --- |
| ![Group RCS conversation with PDF attachment and reactions in dark mode](Screenshots/dark-group.png) | ![New Conversation sheet with macOS Contacts picker](Screenshots/new-conversation.png) |
| **SMS & 2FA verification threads** | **Native Gaia & QR pairing** |
| ![SMS thread with bank verification code](Screenshots/sms-otp.png) | ![GSMS sign-in and pairing screen with app icon](Screenshots/pairing.png) |

## Quick Start

### Prerequisites

- **macOS 15.0+** (Sequoia or later)
- **Xcode 27+** with Swift 6 (`SWIFT_STRICT_CONCURRENCY = complete`)
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (`brew install xcodegen`)

### Build & Run

`GSMS.xcodeproj` is generated from `project.yml` and ignored by Git.

```bash
git clone https://github.com/drewdev02/gsms.git
cd gsms
xcodegen generate
open GSMS.xcodeproj
```

Select the **GSMS** scheme in Xcode and run (`⌘R`), or build from the command line:

```bash
xcodebuild build -project GSMS.xcodeproj -scheme GSMS -destination 'platform=macOS'
```

#### Offline Demo Mode

Launch the `GSMS` target with `-uiTestingDemo -uiTestingPaired` (and optionally `-uiTestingLongHistory`) in your scheme arguments to run against the in-memory `FakeBackend` without pairing a phone.

### Pairing Your Phone

1. Launch **GSMS** and sign in with your Google Account to pair via **Gaia emoji confirmation** (recommended), or switch to **QR code pairing**.
2. Grant **Contacts** and **Notifications** permissions when prompted for contact name/avatar resolution and interactive banners.
3. Grant **Microphone** access if you choose to record voice messages.

> [!NOTE]
> Like Google Messages for Web, GSMS bridges SMS/MMS/RCS through your paired Android phone, which must remain connected to the internet.

## Features

| Area | Capabilities |
| --- | --- |
| **Pairing & Sync** | Gaia Google sign-in with emoji verification, QR code fallback, instant launch cache (`LaunchSnapshotStore`), connection health banner, Dual-SIM selection, and RCS sending |
| **Conversations & Timeline** | Native `NavigationSplitView` workspace, quote replies, emoji reactions, message forwarding, message deletion, typing indicators, opt-in link previews, and macOS Contacts enrichment |
| **Rich Media & Voice** | Encrypted attachment upload/download with bounded local cache (`MediaCacheStore`), Quick Look preview, drag-and-drop, image paste, drag-out, inline audio player, and AAC voice note recording |
| **macOS Integration** | `UNUserNotificationCenter` banners with inline Quick Reply & Mark as Read, Dock unread badge & menu, hide-window-on-close lifecycle, Menu Bar unread popover, optional global hotkey, and local password lock with optional Touch ID and auto-lock |
| **2FA / OTP** | Bilingual OTP detection (`OTPDetector`), toast banner, notification "Copy Code" action, and optional auto-copy with configurable clipboard auto-clear |
| **Appearance & Diagnostics** | Native Settings (`⌘,`), System/Light/Dark appearance, Comfortable/Compact density, dynamic text zoom, Launch at Login, and redacted connection diagnostics |
| **Auto-Updates** | Sparkle 2 (`Check for Updates…`, automatic background checks, and EdDSA-verified GitHub Releases in signed Release builds) |

The local app lock protects GSMS screens and notification actions while locked. The launch message snapshot remains a local JSON cache and is not encrypted by the app lock.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` | New conversation |
| `⌘K` | Quick Switcher |
| `⌥⌘F` | Search conversations |
| `⌘1` – `⌘9` | Jump to conversation 1–9 |
| `⌘F` | Find in conversation (`⌘G` / `⇧⌘G` for next / previous match) |
| `⌘R` | Reload conversations |
| `⇧⌘R` | Mark selected conversation as read |
| `⌘Z` | Undo archiving a conversation |
| `⌃⌘A` | Archive / Unarchive conversation |
| `⌥⌘R` / `⌥⌘E` / `⇧⌘F` | Reply / React / Forward to the focused message |
| `⌘L` | Lock GSMS (when a local password is set) |
| `⌘+` / `⌘-` / `⌘0` | Increase / Decrease / Reset text size |
| `⌘⇧M` | Toggle main window globally (off by default; change it in Settings) |
| `⌘,` | Open Settings |

## Architecture

GSMS separates protocol logic from SwiftUI state using a local SwiftPM package (`GSMSKit`) and compiler-enforced module boundaries:

```text
gsms/
├── project.yml                  # XcodeGen manifest (GSMS + GSMSTests)
├── GSMSKit/                     # Local SwiftPM package
│   ├── Sources/GSMSDomain/      # Foundation-only models, backend protocols, OTPDetector, Redaction
│   ├── Sources/GSMSData/        # LibGMBackend, WebViewSignIn, Keychain, LaunchSnapshotStore, Contacts
│   ├── Tests/GSMSKitTests/      # Domain, boundary, mapper, cache, and OTP unit tests
│   └── Vendor/swift-gmessages/  # Vendored LibGM / GMProto / GMCrypto protocol engine
├── GSMS/                        # macOS app target
│   ├── App/                     # GSMSApp, AppDelegate, MenuBarController, GlobalHotKeyManager, SystemNotifier
│   ├── Store/                   # @Observable ChatStore, feature models, AppPreferences
│   ├── Features/                # SignInPairing, Sidebar, Timeline, Composer, Workspace, Settings, MenuBar
│   ├── Shared/                  # AvatarView, QuickLookCoordinator
│   └── Fake/                    # Deterministic FakeBackend & demo fixtures
└── GSMSTests/                   # App, Store, and Feature unit tests
```

Debug builds (`com.gsms.mac.debug`, `gsms-debug://`) are isolated from Release builds (`com.gsms.mac`, `gsms://`) across bundle IDs, URL schemes, and assets (`AppIconDebug` vs `AppIcon`).

## Testing & Linting

Run the `GSMSKit` Swift package tests:

```bash
swift test --package-path GSMSKit
```

Run the full macOS app test suite (requires `xcodegen generate` first):

```bash
xcodebuild test -project GSMS.xcodeproj -scheme GSMS -destination 'platform=macOS'
```

Lint and format checks:

```bash
swiftlint
xcrun swift-format lint --recursive GSMS GSMSTests GSMSKit/Sources GSMSKit/Tests
```

## Releases & CI/CD

- **CI ([`ci.yml`](.github/workflows/ci.yml)):** Runs SwiftLint, `GSMSKit` package tests, `xcodegen generate`, and `GSMSTests` on every push and pull request using GitHub's `xcode-27` runner.
- **Release DMG & Sparkle Appcast ([`release.yml`](.github/workflows/release.yml)):** Builds a `Release` app bundle, packages `GSMS-<version>-macOS.dmg` + `.sha256` via [`scripts/package-dmg.sh`](scripts/package-dmg.sh), optionally generates an EdDSA-signed `appcast.xml` via [`scripts/generate-appcast.sh`](scripts/generate-appcast.sh), uploads workflow artifacts, and publishes a GitHub Release when pushing a `v*` tag (or running via `workflow_dispatch`).
  - Without signing secrets, releases use ad-hoc signing (`CODE_SIGN_IDENTITY="-"`).
  - Add `MACOS_CERTIFICATE_P12`, `MACOS_CERTIFICATE_PASSWORD`, and `MACOS_CODESIGN_IDENTITY` (plus `APPLE_ID`, `APPLE_TEAM_ID`, and `APPLE_APP_PASSWORD` for notarization) in repository secrets to ship Developer ID signed and notarized `.dmg` builds.
  - Add `SPARKLE_PRIVATE_KEY` (the base64 Ed25519 private seed matching `SUPublicEDKey` in `project.yml` / `GSMS/Info.plist`) in repository secrets so release builds publish `appcast.xml` for in-app Sparkle updates.

To package a `.dmg` and generate `appcast.xml` locally after building `Release`:

```bash
./scripts/package-dmg.sh path/to/GSMS.app dist/GSMS-0.1.0-macOS.dmg
./scripts/generate-appcast.sh dist/GSMS-0.1.0-macOS.dmg dist/appcast.xml v0.1.0
```

## License & Acknowledgments

GSMS is licensed under the **GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`)** — see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).

- **[`swift-gmessages`](https://github.com/mweinbach/swift-gmessages)** (`AGPL-3.0-or-later`) — Swift protocol engine (`LibGM`) vendored under `GSMSKit/Vendor/swift-gmessages`.
- **[`mautrix/gmessages`](https://github.com/mautrix/gmessages)** (`AGPL-3.0-or-later`) — Upstream Google Messages protocol implementation.
- **[`Parley`](https://github.com/cuza/Parley)** (`MIT`) — Inspiration for the Clean Architecture boundaries, isolated WebView sign-in flow, Debug/Release isolation, and macOS UX conventions.
