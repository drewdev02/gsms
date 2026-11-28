# GSMS Phase 2 — Rich Media, OTP & Power-User Craft Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver Epics 4, 5 (`GSMS-502`, `GSMS-503`), and 6 on top of the Phase 1 MVP: encrypted MMS/RCS media download/upload, Quick Look, drag/drop/paste & voice notes, emoji reactions, link previews, inline notification Quick Reply & smart 2FA/OTP detection/auto-copy, `⌘K` switcher, `⌘1`–`⌘9`, `⌘F` search, Menu Bar popover with global shortcut, and `⌘,` Settings & Connection Diagnostics.

**Architecture:** Extend `GSMSDomain` (Foundation-only) with `Attachment`, `OutgoingAttachment`, `MessageReaction`, `OTPDetector`, and `MediaBackend`; wire `LibGM`'s AES-256-GCM media transfer, reaction RPCs, deleted statuses, and `MediaCacheStore` in `GSMSData`; expose optimistic reactions, media downloads, link metadata cache, OTP auto-copy/clear, and `AppPreferences` through modular `@Observable` store helpers; and bind them to native AppKit/SwiftUI scenes (`QLPreviewPanel`, `AVAudioRecorder`, `LPMetadataProvider`, `UNUserNotificationCenterDelegate` actions, `NSStatusItem` + Carbon `RegisterEventHotKey`, and `Settings`).

