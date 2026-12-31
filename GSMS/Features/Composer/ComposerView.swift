import AppKit
import GSMSDomain
import SwiftUI
import UniformTypeIdentifiers

struct ComposerView: View {
    @Bindable var store: ChatStore
    let conversation: Conversation

    @State fileprivate var recorder = VoiceRecorderService()
    @State fileprivate var attachmentError: String?
    @State fileprivate var isDropTargeted = false
    @State fileprivate var inputHeight: CGFloat = 32
    fileprivate let sendMethods = ComposerSendMethodMemory.shared

    fileprivate var draft: Draft {
        store.draftsModel.draft(for: conversation.id)
    }

    fileprivate var attachments: [OutgoingAttachment] {
        store.draftsModel.attachments(for: conversation.id)
    }

    fileprivate var sendMethod: ComposerSendMethod {
        sendMethods.method(for: conversation.id)
    }

    /// Only RCS conversations can be forced to RCS; SMS conversations always send as SMS.
    fileprivate var forcesRCS: Bool {
        conversation.isRCS && sendMethod == .rcsOnly
    }

    fileprivate var fontScale: Double {
        store.preferences.fontScale
    }

    fileprivate var canSend: Bool {
        !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    fileprivate var quotedMessage: Message? {
        guard let replyID = draft.replyToMessageID else { return nil }
        return store.timelineModel.messages(for: conversation.id).first { $0.id == replyID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if draft.replyToMessageID != nil {
                ComposerReplyPreviewBar(
                    title: replyHeaderTitle,
                    quotedText: quotedBodyText,
                    fontScale: fontScale
                ) {
                    store.draftsModel.setReply(nil, for: conversation.id)
                    store.scheduleSnapshotSave()
                }
            }

            if !attachments.isEmpty {
                attachmentStrip
            }

            if let attachmentError {
                attachmentErrorBanner(attachmentError)
            }

            if recorder.state != .idle {
                VoiceRecorderBar(
                    recorder: recorder,
                    onCancel: { recorder.cancelRecording() },
                    onAttach: attachVoiceNote,
                    onSend: sendVoiceNoteImmediately
                )
            } else {
                inputRow
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5]))
                    .padding(4)
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            ComposerAttachmentLoader.handleDrop(providers: providers, onLoaded: appendAttachments)
        }
        .onChange(of: conversation.id) { _, _ in
            recorder.cancelRecording()
            attachmentError = nil
        }
        .onDisappear {
            recorder.cancelRecording()
        }
    }

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if store.connectionModel.simCards.count > 1 {
                simSelectorMenu
            }

            if conversation.isRCS {
                sendMethodButton
            }

            Button {
                openAttachmentPicker()
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Attach files")
            .help("Attach files or media")

            inputBox

            Button {
                Task { await recorder.startRecording() }
            } label: {
                Image(systemName: "mic")
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record voice message")
            .help("Record voice message")

            Button {
                submitMessage()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.45))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("Send message")
            .help("Send message")
        }
    }

    private var sendMethodButton: some View {
        let isRCSOnly = sendMethod == .rcsOnly
        return Button {
            sendMethods.setMethod(isRCSOnly ? .automatic : .rcsOnly, for: conversation.id)
        } label: {
            Text(isRCSOnly ? "RCS only" : "Automatic")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(
                        isRCSOnly ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.14)
                    )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Send method")
        .accessibilityValue(isRCSOnly ? "RCS only" : "Automatic")
        .help(
            isRCSOnly
                ? "Always send as RCS. Choose Automatic to let your phone pick RCS or SMS."
                : "Your phone picks RCS or SMS for each message. Choose RCS only to always send as RCS."
        )
    }

    private var inputBox: some View {
        let binding = Binding<String>(
            get: { draft.text },
            set: { newValue in
                let oldValue = draft.text
                store.draftsModel.setText(newValue, for: conversation.id)
                store.scheduleSnapshotSave()
                updateTypingState(from: oldValue, to: newValue)
            }
        )
        let placeholder = forcesRCS ? "RCS Message" : "Text Message"

        return ZStack(alignment: .topLeading) {
            if draft.text.isEmpty {
                Text(placeholder)
                    .font(.scaled(.body, by: fontScale))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 9)
                    .padding(.top, 6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            ComposerTextView(
                conversationID: conversation.id,
                text: binding,
                contentHeight: $inputHeight,
                accessibilityLabel: "Message to \(conversation.title)",
                placeholder: placeholder,
                fontScale: fontScale,
                onSubmit: submitMessage,
                onPasteAttachments: appendAttachments
            )
            .frame(height: inputHeight)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.quaternary, lineWidth: 1)
        )
    }
}

