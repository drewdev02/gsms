import GSMSDomain
import SwiftUI

struct OTPToastBanner: View {
    @Bindable var store: ChatStore

    var body: some View {
        if store.otpBannerVisible, let detection = store.latestOTP {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(Color.accentColor)

                Text("Verification code copied: \(detection.code)")
                    .font(.caption.weight(.medium))

                Button("Copy Again") {
                    store.copyOTPToPasteboard(detection.code)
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
}