**Tech Stack:** Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`), macOS 15.0+, SwiftUI + AppKit (`QLPreviewPanel`, `NSPasteboard`, `NSStatusItem`), `AVFoundation` (`AVAudioRecorder`, `AVAudioPlayer`), `LinkPresentation` (`LPMetadataProvider`), `Carbon.HIToolbox` (`RegisterEventHotKey`), `UserNotifications`, `GSMSKit` (`swift-gmessages` / `LibGM`), Swift Testing, `XcodeGen`, `SwiftLint --strict`.

**Spec:** [`docs/superpowers/specs/2026-11-27-gsms-design.md`](../specs/2026-11-27-gsms-design.md) & [`docs/backlog/2026-11-27-epics-and-stories.md`](../../backlog/2026-11-27-epics-and-stories.md)

## Global Constraints

- **Swift 6 Strict Concurrency & macOS Floor:** `SWIFT_VERSION: "6.0"`, `SWIFT_STRICT_CONCURRENCY: complete`, deployment target `macOS 15.0+`, unsandboxed Hardened Runtime with existing `com.apple.security.device.audio-input` in `GSMS/GSMS.entitlements` and `NSMicrophoneUsageDescription` in `GSMS/Info.plist`.
- **SwiftLint Strict Rules:** Every new/edited file must pass `swiftlint --strict` (`line_length <= 120`, `function_body_length <= 50`, `function_parameter_count <= 5`, `type_body_length <= 250`, `file_length <= 400`, `cyclomatic_complexity <= 10`).
- **Domain Boundary:** `GSMSKit/Sources/GSMSDomain/` MUST import ONLY `Foundation` (no `LibGM`, `AppKit`, `SwiftUI`, `AVFoundation`, or `LinkPresentation`), verified by `DomainBoundaryTests`.
- **Debug/Release Isolation & Disk Permissions:** Keep Debug (`com.gsms.mac.debug`) vs Release (`com.gsms.mac`) caches separate; enforce `0o700` dirs / `0o600` files in `MediaCacheStore`.
- **PII & Secret Redaction:** Never log message text, OTP codes, URLs, phone numbers, decryption keys, or cookies to `OSLog`; always scrub error descriptions with `Redaction.scrub(_:)`.
- **Deterministic Offline Testing:** Every new `Store`, `Domain`, `MediaCacheStore`, `OTPDetector`, and notification action rule must be tested via `FakeBackend` or fakes without network/microphone/TCC prompts.

## Review Focus

- **Audio recording format compatibility with `LibGM` `MediaHandler`:** `AVAudioRecorder` writes AAC inside `.m4a` (`audio/mp4` / `audio/m4a`), whereas upstream `MediaHandler.mimeToFormat` omitted `"audio/mp4"` / `"audio/m4a"` (falling back to `.audioUnspecified`); patch `MediaTypes.mimeToFormat` in `GSMSKit/Vendor/swift-gmessages` to map both to `.audioMp4` (`"m4a"`) and pin it in `LibGMTests` (`Task 2`).
- **OTP false positives on phone numbers, currency prices, years, and backlog sync:** `OTPDetector` must only match explicit verification contexts (`code`, `código`, `OTP`, `PIN`, `clave`, `G-xxxxxx`) and ignore phone numbers/amounts/dates, while `ChatStore` must NEVER auto-copy OTPs from `isOld == true` backlog messages, outgoing messages, or muted/archived threads (`Task 1`, `Task 4`).
- **Silent link-preview network leak vs user opt-out & local cache limits:** Rendering arbitrary URLs triggers HTTPS fetches via `LPMetadataProvider`; gate all metadata fetches behind `AppPreferences.showLinkPreviews` (skip `ftp:`/`file:`/`javascript:`/`data:` non-HTTP(S) schemes) and bound `MediaCacheStore` with 250 MB LRU pruning so cellular media never fills disk (`Task 2`, `Task 7`).
- **Notification banner Quick Reply & Copy Code while main window is hidden/terminated-background:** `UNTextInputNotificationAction` ("Reply") and `"Copy Code"` from a banner while GSMS is hidden must dispatch via `ChatStore`/`NSPasteboard` without forcing focus or leaking raw OTPs in logs (`Task 4`).
- **VoiceOver / AppKit responder conflicts with `⌘K`, `⌘1`–`⌘9`, `⌘F`, `⌘⇧M`, and `NSTextView` paste:** Intercepting image `⌘V` in `ComposerTextView` must still pass plain text `⌘V` normally; `MenuBarController` / `GlobalHotKeyManager` must stay disabled during `XCTest` hosts (`XCTestConfigurationFilePath`) (`Task 6`, `Task 8`, `Task 9`).

---

### Task 1: Expand `GSMSDomain` with Attachments, Reactions & `OTPDetector` (`GSMS-401`, `GSMS-402`, `GSMS-403`, `GSMS-503`)

**Files:**
- Create: `GSMSKit/Sources/GSMSDomain/Attachment.swift`
- Create: `GSMSKit/Sources/GSMSDomain/Reaction.swift`
- Create: `GSMSKit/Sources/GSMSDomain/OTPDetector.swift`
- Modify: `GSMSKit/Sources/GSMSDomain/Message.swift`
- Modify: `GSMSKit/Sources/GSMSDomain/MessagesBackend.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/OTPDetectorTests.swift`
- Modify: `GSMSKit/Tests/GSMSKitTests/DomainModelsTests.swift`
- Modify: `GSMSKit/Tests/GSMSKitTests/DomainBoundaryTests.swift`

**Interfaces:**
- Produces in `GSMSDomain` (Foundation-only):
  - `MediaKind` (`image`, `video`, `audio`, `document`, `other`)
  - `MediaLoadSource` (`inline(Data)`, `remote(mediaID: String, decryptionKey: Data, needsFullSizeRequest: Bool)`, `unavailable`)
  - `Attachment` (`id`, `actionMessageID`, `kind`, `fileName`, `mimeType`, `byteSize`, `width`, `height`, `source`, `thumbnailSource`, `preferredExtension`)
  - `OutgoingAttachment` (`id`, `fileName`, `mimeType`, `data`, `kind`)
  - `MessageReaction` (`emoji: String`, `participantIDs: [String]`, `var count: Int`, `func includes(participantID: String) -> Bool`)
  - `ReactionAction` (`add`, `remove`)
  - `OTPDetection` (`code: String`, `confidence: Confidence`) & `OTPDetector.detect(in text: String) -> OTPDetection?`
  - Extended `Message` (`attachments: [Attachment] = []`, `reactions: [MessageReaction] = []`) and `SendMessageRequest` (`attachments: [OutgoingAttachment] = []`)
  - Protocol `MediaBackend`: `downloadMedia(mediaID:decryptionKey:)`, `requestFullSizeImage(messageID:actionMessageID:)`, `sendReaction(messageID:emoji:action:)`, `deleteMessage(messageID:)` (note: fold `MediaBackend` into `MessagesBackend` typealias in Task 2/3 when `LibGMBackend` and `FakeBackend` implement it, keeping Task 1 compilable).

- [ ] **Step 1: Write failing tests for `OTPDetector` and new domain value types (`Attachment`, `MessageReaction`)**

Test in `OTPDetectorTests.swift` and `DomainModelsTests.swift`:
- `OTPDetector.detect(in:)` extracts `"482910"` from `"Your Bank verification code is 482910."`, `"839201"` from `"Tu código de verificación es: 839201. No lo compartas."`, `"591024"` from `"G-591024 is your Google verification code."`, `"AB49C2"` from `"Use OTP code AB49C2 to sign in"`.
- `OTPDetector.detect(in:)` returns `nil` for `"+1 (555) 123-4567"`, `"Total paid: $1299.00 on 2026-11-27"`, `"Meet at 14:30 room 102"`, `"Order #9910421839 shipped"`.
- `DomainBoundaryTests` updates expected minimum `GSMSDomain` file count (`>= 13`) and still verifies `import Foundation` only.

- [ ] **Step 2: Run `swift test --package-path GSMSKit` to verify failure**

Run: `swift test --package-path GSMSKit`  
Expected: FAIL (`cannot find 'OTPDetector' / 'Attachment' / 'MessageReaction'`).

- [ ] **Step 3: Implement `Attachment.swift`, `Reaction.swift`, `OTPDetector.swift`, and extend `Message.swift` & `MessagesBackend.swift`**

Keep regex extraction crisp in `OTPDetector` (labeled patterns across English/Spanish keywords + Google `G-\d{6}` format, verifying surrounding boundary isn't part of a longer digit sequence, price, time, or year). Keep all default arguments backward-compatible on `Message.init` and `SendMessageRequest.init`.

- [ ] **Step 4: Run `swiftlint --strict && swift test --package-path GSMSKit`**

Run: `swiftlint --strict && swift test --package-path GSMSKit`  
Expected: 0 lint violations, all `GSMSKitTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit/Sources/GSMSDomain GSMSKit/Tests/GSMSKitTests
git commit -m "feat(domain): add Attachment, MessageReaction, MediaBackend, and bilingual OTPDetector"
```

---

### Task 2: `LibGM` Media Transfer, Reactions, Deleted Statuses & `MediaCacheStore` (`GSMS-401`, `GSMS-402`, `GSMS-403`)

**Files:**
- Modify: `GSMSKit/Vendor/swift-gmessages/Sources/LibGM/Media/MediaHandler.swift` (map `audio/mp4` & `audio/m4a` to `.audioMp4`)
- Modify: `GSMSKit/Vendor/swift-gmessages/Tests/LibGMTests/LibGMTests.swift`
- Modify: `GSMSKit/Sources/GSMSData/LibGM/LibGMEventMapper.swift`
- Modify: `GSMSKit/Sources/GSMSData/LibGM/LibGMBackend.swift` (`extension LibGMBackend: MediaBackend`)
- Modify: `GSMSKit/Sources/GSMSData/LibGM/LibGMBackend+Messaging.swift`
- Create: `GSMSKit/Sources/GSMSData/Cache/MediaCacheStore.swift`
- Modify: `GSMSKit/Tests/GSMSKitTests/LibGMEventMapperTests.swift`
- Create: `GSMSKit/Tests/GSMSKitTests/MediaCacheStoreTests.swift`

**Interfaces:**
- Consumes: `Attachment`, `OutgoingAttachment`, `MessageReaction`, `ReactionAction`, `MediaBackend` (`GSMSDomain`)
- Produces:
  - `LibGMBackend: MediaBackend` (`downloadMedia`, `requestFullSizeImage`, `sendReaction`, `deleteMessage`, plus `sendMessage(_:)` supporting multi-attachment `uploadMedia` + `Client_SendMessageRequest`)
  - `MediaCacheStore` (`actor`: `init(directoryURL:maxBytes:)`, `cachedURL(forKey:fileExtension:) -> URL?`, `store(data:forKey:fileExtension:) throws -> URL`, `clear() throws`, enforcing `0o700` dir / `0o600` file permissions and LRU eviction at `maxBytes = 250 * 1024 * 1024`)

- [ ] **Step 1: Add failing tests for `MediaTypes` M4A mapping, `LibGMEventMapper` attachments/reactions/deletes, and `MediaCacheStore`**

Verify:
- `MediaTypes.formatFor(mimeType: "audio/mp4") == .audioMp4` and `extensionFor(format: .audioMp4) == "m4a"`.
- `LibGMEventMapper.mapMessage` maps `Conversations_MediaContent` (inline, full, thumbnail requiring full-size request, dimensions), `Conversations_ReactionEntry` (built-in emoji enums & `.custom` unicode), and `.outgoingDeleted` (23) / `.incomingDeleted` (117) / `.messageDeleted` (300) as `isTombstone == true`.
- `MediaCacheStore` saves decrypted bytes with `0o600` permissions under a `0o700` dir, returns playable/previewable file URL with extension, and prunes oldest files when exceeding `maxBytes` (`250` bytes in unit test).

- [ ] **Step 2: Run package tests to observe failures**

Run: `swift test --package-path GSMSKit/Vendor/swift-gmessages && swift test --package-path GSMSKit`  
Expected: FAIL (`formatFor("audio/mp4") == .audioUnspecified`, missing `attachments`/`reactions`/`MediaCacheStore`).

- [ ] **Step 3: Implement `MediaTypes` patch, `LibGMEventMapper` media/reactions/delete mapping, `LibGMBackend` `MediaBackend`, and `MediaCacheStore`**

Note: In `LibGMBackend+Messaging.swift`, keep empty `text` legal when `!request.attachments.isEmpty`; upload attachments sequentially (preserves order cleanly via `client.uploadMedia`), build `Conversations_MessageInfo` array, and send via `client.sendMessage(_ request: Client_SendMessageRequest)`.

- [ ] **Step 4: Verify `swiftlint --strict`, `swift-gmessages`, and `GSMSKit` pass**

Run: `swiftlint --strict && swift test --package-path GSMSKit/Vendor/swift-gmessages && swift test --package-path GSMSKit`  
Expected: 0 lint violations, 100% pass across all tests.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit
git commit -m "feat(data): implement LibGM media/reaction/delete adapters and bounded MediaCacheStore"
```

