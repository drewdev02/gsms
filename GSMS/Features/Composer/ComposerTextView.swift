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
    let placeholder: String
    let onSubmit: () -> Void
    var onPasteAttachments: (([OutgoingAttachment], [String]) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, lastConversationID: conversationID)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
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
        textView.font = NSFont.preferredFont(forTextStyle: .body)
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
        textView.setAccessibilityLabel(placeholder)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? SubmitInterceptingTextView else { return }
        textView.onSubmit = onSubmit
        textView.onPasteAttachments = onPasteAttachments
        textView.setAccessibilityLabel(placeholder)
        context.coordinator.textBinding = $text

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
            scrollView.invalidateIntrinsicContentSize()
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView scrollView: NSScrollView,
        context: Context
    ) -> CGSize? {
        guard let textView = scrollView.documentView as? NSTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return nil
        }

        let width = max(120, proposal.width ?? 360)
        let horizontalInset = textView.textContainerInset.width * 2
        textContainer.containerSize = NSSize(
            width: max(40, width - horizontalInset),
            height: .greatestFiniteMagnitude
        )
        layoutManager.ensureLayout(for: textContainer)
        let usedHeight = layoutManager.usedRect(for: textContainer).height
        let lineHeight = layoutManager.defaultLineHeight(
            for: textView.font ?? NSFont.preferredFont(forTextStyle: .body)
        )
        let verticalInset = textView.textContainerInset.height * 2
        let minHeight = ceil(lineHeight + verticalInset)
        let maxHeight = ceil(lineHeight * 6 + verticalInset)
        let clamped = min(max(ceil(usedHeight + verticalInset), minHeight), maxHeight)
        return CGSize(width: width, height: clamped)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var textBinding: Binding<String>
        var lastConversationID: ConversationID
        var isApplyingExternalText = false

        init(text: Binding<String>, lastConversationID: ConversationID) {
            self.textBinding = text
            self.lastConversationID = lastConversationID
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText,
                  let textView = notification.object as? NSTextView else {
                return
            }
            textBinding.wrappedValue = textView.string
            textView.enclosingScrollView?.invalidateIntrinsicContentSize()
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
