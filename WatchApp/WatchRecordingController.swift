import AVFoundation
import Combine
import Foundation
import OSLog
import WatchKit
import WatchConnectivity
import WristNoteCore

@MainActor
final class WatchRecordingController: NSObject, ObservableObject, WCSessionDelegate {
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
    @Published private(set) var isCompanionAppInstalled = false
    @Published private(set) var isReachable = false
    @Published private(set) var transferError: String?

    private let logger = Logger(subsystem: "com.burness.wristnote.watchkitapp", category: "recording")
    private let fileManager = FileManager.default
    private let pendingDirectory: URL
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var startedAt: Date?
    private var currentID: UUID?
    private var currentFileName: String?
    private var session: WCSession?
    private var interruptionObserver: NSObjectProtocol?

    override init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        pendingDirectory = base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("PendingRecordings", isDirectory: true)
        super.init()
        try? fileManager.createDirectory(at: pendingDirectory, withIntermediateDirectories: true)
        recoverInterruptedRecordings()
        refreshPendingCount()
        configureConnectivity()
        observeAudioInterruptions()
    }

    var isRecording: Bool {
        phase == .recording
    }

    var transferStatusText: String {
        if pendingCount == 0 {
            return "iPhone 已收到"
        }
        if !isCompanionAppInstalled {
            return "等待 iPhone 上的腕录 App"
        }
        if let transferError {
            return "传输失败：\(transferError)"
        }
        if isReachable {
            return "正在传给 iPhone…"
        }
        return "已排队，等待连接 iPhone"
    }

    func handleActivation() {
        refreshPendingCount()
        refreshSessionState()
        sendPendingRecordings()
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
            do {
                try session.setCategory(.record, mode: .default, options: [])
            } catch {
                logger.error("setCategory failed: \(error.localizedDescription, privacy: .public)")
                throw WatchRecordingError.audioSession(error.localizedDescription)
            }
            do {
                try session.setActive(true)
            } catch {
                logger.error("setActive failed: \(error.localizedDescription, privacy: .public)")
                throw WatchRecordingError.audioSession(error.localizedDescription)
            }

            let id = UUID()
            let started = Date()
            let fileName = "\(id.uuidString).m4a"
            let url = pendingDirectory.appendingPathComponent(fileName)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]

            let recorder: AVAudioRecorder
            do {
                recorder = try AVAudioRecorder(url: url, settings: settings)
            } catch {
                logger.error("AVAudioRecorder init failed: \(error.localizedDescription, privacy: .public)")
                throw WatchRecordingError.recorder(error.localizedDescription)
            }
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord() else {
                logger.error("prepareToRecord returned false")
                throw WatchRecordingError.recorder("prepareToRecord failed")
            }
            guard recorder.record() else {
                logger.error("record returned false")
                throw WatchRecordingError.recorder("record failed")
            }

            self.recorder = recorder
            self.startedAt = started
            self.currentID = id
            self.currentFileName = fileName
            self.elapsed = 0
            self.phase = .recording
            writeMetadata(PendingRecordingInfo(
                id: id,
                startedAt: started,
                duration: 0,
                fileName: fileName
            ))
            startTimer()
        } catch {
            let message = error.localizedDescription
            logger.error("Failed to start recording: \(message, privacy: .public)")
            print("WristNote recording start failed: \(message)")
            phase = .failed(message.isEmpty ? "无法开始录音。请稍后重试。" : message)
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
        sendPendingRecordings()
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
        pendingCount = loadPendingInfos().filter { info in
            fileManager.fileExists(atPath: pendingDirectory.appendingPathComponent(info.fileName).path)
        }.count
    }

    // MARK: - WatchConnectivity

    private func configureConnectivity() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
        refreshSessionState()
        print("WristNoteWatch: configured WCSession, activationState=\(session.activationState.rawValue)")
    }

    private func refreshSessionState() {
        guard let session else { return }
        isCompanionAppInstalled = session.isCompanionAppInstalled
        isReachable = session.isReachable
    }

    private func loadPendingInfos() -> [PendingRecordingInfo] {
        let files = (try? fileManager.contentsOfDirectory(
            at: pendingDirectory,
            includingPropertiesForKeys: nil
        )) ?? []

        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(PendingRecordingInfo.self, from: data)
            }
            .sorted { $0.startedAt < $1.startedAt }
    }

    private func recoverInterruptedRecordings() {
        let files = (try? fileManager.contentsOfDirectory(
            at: pendingDirectory,
            includingPropertiesForKeys: [.creationDateKey]
        )) ?? []

        for infoURL in files where infoURL.pathExtension == "json" {
            let audioURL = infoURL.deletingPathExtension().appendingPathExtension("m4a")
            guard fileManager.fileExists(atPath: audioURL.path) else {
                try? fileManager.removeItem(at: infoURL)
                continue
            }
            guard var info = loadInfo(from: infoURL),
                  info.duration <= 0,
                  let duration = audioDuration(of: audioURL) else {
                continue
            }
            info.duration = duration
            writeMetadata(info)
        }

        let knownFileNames = Set(loadPendingInfos().map(\.fileName))
        for audioURL in files where audioURL.pathExtension == "m4a" {
            guard !knownFileNames.contains(audioURL.lastPathComponent),
                  let id = UUID(uuidString: audioURL.deletingPathExtension().lastPathComponent) else {
                continue
            }
            let creationDate = (try? audioURL.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            writeMetadata(PendingRecordingInfo(
                id: id,
                startedAt: creationDate,
                duration: audioDuration(of: audioURL) ?? 0,
                fileName: audioURL.lastPathComponent
            ))
        }
    }

    private func audioDuration(of url: URL) -> TimeInterval? {
        guard let audioFile = try? AVAudioFile(forReading: url),
              audioFile.fileFormat.sampleRate > 0 else {
            return nil
        }
        return Double(audioFile.length) / audioFile.fileFormat.sampleRate
    }

    private func loadInfo(from url: URL) -> PendingRecordingInfo? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PendingRecordingInfo.self, from: data)
    }

    private func observeAudioInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: typeValue) == .began else {
                return
            }
            Task { @MainActor [weak self] in
                self?.stopRecording()
            }
        }
    }

    private func sendPendingRecordings() {
        let pendingInfos = loadPendingInfos()
        guard let session, session.activationState == .activated else {
            print("WristNoteWatch: send skipped: session not activated; pending=\(pendingInfos.count)")
            return
        }
        let outstanding = Set(session.outstandingFileTransfers.map {
            $0.file.fileURL.standardizedFileURL
        })

        print("WristNoteWatch: sendPending pending=\(pendingInfos.count) companionInstalled=\(session.isCompanionAppInstalled) reachable=\(session.isReachable) outstanding=\(session.outstandingFileTransfers.count)")

        for info in pendingInfos {
            let audioURL = pendingDirectory.appendingPathComponent(info.fileName).standardizedFileURL
            guard fileManager.fileExists(atPath: audioURL.path), !outstanding.contains(audioURL) else {
                continue
            }
            let metadata = TransferConstants.metadata(
                recordingID: info.id,
                startedAt: info.startedAt,
                duration: info.duration,
                audioFileName: info.fileName
            )
            _ = session.transferFile(audioURL, metadata: metadata)
            print("WristNoteWatch: queued transfer id=\(info.id.uuidString) bytes=\(fileSize(at: audioURL))")
        }
    }

    private func handleAcknowledgment(_ payload: [String: Any]) {
        guard payload[TransferConstants.messageType] as? String == TransferConstants.typeRecordingReceived,
              let idString = payload[TransferConstants.recordingID] as? String,
              let id = UUID(uuidString: idString) else {
            return
        }

        let info = loadPendingInfos().first { $0.id == id }
        try? fileManager.removeItem(at: pendingDirectory.appendingPathComponent(info?.fileName ?? "\(id.uuidString).m4a"))
        try? fileManager.removeItem(at: pendingDirectory.appendingPathComponent("\(id.uuidString).json"))
        transferError = nil
        refreshPendingCount()
        print("WristNoteWatch: iPhone acknowledged id=\(id.uuidString)")
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard error == nil, activationState == .activated else { return }
        Task { @MainActor [weak self] in
            print("WristNoteWatch: session activated state=\(activationState.rawValue)")
            self?.refreshSessionState()
            self?.sendPendingRecordings()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor [weak self] in
            self?.handleAcknowledgment(message)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor [weak self] in
            self?.handleAcknowledgment(userInfo)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            print("WristNoteWatch: reachability changed reachable=\(session.isReachable)")
            self?.refreshSessionState()
            self?.sendPendingRecordings()
        }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in
            print("WristNoteWatch: companion app installed changed=\(session.isCompanionAppInstalled)")
            self?.refreshSessionState()
            self?.sendPendingRecordings()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: Error?
    ) {
        // The pending file stays on the watch until the iPhone confirms it was
        // imported. A failed transfer will be retried on the next activation.
        if error != nil {
            Task { @MainActor [weak self] in
                print("WristNoteWatch: transfer finished error=\(error?.localizedDescription ?? "unknown")")
                self?.transferError = error?.localizedDescription
                self?.refreshPendingCount()
            }
        } else {
            print("WristNoteWatch: transfer finished without error; waiting for iPhone acknowledgement")
        }
    }

    private func fileSize(at url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }
}

private enum WatchRecordingError: LocalizedError {
    case audioSession(String)
    case recorder(String)

    var errorDescription: String? {
        switch self {
        case .audioSession:
            return "音频会话不可用，请重试。"
        case .recorder(let detail):
            return "无法开始录音：\(detail)"
        }
    }
}