---

### Task 3: `AppPreferences`, `MessagesBackend` Expansion, `FakeBackend` Media/Reactions & `ChatStore` Phase 2 State

**Files:**
- Modify: `GSMSKit/Sources/GSMSDomain/MessagesBackend.swift` (include `MediaBackend` in `MessagesBackend` typealias)
- Create: `GSMS/Store/AppPreferences.swift`
- Modify: `GSMS/Fake/FakeBackend.swift`
- Modify: `GSMS/Fake/FakeBackend+DemoData.swift`
- Modify: `GSMSTests/Features/SignInFlowTests.swift` (update `MockPairingBackend` conformance)
- Modify: `GSMS/Store/TimelineModel.swift` (attachment cache index, optimistic reactions & message removal)
- Modify: `GSMS/Store/DraftsModel.swift` (`attachments: [OutgoingAttachment]` per draft)
- Modify: `GSMS/Store/ChatStore.swift`, `GSMS/Store/ChatStore+Actions.swift`, `GSMS/Store/ChatStore+Events.swift`
- Create: `GSMSTests/Store/Phase2StoreTests.swift`

**Interfaces:**
- Produces:
  - `AppPreferences` (`@MainActor @Observable`: `appearanceMode`, `messageDensity`, `fontScale`, `showLinkPreviews`, `autoCopyOTP`, `autoCopyOTPWhileFrontmost`, `otpClipboardClearDelaySeconds`, `showMenuBarItem`, `globalHotKeyEnabled`, `hideWindowOnClose`, `soundOnNotification`)
  - `ChatStore` actions: `loadAttachmentURL(for:attachment:)`, `toggleReaction(_:on:)`, `deleteMessage(_:)`, `forwardMessage(_:to:)`, `sendQuickReply(text:to:)`, `searchQueryInConversation` helpers, `latestOTP` + `copyOTPToPasteboard(_:)`

