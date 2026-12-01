import AppKit
import GSMSData
import SwiftUI
import WebKit

struct SignInPairingView: View {
    @Bindable var flow: SignInFlow
    @State private var showAdvancedDevicePicker = false

    var body: some View {
        VStack(spacing: 20) {
            header

            switch flow.phase {
            case .idle, .opening:
                idleActions
            case .waitingForAuth:
                waitingForAuthView
            case .startingPairing:
                ProgressView("Requesting pairing emoji from your phone...")
            case .pairingEmoji(let emoji, let deviceIndex):
                emojiConfirmationView(emoji: emoji, deviceIndex: deviceIndex)
            case .qrCode(let url):
                qrPairingView(url: url)
            case .connected:
                ProgressView("Connecting to Google Messages...")
            }

            if let errorMessage = flow.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: webSheetBinding) {
            SignInWebSheet(flow: flow)
        }
    }

    private var webSheetBinding: Binding<Bool> {
        Binding(
            get: { flow.browser.presented },
            set: { isPresented in
                if !isPresented {
                    Task { await flow.cancel() }
                }
            }
        )
    }

    private var header: some View {
        VStack(spacing: 8) {
            appIconView
            Text("GSMS")
                .font(.largeTitle.weight(.bold))
            Text("Pair your Android phone with Google Messages natively on macOS.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var appIconView: some View {
        if let iconImage = NSApp?.applicationIconImage {
            Image(nsImage: iconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 84, height: 84)
        } else {
            Image(systemName: "message.badge.waveform.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
        }
    }

    private var idleActions: some View {
        VStack(spacing: 14) {
            Button {
                flow.beginGoogleSignInSession()
            } label: {
                Label("Sign in with Google", systemImage: "person.badge.key.fill")
                    .frame(minWidth: 220)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(flow.phase == .opening)

            Button("Use QR Code instead") {
                flow.beginQRPairing()
            }
            .buttonStyle(.link)

            DisclosureGroup("Multiple Android devices?", isExpanded: $showAdvancedDevicePicker) {
                Picker("Target device index", selection: $flow.deviceIndex) {
                    ForEach(0..<4, id: \.self) { idx in
                        Text("Device \(idx + 1)").tag(idx)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
                .padding(.top, 6)
            }
            .frame(maxWidth: 300)
            .foregroundStyle(.secondary)
            .font(.callout)
        }
    }

    private var waitingForAuthView: some View {
        VStack(spacing: 12) {
            ProgressView("Waiting for Google sign-in...")
            if flow.offerManualConfirm {
                Button("I've signed in") {
                    flow.confirmSignInNow()
                }
                .buttonStyle(.bordered)
            }
            Button("Cancel") {
                Task { await flow.cancel() }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    private func emojiConfirmationView(emoji: String, deviceIndex: Int) -> some View {
        VStack(spacing: 14) {
            Text(emoji)
                .font(.system(size: 72))
                .padding(20)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Confirm this emoji on your Android phone")
                .font(.headline)
            Text("Device slot \(deviceIndex + 1) — Tap the matching emoji in Google Messages.")
                .foregroundStyle(.secondary)
                .font(.callout)
            ProgressView()
                .controlSize(.small)
            HStack(spacing: 12) {
                Button("Try next device") {
                    flow.tryNextDevice()
                }
                .buttonStyle(.bordered)

                Button("Cancel") {
                    Task { await flow.cancel() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func qrPairingView(url: String) -> some View {
        VStack(spacing: 14) {
            QRCodeImage(text: url)
                .frame(width: 220, height: 220)
            Text("Scan with Google Messages on your Android phone")
                .font(.headline)
            HStack(spacing: 12) {
                Button("Refresh QR") {
                    flow.beginQRPairing()
                }
                Button("Back") {
                    Task { await flow.cancel() }
                }
            }
        }
    }
}

private struct SignInWebSheet: View {
    let flow: SignInFlow

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sign in with Google")
                    .font(.headline)
                Spacer()
                if flow.offerManualConfirm {
                    Button("I've signed in") {
                        flow.confirmSignInNow()
                    }
                    .buttonStyle(.bordered)
                }
                Button("Cancel") {
                    Task { await flow.cancel() }
                }
            }
            .padding()
            if let errorMessage = flow.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
            Divider()
            if let webView = (flow.browser as? WebViewSignIn)?.webView {
                WebViewContainer(webView: webView)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 460, minHeight: 620)
    }
}

private struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
