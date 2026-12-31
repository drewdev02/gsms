import AVFoundation
import SwiftUI

struct AudioPlayerBubbleView: View {
    let url: URL
    let isOutgoing: Bool
    let fontScale: Double

    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false
    @State private var currentTime: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var progressTimer: Timer?

    var body: some View {
        HStack(spacing: 10) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(isOutgoing ? .white : Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .accessibilityHint("Audio message")
            .help(isPlaying ? "Pause" : "Play")

            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: duration > 0 ? min(currentTime / duration, 1) : 0)
                    .tint(isOutgoing ? .white : Color.accentColor)
                    .frame(width: 150)
                    .accessibilityLabel("Playback position")
                    .accessibilityValue("\(formatDuration(currentTime)) of \(formatDuration(duration))")

                HStack {
                    Text(formatDuration(isPlaying || currentTime > 0 ? currentTime : duration))
                        .font(.scaled(.caption2, by: fontScale).monospacedDigit())
                        .foregroundStyle(isOutgoing ? Color.white : .secondary)
                    Spacer()
                }
            }
        }
        .padding(.vertical, 4)
        .frame(width: 210)
        .task(id: url) {
            preparePlayer()
        }
        .onDisappear {
            stopPlayback()
        }
    }

    private func preparePlayer() {
        stopPlayback()
        if let loaded = try? AVAudioPlayer(contentsOf: url) {
            loaded.prepareToPlay()
            player = loaded
            duration = loaded.duration
        }
    }

    private func togglePlayback() {
        if player == nil {
            preparePlayer()
        }
        guard let player else { return }

        if player.isPlaying {
            player.pause()
            isPlaying = false
            progressTimer?.invalidate()
            progressTimer = nil
        } else {
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    private func startTimer() {
        progressTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            Task { @MainActor in
                guard let player else { return }
                currentTime = player.currentTime
                if !player.isPlaying {
                    isPlaying = false
                    currentTime = 0
                    progressTimer?.invalidate()
                    progressTimer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func stopPlayback() {
        progressTimer?.invalidate()
        progressTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