- [ ] **Step 1: Write failing unit tests in `Phase2StoreTests.swift`**

Verify:
- `AppPreferences` persists changes across instances using an ephemeral `UserDefaults(suiteName:)` and resets cleanly.
- `ChatStore.toggleReaction` optimistically adds/removes `"❤️"` on a `Message` and reconciles `FakeBackend.sendReaction` / `.message` echo.
- `ChatStore.deleteMessage` removes message locally and calls `FakeBackend.deleteMessage`.
- Incoming live message with OTP code triggers `latestOTP` and respects `autoCopyOTP` / `autoCopyOTPWhileFrontmost`, NEVER copying when `isOld == true`, `isOutgoing == true`, or muted/archived!
- `DraftsModel` stores, removes, and clears outgoing attachments independently per conversation.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'AppPreferences'` / missing `MediaBackend` methods).

- [ ] **Step 3: Expand `MessagesBackend`, add `AppPreferences`, upgrade `FakeBackend` + Stores (`DraftsModel`, `TimelineModel`, `ChatStore`), and update `MockPairingBackend`**

Guard pasteboard OTP writes behind a `PasteboardWriting` protocol in `ChatStore` so `Phase2StoreTests` verifies auto-copy and auto-clear timers without mutating the developer's system clipboard! Keep file/class sizes under SwiftLint 250-line cap by adding `GSMS/Store/ChatStore+Phase2Actions.swift` if needed.

- [ ] **Step 4: Verify `swiftlint --strict`, `GSMSKit`, and `GSMSTests` pass**

Run: `swiftlint --strict && swift test --package-path GSMSKit && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all tests pass.

- [ ] **Step 5: Commit**

```bash
git add GSMSKit GSMS GSMSTests
git commit -m "feat(store): add AppPreferences, OTP auto-copy guard, media/reaction state, and FakeBackend demos"
```

---

### Task 4: Inline Notification Quick Reply, Mark Read & Dynamic OTP Action (`GSMS-502`, `GSMS-503`)

**Files:**
- Modify: `GSMS/App/SystemNotifier.swift`
- Modify: `GSMS/App/GSMSApp.swift` (wire `SystemNotifier` quick-reply, mark-read, and copy-code callbacks + `AppPreferences`)
- Create: `GSMS/Features/Workspace/OTPToastBanner.swift`
- Modify: `GSMS/Features/Workspace/MainWorkspaceView.swift` (overlay `OTPToastBanner`)
- Modify: `GSMSTests/App/SystemNotifierTests.swift`

**Interfaces:**
- Consumes: `OTPDetector`, `NotificationCandidate` (`otpCode: String?`), `ChatStore.sendQuickReply`, `ChatStore.markConversationReadIfNeeded`
- Produces:
  - `SystemNotifier` categories `GSMS_MESSAGE` (`Reply` `UNTextInputNotificationAction`, `Mark as Read` `UNNotificationAction`) and `GSMS_MESSAGE_OTP` (adds `"Copy Code"` `UNNotificationAction`), plus `handleAction(identifier:userInfo:inputText:)` testable method.