private extension ComposerView {
    var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { item in
                    AttachmentDraftChip(attachment: item) {
                        store.draftsModel.removeAttachment(id: item.id, for: conversation.id)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    func attachmentErrorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button {
                attachmentError = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss attachment error")
            .help("Dismiss attachment error")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    func openAttachmentPicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .audio, .movie, .pdf, .data, .item]
        Task { @MainActor in
            let response: NSApplication.ModalResponse = if let window = NSApp.keyWindow {
                await panel.beginSheetModal(for: window)
            } else {
                await panel.begin()
            }
            guard response == .OK else { return }
            let result = ComposerAttachmentLoader.load(fromURLs: panel.urls)
            appendAttachments(result.attachments, result.errors)
        }
    }

    func appendAttachments(_ items: [OutgoingAttachment], _ errors: [String]) {
        for item in items {
            store.draftsModel.addAttachment(item, for: conversation.id)
        }
        attachmentError = errors.first
    }

    func attachVoiceNote() {
        switch recorder.stopAndBuildAttachment() {
        case .success(let attachment):
            store.draftsModel.addAttachment(attachment, for: conversation.id)
        case .failure(let error):
            attachmentError = error.localizedDescription
        }
    }

    func sendVoiceNoteImmediately() {
        switch recorder.stopAndBuildAttachment() {
        case .success(let attachment):
            let sendRCS = forcesRCS
            let conversationID = conversation.id
            Task {
                await store.dispatchOutgoingMessage(
                    text: "",
                    attachments: [attachment],
                    to: conversationID,
                    replyToMessageID: nil,
                    forceRCS: sendRCS
                )
            }
        case .failure(let error):
            attachmentError = error.localizedDescription
        }
    }

    var simSelectorMenu: some View {
        let activeSIMNumber = draft.selectedSIMNumber
            ?? conversation.simNumber
            ?? store.connectionModel.simCards.first(where: \.isDefault)?.simNumber
        let activeSIM = store.connectionModel.simCards.first { $0.simNumber == activeSIMNumber }
        let activeSIMLabel = activeSIM.map { "SIM \($0.simNumber)" } ?? "SIM"

        return Menu {
            ForEach(store.connectionModel.simCards, id: \.simNumber) { card in
                let isSelected = card.simNumber == activeSIMNumber
                Button {
                    store.draftsModel.setSIM(card.simNumber, for: conversation.id)
                    store.scheduleSnapshotSave()
                } label: {
                    HStack {
                        Text("\(card.carrierName) (SIM \(card.simNumber))")
                        if isSelected {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        } label: {
            Label(activeSIMLabel, systemImage: "simcard")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.secondary.opacity(0.14)))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("SIM card")
        .accessibilityValue(activeSIM?.carrierName ?? activeSIMLabel)
        .help(activeSIM?.carrierName ?? "Select SIM")
    }

    var quotedBodyText: String {
        let body = quotedMessage?.body.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return body.isEmpty ? "Quoted message" : body
    }

    var replyHeaderTitle: String {
        guard let quotedMessage else { return "Replying to message" }
        return quotedMessage.isOutgoing ? "Replying to yourself" : "Replying to \(quotedMessage.senderName)"
    }

    func submitMessage() {
        guard canSend else { return }
        let sendRCS = forcesRCS
        Task {
            await store.sendCurrentDraft(forceRCS: sendRCS)
        }
    }

    func updateTypingState(from oldValue: String, to newValue: String) {
        let wasEmpty = oldValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isEmpty = newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty {
            if !wasEmpty {
                store.notifyTypingIfNeeded(for: conversation.id, isTyping: false)
            }
        } else if newValue != oldValue {
            store.notifyTypingIfNeeded(for: conversation.id, isTyping: true)
        }
    }
}
