import SwiftUI

struct VoiceRecorderBar: View {
    let recorder: VoiceRecorderService
    let onCancel: () -> Void
    let onAttach: () -> Void
    let onSend: () -> Void

    var body: some View {
        switch recorder.state {
        case .recording:
            recordingBar
        case .error(let message):
            errorBar(message: message)
        case .idle:
            EmptyView()
        }
    }

    private var recordingBar: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel voice message")
            .help("Cancel voice message")

            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            waveformStrip

            Text(VoiceRecorderService.formattedDuration(recorder.elapsedSeconds))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, alignment: .trailing)

            Button(action: onAttach) {
                Image(systemName: "checkmark.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Attach voice message to draft")
            .help("Attach voice message to draft")

            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send voice message")
            .help("Send voice message")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.red.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.red.opacity(0.25), lineWidth: 1)
        )
    }

    private var waveformStrip: some View {
        let samples = recorder.levels.isEmpty ? [Float](repeating: 0.15, count: 16) : recorder.levels
        return HStack(alignment: .center, spacing: 2) {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(Color.red.opacity(0.8))
                    .frame(width: 3, height: CGFloat(level) * 20)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }

    private func errorBar(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
            Button("Dismiss") {
                recorder.dismissError()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }
}