- [ ] **Step 1: Add failing tests in `SystemNotifierTests.swift`**

Verify:
- When `NotificationCandidate.otpCode == "482910"`, delivered `UNNotificationRequest` uses `categoryIdentifier == SystemNotifier.otpCategoryID`, `userInfo["otpCode"] == "482910"`, and registered categories include `"GSMS_COPY_OTP"` & `"GSMS_REPLY"` & `"GSMS_MARK_READ"`.
- `handleAction` routes `"GSMS_REPLY"` text without calling `onSelectConversation`, routes `"GSMS_MARK_READ"`, and copies `"482910"` via injected pasteboard handler on `"GSMS_COPY_OTP"`.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`extra argument 'otpCode'` / missing `otpCategoryID`).

- [ ] **Step 3: Implement Quick Reply, Mark Read, dynamic OTP Copy action in `SystemNotifier`, `OTPToastBanner`, and wire into `GSMSApp` + `MainWorkspaceView`**

Ensure sound obeys `AppPreferences.soundOnNotification` (`content.sound = soundEnabled ? .default : nil`) and logs never print `otpCode` or reply text!

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/App/SystemNotifier.swift GSMS/App/GSMSApp.swift GSMS/Features/Workspace GSMSTests/App/SystemNotifierTests.swift
git commit -m "feat(notifications): add banner quick reply, mark-as-read, and dynamic OTP copy action"
```

---

### Task 5: Inline Media Bubbles, Encrypted Download, Quick Look, Audio Playback & Drag-Out (`GSMS-401`)

**Files:**
- Create: `GSMS/Shared/QuickLookCoordinator.swift`
- Create: `GSMS/Features/Timeline/AttachmentBubbleView.swift`
- Create: `GSMS/Features/Timeline/AudioPlayerBubbleView.swift`
- Modify: `GSMS/Features/Timeline/MessageBubbleView.swift`
- Modify: `GSMS/Features/Timeline/TimelineView.swift`
- Create: `GSMSTests/Features/AttachmentPresentationTests.swift`

**Interfaces:**
- Consumes: `Attachment`, `ChatStore.loadAttachmentURL(for:attachment:)`, `ChatStore.requestFullSizeImage`
- Produces:
  - `QuickLookCoordinator`: `@MainActor final class` conforming to `QLPreviewPanelDataSource`, `QLPreviewPanelDelegate`, opening macOS Quick Look for `[URL]` + title without blocking main thread.
  - `AttachmentPresentation.displaySubtitle(for:) -> String` & bounded aspect ratio sizing `AttachmentPresentation.fittingSize(width:height:maxWidth:maxHeight:) -> CGSize`.

- [ ] **Step 1: Add failing tests in `AttachmentPresentationTests.swift`**

Verify:
- `AttachmentPresentation.fittingSize(width:height:maxWidth:maxHeight:)` preserves aspect ratio cleanly (`1600x800` -> `320x160` inside `320x280`, handles missing/zero dimensions with safe default).
- `AttachmentPresentation.displaySubtitle(for:)` formats human-readable byte counts (`ByteCountFormatter`) and attachment filenames cleanly.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'AttachmentPresentation'`).

- [ ] **Step 3: Implement `QuickLookCoordinator`, `AttachmentBubbleView`, `AudioPlayerBubbleView`, and integrate into `MessageBubbleView` + `TimelineView`**

Include:
- Lazy async attachment download/decryption into `MediaCacheStore` via `.task(id: attachment.id)`.
- Image rendering (`NSImage(contentsOf: url)` off-main decode or SwiftUI `Image(nsImage:)`), tap to open `QLPreviewPanel`, `"Load Full Size"` badge if `.remote(..., needsFullSizeRequest: true)`, `.draggable(url)` for Finder drag-out, and Save button via `NSSavePanel`.
- Audio player (`AVAudioPlayer`) with play/pause + progress scrubber cleanly cleaning up `Timer` on disappear.

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/Shared GSMS/Features/Timeline GSMSTests/Features/AttachmentPresentationTests.swift
git commit -m "feat(media): add encrypted attachment playback, Quick Look, audio player, and drag-out"
```

---

### Task 6: Composer Attachments (`NSOpenPanel`, Drag/Drop, `⌘V` Images) & Voice Notes (`GSMS-402`)

**Files:**
- Create: `GSMS/Features/Composer/AttachmentDraftChip.swift`
- Create: `GSMS/Features/Composer/VoiceRecorderService.swift`
- Create: `GSMS/Features/Composer/VoiceRecorderBar.swift`
- Modify: `GSMS/Features/Composer/ComposerTextView.swift` (override `paste(_:)` for images/files on `NSPasteboard`)
- Modify: `GSMS/Features/Composer/ComposerView.swift` (`+`/paperclip picker, mic toggle, attachment strip, `.onDrop` files/images)
- Modify: `GSMS/Features/Timeline/TimelineView.swift` (accept `.onDrop` onto timeline into active conversation draft)
- Create: `GSMSTests/Features/ComposerAttachmentsTests.swift`

**Interfaces:**
- Consumes: `DraftsModel`, `OutgoingAttachment`, `ChatStore.sendCurrentDraft`
- Produces:
  - `ComposerAttachmentLoader.load(fromPasteboard:)`, `.load(fromURLs:)` converting `NSImage` -> PNG `OutgoingAttachment` and validating file URLs cleanly (max 100 MB guard, MIME detection via `UTType`).
  - `VoiceRecorderService` (`AVAudioRecorder` AAC `.m4a`, normalized metering `levels: [Float]`, elapsed duration, safe cancel/stop cleanup of temp files).

- [ ] **Step 1: Add failing tests in `ComposerAttachmentsTests.swift`**

Verify:
- `ComposerAttachmentLoader.fromURL(_:)` maps `.png`/`.m4a`/`.pdf` files to valid MIME types & `MediaKind`, rejecting non-existent files or files exceeding size cap with a clear user error.
- `ComposerAttachmentLoader.fromImageData(_:)` converts PNG/TIFF image data cleanly into `OutgoingAttachment` with `image/png`.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'ComposerAttachmentLoader'`).

