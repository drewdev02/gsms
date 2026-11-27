import GSMSDomain
import SwiftUI

struct ConnectedSpikeView: View {
    let store: ChatStore

    var body: some View {
        VStack(spacing: 0) {
            healthBanner
            conversationList
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    Task { await store.refreshConversations() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isSyncing)

                Button {
                    Task { await store.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "bolt.horizontal.circle")
                }

                Button(role: .destructive) {
                    Task { await store.signOut() }
                } label: {
                    Label("Sign Out & Unpair", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
        .navigationTitle("GSMS — Phase 0 Validation")
    }

    @ViewBuilder
    private var healthBanner: some View {
        switch store.connectionHealth {
        case .connected(let sessionID):
            banner(
                text: "Connected (\(sessionID.prefix(8))...)",
                systemImage: "checkmark.circle.fill",
                tint: .green
            )
        case .connecting, .reconnecting:
            banner(
                text: "Connecting to Google Messages...",
                systemImage: "arrow.triangle.2.circlepath",
                tint: .orange
            )
        case .phoneUnreachable:
            banner(
                text: "Android phone unreachable. Check battery or Wi-Fi/data.",
                systemImage: "iphone.slash",
                tint: .red
            )
        case .sessionExpired:
            banner(
                text: "Session expired. Please sign out and pair again.",
                systemImage: "exclamationmark.triangle.fill",
                tint: .red
            )
        case .disconnected:
            banner(
                text: "Disconnected",
                systemImage: "wifi.slash",
                tint: .secondary
            )
        }
    }

    private var conversationList: some View {
        List(store.conversations) { conversation in
            HStack(spacing: 12) {
                Circle()
                    .fill(conversation.unreadCount > 0 ? Color.accentColor : Color.clear)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(conversation.title)
                            .font(.headline)
                        Text(conversation.isRCS ? "RCS" : "SMS")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                        Spacer()
                        Text(conversation.lastMessageAt, style: .relative)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(conversation.snippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 4)
        }
        .overlay {
            if store.conversations.isEmpty {
                ContentUnavailableView(
                    store.isSyncing ? "Syncing conversations..." : "No conversations loaded",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text(store.errorMessage ?? "Waiting for messages from your phone.")
                )
            }
        }
    }

    private func banner(text: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(text)
                .font(.callout.weight(.medium))
            Spacer()
            if let errorMessage = store.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
