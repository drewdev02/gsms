import GSMSDomain
import SwiftUI

struct ConnectionHealthBanner: View {
    let store: ChatStore
    @State private var isConfirmingPairAgain = false

    var body: some View {
        content
            .sheet(isPresented: reauthenticationSheetBinding) {
                ReauthenticationSheet(store: store)
            }
            .confirmationDialog("Pair Again?", isPresented: $isConfirmingPairAgain, titleVisibility: .visible) {
                Button("Delete and Pair Again", role: .destructive) {
                    Task { await store.signOut() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "This deletes the conversations, drafts, pinned conversations and cached media stored on this Mac, "
                        + "and removes this Mac's pairing. Nothing is deleted from your phone."
                )
            }
    }

    @ViewBuilder
    private var content: some View {
        switch store.connectionHealth {
        case .connected:
            if let errorMessage = store.errorMessage {
                bannerView(
                    text: errorMessage,
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    actionTitle: "Dismiss",
                    action: { store.errorMessage = nil }
                )
            }
        case .connecting, .reconnecting:
            bannerView(
                text: "Connecting to Google Messages...",
                systemImage: "arrow.triangle.2.circlepath",
                tint: .orange
            )
        case .phoneUnreachable:
            bannerView(
                text: "Android phone unreachable. Check battery or mobile data.",
                systemImage: "iphone.slash",
                tint: .red,
                actionTitle: "Reconnect",
                action: { Task { await store.reconnect() } }
            )
        case .sessionExpired:
            sessionExpiredBanner
        case .disconnected:
            bannerView(
                text: store.errorMessage ?? "Disconnected from phone.",
                systemImage: "wifi.slash",
                tint: .secondary,
                actionTitle: "Reconnect",
                action: { Task { await store.reconnect() } }
            )
        }
    }

    /// Shows progress while the Google session renews. Local data is kept; Pair Again is the only path that deletes it.
    private var sessionExpiredBanner: some View {
        HStack(spacing: 10) {
            if store.isReauthenticating {
                ProgressView()
                    .controlSize(.small)
                Text("Signing in to Google...")
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                Spacer()
                Button("Cancel") {
                    store.cancelReauthentication()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(store.errorMessage ?? sessionExpiredMessage)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                Spacer()
                if store.canReauthenticateInPlace {
                    Button("Sign In Again") {
                        Task { await store.reauthenticate() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if store.reauthenticationFailed || !store.canReauthenticateInPlace {
                    Button("Pair Again…") {
                        isConfirmingPairAgain = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var sessionExpiredMessage: String {
        store.canReauthenticateInPlace
            ? "Google session expired. Sign in again to restore messaging."
            : "Google session expired. Pair again to restore messaging."
    }

    private var reauthenticationSheetBinding: Binding<Bool> {
        Binding(
            get: { store.isReauthenticating && store.signInFlow.browser.presented },
            set: { isPresented in
                if !isPresented {
                    store.cancelReauthentication()
                }
            }
        )
    }

    private func bannerView(
        text: String,
        systemImage: String,
        tint: Color,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(text)
                .font(.callout.weight(.medium))
                .lineLimit(2)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}