- [ ] **Step 3: Implement `ComposerAttachmentLoader`, `VoiceRecorderService`, `VoiceRecorderBar`, `AttachmentDraftChip`, `paste(_:)` in `ComposerTextView`, and wire `ComposerView` + `TimelineView` drop target**

Ensure `ComposerTextView.paste(_:)` checks `NSPasteboard.general` for images/file URLs first (calling `onPasteAttachments`) and falls back to `super.paste(sender)` for plain text so copying/pasting text stays completely native! Note mic permission denial in `VoiceRecorderService` surfaces an actionable inline error message instead of crashing.

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/Features/Composer GSMS/Features/Timeline/TimelineView.swift GSMSTests/Features/ComposerAttachmentsTests.swift
git commit -m "feat(composer): add file picker, drag-and-drop, image paste, and AAC voice notes"
```

---

### Task 7: Reactions, Safe Link Previews (`LPMetadataProvider`), Forward & Delete (`GSMS-403`)

**Files:**
- Create: `GSMS/Store/LinkMetadataStore.swift`
- Create: `GSMS/Features/Timeline/LinkPreviewCardView.swift`
- Create: `GSMS/Features/Timeline/ReactionPillsView.swift`
- Create: `GSMS/Features/Timeline/ReactionPickerPopover.swift`
- Create: `GSMS/Features/Timeline/ForwardMessageSheet.swift`
- Modify: `GSMS/Features/Timeline/MessageBubbleView.swift`
- Create: `GSMSTests/Features/LinkExtractorTests.swift`

**Interfaces:**
- Consumes: `MessageReaction`, `AppPreferences.showLinkPreviews`, `ChatStore.toggleReaction`, `ChatStore.deleteMessage`, `ChatStore.forwardMessage`
- Produces:
  - `LinkMetadataStore.extractFirstHTTPSURL(from:) -> URL?` (uses `NSDataDetector`, strictly `http`/`https`, ignores local/file/javascript URLs) + LRU cache over `LPMetadataProvider`.
  - Reaction pills + quick emoji bar (`❤️`, `👍`, `👎`, `😂`, `😮`, `😢`) + custom emoji trigger, Forward destination conversation sheet, Delete message action.

- [ ] **Step 1: Add failing tests in `LinkExtractorTests.swift`**

Verify:
- `LinkMetadataStore.extractFirstHTTPSURL(from:)` extracts `https://developer.apple.com/macos` from `"Check https://developer.apple.com/macos! Thanks"` (stripping trailing punctuation cleanly), rejects `file:///etc/passwd` and `javascript:alert(1)`, and returns `nil` when `enabled == false`.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'LinkMetadataStore'`).

- [ ] **Step 3: Implement `LinkMetadataStore`, `LinkPreviewCardView`, `ReactionPillsView`, `ReactionPickerPopover`, `ForwardMessageSheet`, and wire into `MessageBubbleView`**

