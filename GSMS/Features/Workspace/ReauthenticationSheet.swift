import GSMSData
import SwiftUI
import WebKit

/// Google sign-in shown over the workspace while the session renews. Closing it cancels the renewal.
struct ReauthenticationSheet: View {
    let store: ChatStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sign in with Google")
                    .font(.headline)
                Spacer()
                Button("Cancel") {
                    store.cancelReauthentication()
                }
            }
            .padding()
            Divider()
            if let webView = (store.signInFlow.browser as? WebViewSignIn)?.webView {
                ReauthenticationWebView(webView: webView)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 460, minHeight: 620)
    }
}

private struct ReauthenticationWebView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
