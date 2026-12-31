import GSMSDomain
import SwiftUI

struct OTPToastBanner: View {
    @Bindable var store: ChatStore

    var body: some View {
        Group {
            if let banner = store.otpBanner {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)

                    Text(banner.isCopied ? "Code \(banner.code) copied" : "Code \(banner.code)")
                        .font(.caption.weight(.medium))

                    Button(banner.isCopied ? "Copy Again" : "Copy") {
                        store.copyOTPToPasteboard(banner.code)
                    }
                    .buttonStyle(.link)
                    .font(.caption.weight(.semibold))

                    Button {
                        store.dismissOTPBanner()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
                    .help("Dismiss")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 1))
                .shadow(radius: 6, y: 2)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: store.otpBanner) { _, banner in
            guard let banner else { return }
            let message = banner.isCopied ? "Code \(banner.code) copied" : "Code \(banner.code)"
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