Bind reaction trigger both via context menu (`"React…"`) and subtle hover action on bubbles; render grouped reaction pills below the bubble highlighting reactions containing the current conversation's outgoing `participantID`!

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/Store/LinkMetadataStore.swift GSMS/Features/Timeline GSMSTests/Features/LinkExtractorTests.swift
git commit -m "feat(chat): add emoji reactions, opt-in link previews, forwarding, and message deletion"
```

---

### Task 8: `⌘K` Quick Switcher, `⌘1`–`⌘9` Thread Hotkeys & `⌘F` In-Thread Search (`GSMS-601`)

**Files:**
- Create: `GSMS/Features/Navigation/QuickSwitcherModal.swift`
- Modify: `GSMS/Features/Timeline/TimelineView.swift` (collapsible `⌘F` find bar + match counter + next/prev `ScrollViewProxy` jump + highlight)
- Modify: `GSMS/Features/Workspace/MainWorkspaceView.swift` (overlay `QuickSwitcherModal`, manage `isPresentingQuickSwitcher` & `isSearchingTimeline`)
- Modify: `GSMS/Store/ChatStore.swift` (UI navigation flags `isPresentingQuickSwitcher`, `isPresentingTimelineSearch`)
- Modify: `GSMS/App/GSMSApp.swift` (`⌘K`, `⌘F`, `⌘G`, `⇧⌘G`, and `⌘1`–`⌘9` commands)
- Create: `GSMSTests/Features/QuickSwitcherTests.swift`

**Interfaces:**
- Produces:
  - `QuickSwitcherFilter.rank(conversations:contacts:query:) -> [QuickSwitcherDestination]` (orders unread/pinned/fuzzy title & phone matches cleanly for `⌘K`).
  - `TimelineSearch.matchingMessageIDs(in:query:) -> [MessageID]` (case/diacritic-insensitive search across body & attachment filenames).

- [ ] **Step 1: Add failing tests in `QuickSwitcherTests.swift`**

Verify:
- `QuickSwitcherFilter.rank` prioritizes matching conversation titles over matching phone-number-only contacts and avoids duplicate entries when a contact already matches an existing 1:1 thread.
- `TimelineSearch.matchingMessageIDs` matches both message body text and `Attachment.fileName` case-insensitively in chronological order.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'QuickSwitcherFilter'` / `'TimelineSearch'`).

- [ ] **Step 3: Implement `QuickSwitcherModal`, `TimelineSearch` find bar in `TimelineView`, `⌘K`/`⌘F`/`⌘1`–`⌘9` shortcuts in `GSMSApp` + `MainWorkspaceView`**

Ensure `⌘1`–`⌘9` safely bounds-check against `store.conversationsModel.filtered` and focuses the selected conversation cleanly.

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/Features/Navigation GSMS/Features/Timeline/TimelineView.swift GSMS/Features/Workspace/MainWorkspaceView.swift GSMS/Store/ChatStore.swift GSMS/App/GSMSApp.swift GSMSTests/Features/QuickSwitcherTests.swift
git commit -m "feat(nav): add Quick Switcher (Cmd+K), Cmd+1..9 thread shortcuts, and in-thread search (Cmd+F)"
```

---

### Task 9: Menu Bar (`NSStatusItem`) Popover & Global Hotkey (`⌘⇧M`) (`GSMS-602`)

**Files:**
- Create: `GSMS/App/MenuBarController.swift`
- Create: `GSMS/App/GlobalHotKeyManager.swift`
- Create: `GSMS/Features/MenuBar/MenuBarPopoverView.swift`
- Modify: `GSMS/App/AppDelegate.swift` & `GSMS/App/GSMSApp.swift` (bind Menu Bar + `GlobalHotKeyManager` to `AppPreferences.showMenuBarItem` and `globalHotKeyEnabled`)
- Create: `GSMSTests/App/MenuBarStateTests.swift`

**Interfaces:**
- Produces:
  - `MenuBarController`: manages `NSStatusBar.system.statusItem` visibility, badge indicator for `totalUnreadCount`, and `NSPopover` presenting `MenuBarPopoverView` (unread summary, quick reply, recent OTP copy pill, `"Open GSMS"`).
  - `GlobalHotKeyManager`: Carbon `RegisterEventHotKey` wrapper (`⌘⇧M` default, safe unregister on deinit / preference toggle, no-op in `isTestHost`).

- [ ] **Step 1: Add failing tests in `MenuBarStateTests.swift`**

Verify:
- `MenuBarBadgeFormatter.statusTitle(unreadCount:)` returns `nil` when `0`, `"3"` / `"99+"` when positive, and accessible label `"GSMS: 3 unread messages"`.
- Toggling `AppPreferences.showMenuBarItem = false` detaches status item controller state cleanly via protocol/mock.

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'MenuBarBadgeFormatter'`).

- [ ] **Step 3: Implement `MenuBarController`, `GlobalHotKeyManager`, `MenuBarPopoverView`, and wire into `AppDelegate` & `GSMSApp`**

