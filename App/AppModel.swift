import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    let store: RecordingStore
    let connectivity: PhoneConnectivityService
    let localSync: PhoneLocalSyncServer
    private let processor: RecordingProcessor

    @Published private(set) var isPhoneReachable = false

    init(store: RecordingStore? = nil) {
        let store = store ?? RecordingStore()
        let connectivity = PhoneConnectivityService()
        let localSync = PhoneLocalSyncServer()
        self.store = store
        self.connectivity = connectivity
        self.localSync = localSync
        self.processor = RecordingProcessor(store: store)

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            SampleData.seedIfNeeded(store: store)
        }
        #endif

        connectivity.onIncomingFile = { [weak self] file in
            Task { @MainActor [weak self] in
                self?.handleIncoming(file)
            }
        }
        connectivity.onReachabilityChange = { [weak self] reachable in
            self?.isPhoneReachable = reachable
        }
        localSync.onIncomingFile = { [weak self] file in
            self?.handleIncoming(file, acknowledgePhone: false) ?? false
        }
        connectivity.activate()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-localSyncAutoStart") {
            localSync.start()
        }
        #endif
        applyRetentionPolicy()
        resumeUnfinished()
    }

    func retry(recordingID: UUID) {
        Task { [processor] in
            await processor.process(recordingID: recordingID)
        }
    }

    func resumeUnfinished() {
        let unfinished = store.recordings.filter {
            $0.state == .transcribing || $0.state == .summarizing
        }
        for recording in unfinished {
            Task { [processor] in
                await processor.processIfNeeded(recordingID: recording.id)
            }
        }
    }

    func toggleAction(recordingID: UUID, actionID: UUID) {
        guard var recording = store.recordings.first(where: { $0.id == recordingID }),
              var summary = recording.summary,
              let index = summary.actions.firstIndex(where: { $0.id == actionID }) else {
            return
        }
        summary.actions[index].isDone.toggle()
        recording.summary = summary
        store.save(recording)
    }

    func rename(recordingID: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var recording = store.recordings.first(where: { $0.id == recordingID }),
              var summary = recording.summary else {
            return
        }
        summary.title = trimmed
        recording.summary = summary
        store.save(recording)
    }

    func deleteAllRecordings() {
        store.deleteAll()
    }

    func applyRetentionPolicy() {
        let days = UserDefaults.standard.object(forKey: "audioRetentionDays") as? Int ?? 30
        guard days > 0 else { return }
        store.purgeExpiredAudio(olderThan: days)
    }

    @discardableResult
    private func handleIncoming(
        _ file: IncomingWatchRecording,
        acknowledgePhone: Bool = true
    ) -> Bool {
        do {
            let recording = try store.importFromWatch(
                recordingID: file.recordingID,
                startedAt: file.startedAt,
                duration: file.duration,
                temporaryAudioURL: file.temporaryAudioURL
            )
            if acknowledgePhone {
                connectivity.acknowledge(recordingID: recording.id)
            }
            try? FileManager.default.removeItem(at: file.temporaryAudioURL)
            Task { [processor] in
                await processor.process(recordingID: recording.id)
            }
            return true
        } catch {
            // No acknowledgement: the watch keeps the file and will retry.
            return false
        }
    }
}
