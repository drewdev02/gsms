import SwiftUI

struct TypingIndicatorBubble: View {
    let senderLabel: String
    let fontScale: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseStep = 0

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                if !senderLabel.isEmpty {
                    Text(senderLabel)
                        .font(.scaled(.caption2, by: fontScale))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }

                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(Color.secondary.opacity(dotOpacity(for: index)))
                            .frame(width: 7, height: 7)
                            .scaleEffect(dotScale(for: index))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.quaternary, lineWidth: 0.5)
                )
            }
            Spacer(minLength: 80)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(senderLabel.isEmpty ? "Contact is typing" : "\(senderLabel) is typing")
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(320))
                withAnimation(.easeInOut(duration: 0.25)) {
                    pulseStep = (pulseStep + 1) % 3
                }
            }
        }
    }

    private func dotOpacity(for index: Int) -> Double {
        guard !reduceMotion else { return 0.7 }
        return pulseStep == index ? 0.95 : 0.35
    }

    private func dotScale(for index: Int) -> CGFloat {
        guard !reduceMotion else { return 1.0 }
        return pulseStep == index ? 1.15 : 0.9
    }
}
