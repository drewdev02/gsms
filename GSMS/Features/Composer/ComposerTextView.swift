import AppKit
import GSMSDomain
import SwiftUI

enum ComposerKeyPolicy {
    static func shouldSubmit(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        isComposingMarkedText: Bool
    ) -> Bool {
        guard !isComposingMarkedText else { return false }
        guard keyCode == 36 || keyCode == 76 else { return false }
        let disallowed: NSEvent.ModifierFlags = [.shift, .option, .control, .command]
        return modifiers.isDisjoint(with: disallowed)
    }
}

struct ComposerTextView: NSViewRepresentable {
    let conversationID: ConversationID
    @Binding var text: String
    @Binding var contentHeight: CGFloat
    let accessibilityLabel: String
    let placeholder: String
    let fontScale: Double
    let onSubmit: () -> Void
    var onPasteAttachments: (([OutgoingAttachment], [String]) -> Void)?

    /// Body text at the user's text size. The measured height follows this font.
    static func font(scale: Double) -> NSFont {
        let base = NSFont.preferredFont(forTextStyle: .body).pointSize
        return NSFont.systemFont(ofSize: base * scale)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, height: $contentHeight, lastConversationID: conversationID)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        // Overlay scrollers don't consume width; legacy ones (mouse connected) would make
        // the real text width narrower than the width measured in sizeThatFits.
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = SubmitInterceptingTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.drawsBackground = false
        textView.font = Self.font(scale: fontScale)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: 300,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.string = text
        textView.onSubmit = onSubmit
        textView.onPasteAttachments = onPasteAttachments
        textView.setAccessibilityLabel(accessibilityLabel)
        textView.setAccessibilityPlaceholderValue(placeholder)

        scrollView.documentView = textView
        scrollView.postsFrameChangedNotifications = true
        context.coordinator.observe(scrollView: scrollView, textView: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? SubmitInterceptingTextView else { return }
        textView.onSubmit = onSubmit
        textView.onPasteAttachments = onPasteAttachments
        textView.setAccessibilityLabel(accessibilityLabel)
        textView.setAccessibilityPlaceholderValue(placeholder)
        context.coordinator.textBinding = $text

        let font = Self.font(scale: fontScale)
        if textView.font?.pointSize != font.pointSize {
            textView.font = font
        }

        let switchedConversation = context.coordinator.lastConversationID != conversationID
        if switchedConversation {
            context.coordinator.lastConversationID = conversationID
            if textView.hasMarkedText() {
                textView.unmarkText()
                textView.inputContext?.discardMarkedText()
            }
            textView.undoManager?.removeAllActions()
        }

        if switchedConversation || (textView.string != text && !textView.hasMarkedText()) {
            context.coordinator.isApplyingExternalText = true
            textView.string = text
            if switchedConversation {
                let end = (text as NSString).length
                textView.setSelectedRange(NSRange(location: end, length: 0))
            }
            context.coordinator.isApplyingExternalText = false
        }
        context.coordinator.heightBinding = $contentHeight
        context.coordinator.scheduleMeasure()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var textBinding: Binding<String>
        var lastConversationID: ConversationID
        var heightBinding: Binding<CGFloat>
        var isApplyingExternalText = false
        /// Typing undo stays apart from the window's undo, which holds actions such as archiving.
        private let typingUndoManager = UndoManager()
        private weak var textView: NSTextView?
        private weak var scrollView: NSScrollView?
        private var measureScheduled = false
        private var frameObserver: NSObjectProtocol?

        init(text: Binding<String>, height: Binding<CGFloat>, lastConversationID: ConversationID) {
            self.textBinding = text
            self.heightBinding = height
            self.lastConversationID = lastConversationID
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            typingUndoManager
        }

        func observe(scrollView: NSScrollView, textView: NSTextView) {
            self.scrollView = scrollView
            self.textView = textView
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleMeasure() }
            }
        }

        /// Measures the real laid-out content and publishes the height (asynchronously,
        /// never from inside a layout pass).
        func scheduleMeasure() {
            guard !measureScheduled else { return }
            measureScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.measureScheduled = false
                self.measure()
            }
        }

        private func measure() {
            guard let textView, let scrollView,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer,
                  scrollView.contentSize.width > 1 else { return }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            let font = textView.font ?? NSFont.preferredFont(forTextStyle: .body)
            let line = layoutManager.defaultLineHeight(for: font)
            let inset = textView.textContainerInset.height * 2
            let minHeight = ceil(line + inset)
            let maxHeight = ceil(line * 6 + inset)
            let target = min(max(ceil(used + inset), minHeight), maxHeight)
            if abs(heightBinding.wrappedValue - target) > 0.5 {
                heightBinding.wrappedValue = target
            }
            textView.scrollRangeToVisible(textView.selectedRange())
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText,
                  let textView = notification.object as? NSTextView else {
                return
            }
            textBinding.wrappedValue = textView.string
            scheduleMeasure()
        }
    }
}

private final class SubmitInterceptingTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onPasteAttachments: (([OutgoingAttachment], [String]) -> Void)?

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff, .fileURL]
    }

    override func paste(_ sender: Any?) {
        if let result = ComposerAttachmentLoader.load(fromPasteboard: .general) {
            onPasteAttachments?(result.attachments, result.errors)
            return
        }
        super.paste(sender)
    }

    override func keyDown(with event: NSEvent) {
        if ComposerKeyPolicy.shouldSubmit(
            keyCode: event.keyCode,
            modifiers: event.modifierFlags,
            isComposingMarkedText: hasMarkedText()
        ) {
            onSubmit?()
            return
        }

        let isNewlineKey = event.keyCode == 36 || event.keyCode == 76
        let hasNewlineModifier = !event.modifierFlags.isDisjoint(with: [.shift, .option])
            && event.modifierFlags.isDisjoint(with: [.command, .control])
        if isNewlineKey && hasNewlineModifier {
            insertNewline(nil)
            return
        }

        super.keyDown(with: event)
    }
}
