import AVFoundation
import Combine
import Foundation
import WatchKit
import WristNoteCore

@MainActor
final class WatchRecordingController: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle
        case recording
        case saved
        case permissionDenied
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var pendingCount = 0
    @Published private(set) var isBusy = false
    @Published private(set) var lastSavedID: UUID?

    private let fileManager = FileManager.default
    private let pendingDirectory: URL
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var startedAt: Date?
    private var currentID: UUID?
    private var currentFileName: String?

    override init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        pendingDirectory = base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("PendingRecordings", isDirectory: true)
        super.init()
        try? fileManager.createDirectory(at: pendingDirectory, withIntermediateDirectories: true)
        refreshPendingCount()
    }

    var isRecording: Bool {
        phase == .recording
    }

    func handleActivation() {
        refreshPendingCount()
        if phase == .recording {
            elapsed = recorder?.currentTime ?? elapsed
        }
    }

    func startRecording() async {
        guard !isBusy, phase != .recording else { return }
        isBusy = true
        defer { isBusy = false }

        guard await requestMicrophonePermission() else {
            phase = .permissionDenied
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .spokenAudio, options: [])
            try session.setActive(true)

            let id = UUID()
            let started = Date()
            let fileName = "\(id.uuidString).m4a"
            let url = pendingDirectory.appendingPathComponent(fileName)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 24_000.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                AVEncoderBitRateKey: 64_000
            ]

            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else {
                throw WatchRecordingError.couldNotStart
            }

            self.recorder = recorder
            self.startedAt = started
            self.currentID = id
            self.currentFileName = fileName
            self.elapsed = 0
            self.phase = .recording
            startTimer()
        } catch {
            phase = .failed("无法开始录音。请稍后重试。")
            deactivateAudioSession()
        }
    }

    func stopRecording() {
        guard phase == .recording, let recorder else { return }

        let finalElapsed = recorder.currentTime
        let id = currentID
        let started = startedAt ?? Date()
        let fileName = currentFileName

        recorder.stop()
        timer?.invalidate()
        timer = nil
        self.recorder = nil
        elapsed = finalElapsed
        deactivateAudioSession()

        if let id, let startedAt, let fileName {
            let info = PendingRecordingInfo(
                id: id,
                startedAt: startedAt,
                duration: finalElapsed,
                fileName: fileName
            )
            writeMetadata(info)
            lastSavedID = id
        }

        refreshPendingCount()
        phase = .saved
    }

    func continueToIdle() {
        guard phase == .saved else { return }
        phase = .idle
        elapsed = 0
        startedAt = nil
        currentID = nil
        currentFileName = nil
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .recording else { return }
                self.elapsed = self.recorder?.currentTime ?? self.elapsed
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func writeMetadata(_ info: PendingRecordingInfo) {
        let url = pendingDirectory.appendingPathComponent("\(info.id.uuidString).json")
        if let data = try? JSONEncoder().encode(info) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func refreshPendingCount() {
        let files = (try? fileManager.contentsOfDirectory(
            at: pendingDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        pendingCount = files.filter { $0.pathExtension == "m4a" }.count
    }
}

private enum WatchRecordingError: Error {
    case couldNotStart
}