Ensure all Carbon C callback bridges stay isolated cleanly inside `GlobalHotKeyManager` (`@MainActor` hop via `Task`) with zero `OSLog` PII and automatic teardown on `applicationWillTerminate`! Guard status item / hotkey registration with `!isTestHost`.

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/App GSMS/Features/MenuBar GSMSTests/App/MenuBarStateTests.swift
git commit -m "feat(menubar): add NSStatusItem unread popover and Cmd+Shift+M global hotkey"
```

---

### Task 10: Native Settings Window (`⌘,`), Appearance, Density, Zoom & Connection Diagnostics (`GSMS-603`)

**Files:**
- Create: `GSMS/Features/Settings/SettingsView.swift`
- Create: `GSMS/Features/Settings/DiagnosticsFormatter.swift`
- Modify: `GSMS/App/AppDelegate.swift` (honor `AppPreferences.hideWindowOnClose`)
- Modify: `GSMS/App/GSMSApp.swift` (`Settings { SettingsView(...) }`, `.preferredColorScheme`, `⌘+`/`⌘-`/`⌘0` font zoom commands)
- Modify: `GSMS/Features/Timeline/MessageBubbleView.swift` & `GSMS/Features/Sidebar/ConversationRowView.swift` (respect `fontScale` and `messageDensity`)
- Create: `GSMSTests/Features/DiagnosticsFormatterTests.swift`

**Interfaces:**
- Produces:
  - `SettingsView` with 5 native macOS `TabView` tabs (`General`, `Appearance`, `Notifications & OTP`, `Account`, `Diagnostics`).
  - `DiagnosticsFormatter.redactedSummary(health:simCards:conversationCount:messageCount:)` passing everything through `Redaction.scrub(_:)` and emitting zero phone numbers or tokens!

- [ ] **Step 1: Add failing tests in `DiagnosticsFormatterTests.swift`**

Verify:
- `DiagnosticsFormatter.redactedSummary` includes connection status, SIM count, cached thread count, OS/app version, and contains ZERO phone numbers (`+1555...`), cookies (`SAPISID`), or message text even if raw error fields held sensitive substrings!

- [ ] **Step 2: Run `GSMSTests` to verify failure**

Run: `xcodegen generate && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: FAIL (`cannot find 'DiagnosticsFormatter'`).

- [ ] **Step 3: Implement `SettingsView`, `DiagnosticsFormatter`, Appearance/Density/Zoom scaling, and wire `Settings` scene into `GSMSApp`**

Implement Launch at Login via `ServiceManagement.SMAppService.mainApp` wrapped gracefully so unsigned local debug builds display status safely without crashing if registration isn't available!

- [ ] **Step 4: Run `swiftlint --strict` and `GSMSTests`**

Run: `swiftlint --strict && xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS'`  
Expected: 0 violations, all `GSMSTests` pass.

- [ ] **Step 5: Commit**

```bash
git add GSMS/Features/Settings GSMS/Features/Timeline/MessageBubbleView.swift GSMS/Features/Sidebar/ConversationRowView.swift GSMS/App GSMSTests/Features/DiagnosticsFormatterTests.swift
git commit -m "feat(settings): add native Settings window (Cmd+,), theme/density/zoom, and redacted diagnostics"
```

---

### Task 11: Phase 2 Hardening, Deferred Phase 1 Polishes & Full Whole-Branch Review

**Files:**
- Modify: `GSMSKit/Sources/GSMSData/LibGM/LibGMBackend+Messaging.swift` (guard empty cursor / `!mapped.isEmpty` at oldest page)
- Modify: `GSMSKit/Sources/GSMSData/Contacts/MacContactsResolver.swift` (run synchronous `CNContactStore` enumeration on `Task.detached(priority: .utility)` and deduplicate multi-label IDs cleanly)
- Modify: `GSMS/Features/NewConversation/NewConversationSheet.swift` & `GSMS/Features/Timeline/MessageBubbleView.swift` (allow `>= 5` digit SMS short codes + `"Quoted message"` fallback placeholder when older target isn't paginated yet)
- Create/Modify: `GSMSTests/App/AppDelegateLifecycleTests.swift` (test close-to-hide vs quit termination semantics cleanly)

- [ ] **Step 1: Write failing tests covering the deferred Phase 1 polish regressions & `AppDelegate` close/quit semantics**

Verify empty cursor handling, `>= 5` short code acceptance in `NewConversation` validation helper, `"Quoted message"` placeholder, and `AppDelegate` `windowShouldClose` behavior.

- [ ] **Step 2: Run `GSMSKit` and `GSMSTests` to verify failures**

- [ ] **Step 3: Implement fixes cleanly and run complete verification chain**

Run:
```bash
xcodegen generate && \
swiftlint --strict && \
swift test --package-path GSMSKit/Vendor/swift-gmessages && \
swift test --package-path GSMSKit && \
xcodebuild test -project GSMS.xcodeproj -scheme GSMS -only-testing:GSMSTests -destination 'platform=macOS' -derivedDataPath .build/DerivedData
```
Expected: 0 lint violations, 100% pass across all SwiftPM packages & `GSMSTests`, followed by final whole-branch code review (`master..HEAD`) on `feat/phase2-power-user`.

- [ ] **Step 4: Commit**

```bash
git add GSMSKit GSMS GSMSTests
git commit -m "chore(phase2): finalize hardening, short-code support, detached contacts scan, and lifecycle tests"
```
