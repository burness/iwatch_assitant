import Foundation
import WatchConnectivity
import WristNoteCore

final class PhoneConnectivityService: NSObject, WCSessionDelegate {
    struct IncomingFile {
        let recordingID: UUID
        let startedAt: Date
        let duration: TimeInterval
        let temporaryAudioURL: URL
    }

    var onIncomingFile: ((IncomingFile) -> Void)?
    var onReachabilityChange: ((Bool) -> Void)?

    private var session: WCSession?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        self.session = session
        print("WristNotePhone: activating WCSession")
    }

    func acknowledge(recordingID: UUID) {
        guard let session else { return }
        let payload: [String: Any] = [
            TransferConstants.messageType: TransferConstants.typeRecordingReceived,
            TransferConstants.recordingID: recordingID.uuidString
        ]
        session.transferUserInfo(payload)
        print("WristNotePhone: queued ack for \(recordingID.uuidString)")
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        print("WristNotePhone: session activated state=\(activationState.rawValue) error=\(error?.localizedDescription ?? "nil") paired=\(session.isPaired) watchAppInstalled=\(session.isWatchAppInstalled) reachable=\(session.isReachable)")
        DispatchQueue.main.async { [weak self] in
            self?.onReachabilityChange?(session.isReachable)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        print("WristNotePhone: reachability changed reachable=\(session.isReachable)")
        DispatchQueue.main.async { [weak self] in
            self?.onReachabilityChange?(session.isReachable)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        print("WristNotePhone: watch state changed paired=\(session.isPaired) watchAppInstalled=\(session.isWatchAppInstalled) reachable=\(session.isReachable)")
        DispatchQueue.main.async { [weak self] in
            self?.onReachabilityChange?(session.isReachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let metadata = file.metadata ?? [:]
        let idString = metadata[TransferConstants.recordingID] as? String
            ?? file.fileURL.deletingPathExtension().lastPathComponent
        guard let id = UUID(uuidString: idString) else {
            print("WristNotePhone: received file without valid recordingID")
            return
        }

        let startedAt = (metadata[TransferConstants.startedAt] as? String)
            .flatMap { ISO8601DateFormatter().date(from: $0) }
            ?? Date()
        let duration = (metadata[TransferConstants.duration] as? NSNumber)?.doubleValue ?? 0

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("wristnote-incoming-\(id.uuidString).m4a")
        do {
            if FileManager.default.fileExists(atPath: temporaryURL.path) {
                try FileManager.default.removeItem(at: temporaryURL)
            }
            try FileManager.default.copyItem(at: file.fileURL, to: temporaryURL)
        } catch {
            print("WristNotePhone: failed to copy incoming file: \(error.localizedDescription)")
            return
        }

        let incoming = IncomingFile(
            recordingID: id,
            startedAt: startedAt,
            duration: duration,
            temporaryAudioURL: temporaryURL
        )
        DispatchQueue.main.async { [weak self] in
            print("WristNotePhone: received file for \(id.uuidString), duration=\(duration)")
            self?.onIncomingFile?(incoming)
        }
    }
}
