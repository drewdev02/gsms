import GSMSDomain
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var store: ChatStore
    @Bindable var appLock: AppLockController
    let onOpenMainWindow: (ConversationID?) -> Void
    let onClosePopover: () -> Void

    @State private var quickReplyTargetID: ConversationID?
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

    private var activeQuickReplyID: ConversationID? {
        if let quickReplyTargetID,
           recentConversations.contains(where: { $0.id == quickReplyTargetID }) {
            return quickReplyTargetID
        }
        return store.selectedConversationID ?? recentConversations.first?.id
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
                                size: 26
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
        if let targetID = activeQuickReplyID {
            let targetName = recentConversations.first { $0.id == targetID }?.title ?? "Conversation"
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Quick Reply:")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Menu(targetName) {
                        ForEach(recentConversations) { conv in
                            Button(conv.title) {
                                quickReplyTargetID = conv.id
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .font(.caption2)
                }

                HStack(spacing: 6) {
                    TextField("Reply…", text: $quickReplyText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendQuickReply(to: targetID) }

                    Button {
                        sendQuickReply(to: targetID)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .disabled(quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func sendQuickReply(to targetID: ConversationID) {
        let draft = quickReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }
        quickReplyText = ""
        Task {
            guard !appLock.isLocked else { return }
            await store.sendQuickReply(text: draft, to: targetID)
        }
    }
}
