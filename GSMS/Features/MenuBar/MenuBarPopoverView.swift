import GSMSDomain
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var store: ChatStore
    @Bindable var appLock: AppLockController
    let onOpenMainWindow: (ConversationID?) -> Void
    let onClosePopover: () -> Void

    @State private var quickReplyPin = QuickReplyTargetPin()
    @State private var quickReplyText = ""

    private var isPaired: Bool {
        if case .paired = store.pairingPhase {
            return true
        }
        return false
    }

    private var recentConversations: [Conversation] {
        let active = store.conversationsModel.all.filter { !$0.isArchived }
        let sorted = active.sorted { lhs, rhs in
            let lhsUnread = store.conversationsModel.isEffectiveUnread(lhs)
            let rhsUnread = store.conversationsModel.isEffectiveUnread(rhs)
            if lhsUnread != rhsUnread { return lhsUnread }
            return lhs.lastMessageAt > rhs.lastMessageAt
        }
        return Array(sorted.prefix(5))
    }

    /// What a reply would go to if the user hasn't typed or picked anything. This moves as the list reorders.
    private var shownQuickReplyID: ConversationID? {
        store.selectedConversationID ?? recentConversations.first?.id
    }

    private var quickReplyTargetID: ConversationID? {
        quickReplyPin.target(shownID: shownQuickReplyID)
    }

    /// Looked up in all conversations, not just recents, so a pinned conversation that left the list stays valid.
    private var quickReplyTarget: Conversation? {
        guard let quickReplyTargetID else { return nil }
        return store.conversationsModel.all.first { $0.id == quickReplyTargetID }
    }

    private var canSendQuickReply: Bool {
        quickReplyTarget != nil
            && !quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if appLock.isLocked {
                lockedContent
            } else {
                headerRow

                if let detection = store.latestOTP {
                    otpCopyBar(code: detection.code)
                }

                Divider()

                if !isPaired {
                    VStack(spacing: 10) {
                        Text("Pair your Android phone in GSMS to read and reply from the menu bar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Open GSMS") {
                            onOpenMainWindow(nil)
                            onClosePopover()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    conversationList
                    Divider()
                    quickReplySection
                }
            }
        }
        .padding(12)
        .frame(width: 340, height: 390)
    }

    private var lockedContent: some View {
        VStack(spacing: 12) {
            Label("GSMS is Locked", systemImage: "lock.fill")
                .font(.headline)
            Text("Unlock GSMS to view messages and verification codes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Unlock GSMS") {
                onOpenMainWindow(nil)
                onClosePopover()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerRow: some View {
        HStack {
            Label("GSMS", systemImage: "message.fill")
                .font(.headline)
            let unread = store.conversationsModel.totalUnreadCount
            if unread > 0 {
                Text("\(unread) unread")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
            }
            Spacer()
            Button("Open GSMS") {
                onOpenMainWindow(nil)
                onClosePopover()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func otpCopyBar(code: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Color.accentColor)
            Text("OTP \(code)")
                .font(.caption.monospaced().weight(.semibold))
            Spacer()
            Button("Copy OTP") {
                store.copyOTPToPasteboard(code)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.10))
        )
    }

    private var conversationList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(recentConversations) { conv in
                    let isUnread = store.conversationsModel.isEffectiveUnread(conv)
                    Button {
                        onOpenMainWindow(conv.id)
                        onClosePopover()
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(isUnread ? Color.accentColor : Color.clear)
                                .frame(width: 6, height: 6)
                            AvatarView(
                                title: conv.title,
                                hexColor: conv.avatarHexColor,
                                isGroup: conv.isGroup,
                                size: 26,
                                imageData: store.avatarImageData(for: conv)
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(conv.title)
                                    .font(.callout.weight(isUnread ? .semibold : .regular))
                                    .lineLimit(1)
                                Text(conv.snippet)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var quickReplySection: some View {
        if let targetID = quickReplyTargetID {
            let targetName = quickReplyTarget?.title
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Menu(targetName.map { "Reply to \($0)" } ?? "Choose a conversation") {
                        ForEach(recentConversations) { conv in
                            Button(conv.title) {
                                quickReplyPin.choose(conv.id)
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .font(.caption.weight(.semibold))
                    .help("Choose who to reply to")
                    Spacer()
                }

                if targetName == nil {
                    Text("That conversation is no longer available. Choose another to reply.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    TextField("Message", text: $quickReplyText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Message to \(targetName ?? "conversation")")
                        .onChange(of: quickReplyText) { _, newText in
                            quickReplyPin.noteTextChanged(to: newText, shownID: shownQuickReplyID)
                        }
                        .onSubmit { sendQuickReply(to: targetID) }

                    Button {
                        sendQuickReply(to: targetID)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Send quick reply")
                    .help("Send quick reply")
                    .disabled(!canSendQuickReply)
                }
            }
        }
    }

    /// Sends to the target captured now, so a reorder during the send can't redirect the message.
    private func sendQuickReply(to targetID: ConversationID) {
        let draft = quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty, quickReplyTarget != nil else { return }
        quickReplyText = ""
        quickReplyPin.reset()
        Task {
            guard !appLock.isLocked else { return }
            await store.sendQuickReply(text: draft, to: targetID)
        }
    }
}
