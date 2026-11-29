@preconcurrency import AVFoundation
import Foundation
import GSMSDomain
import Observation

@MainActor
@Observable
final class VoiceRecorderService {
    enum State: Equatable {
        case idle
        case recording
        case error(String)
    }

    private(set) var state: State = .idle
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var levels: [Float] = []

    private var recorder: AVAudioRecorder?
    private var outputURL: URL?
    private var startDate: Date?
    private var meterTask: Task<Void, Never>?
    private var isStarting = false

    init() {
        Self.cleanupOrphanedRecordings()
    }

    static func cleanupOrphanedRecordings() {
        let tempDir = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: nil
        ) else { return }
        for file in files where file.lastPathComponent.hasPrefix("gsms-voice-") && file.pathExtension == "m4a" {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func formattedDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func dismissError() {
        if case .error = state {
            state = .idle
        }
    }

    func startRecording() async {
        guard state == .idle, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        let authorized = await ensureMicrophoneAccess()
        guard authorized else {
            state = .error(
                "Microphone access denied. Enable it in System Settings > Privacy & Security > Microphone."
            )
            return
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("gsms-voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]

        do {
            let newRecorder = try AVAudioRecorder(url: tempURL, settings: settings)
            newRecorder.isMeteringEnabled = true
            guard newRecorder.record() else {
                try? FileManager.default.removeItem(at: tempURL)
                state = .error("Could not start audio recording.")
                return
            }

            recorder = newRecorder
            outputURL = tempURL
            startDate = Date()
            elapsedSeconds = 0
            levels = []
            state = .recording
            startMeterLoop()
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            state = .error("Could not initialize voice recorder: \(error.localizedDescription)")
        }
    }

    func stopAndBuildAttachment() -> Result<OutgoingAttachment, ComposerAttachmentError> {
        meterTask?.cancel()
        meterTask = nil
        recorder?.stop()
        recorder = nil

        let recordedURL = outputURL
        cleanupStateOnly()

        guard let recordedURL else {
            return .failure(.unreadableFile)
        }
        defer { try? FileManager.default.removeItem(at: recordedURL) }

        guard let data = try? Data(contentsOf: recordedURL), !data.isEmpty else {
            state = .error("Recorded voice note was empty.")
            return .failure(.unreadableFile)
        }

        let fileName = "Voice-Note-\(Int(Date().timeIntervalSince1970)).m4a"
        return .success(
            OutgoingAttachment(
                fileName: fileName,
                mimeType: "audio/mp4",
                data: data,
                kind: .audio
            )
        )
    }

    func cancelRecording() {
        meterTask?.cancel()
        meterTask = nil
        recorder?.stop()
        recorder = nil
        if let recordedURL = outputURL {
            try? FileManager.default.removeItem(at: recordedURL)
        }
        cleanupStateOnly()
    }

    private func cleanupStateOnly() {
        outputURL = nil
        startDate = nil
        elapsedSeconds = 0
        levels = []
        state = .idle
    }

    private func startMeterLoop() {
        meterTask?.cancel()
        meterTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.state == .recording {
                if let startDate = self.startDate {
                    self.elapsedSeconds = Date().timeIntervalSince(startDate)
                }
                if let activeRecorder = self.recorder {
                    activeRecorder.updateMeters()
                    let decibels = activeRecorder.averagePower(forChannel: 0)
                    let normalized = max(0.08, min(1.0, (decibels + 50) / 50))
                    self.levels = Array((self.levels + [normalized]).suffix(36))
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func ensureMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        @unknown default:
            return false
        }
    }
}
