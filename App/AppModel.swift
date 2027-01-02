import Foundation
import Combine
import UIKit
import WristNoteCore

@MainActor
final class AppModel: ObservableObject {
    let store: RecordingStore
    private let processor: RecordingProcessor

    @Published private(set) var remoteSyncStatus: String?
    private var isFetchingRemote = false

    init(store: RecordingStore? = nil) {
        let store = store ?? RecordingStore()
        self.store = store
        self.processor = RecordingProcessor(store: store)

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            SampleData.seedIfNeeded(store: store)
        }
        #endif

        WebDAVSettingsStore.applyDebugLaunchArgumentsIfPresent()
        DeepSeekConfiguration.applyDebugLaunchArgumentsIfPresent()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-keepAwake") {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        #endif
        applyRetentionPolicy()
        resumeUnfinished()
        fetchRemoteRecordingsIfNeeded()
    }

    /// Pull recordings uploaded by the Watch to the configured WebDAV folder.
    /// Idempotent: a re-fetched recording with the same ID is not duplicated.
    func fetchRemoteRecordingsIfNeeded() {
        guard !isFetchingRemote,
              let configuration = WebDAVSettingsStore.loadConfiguration()
        else { return }
        isFetchingRemote = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isFetchingRemote = false }
            do {
                let provider = WebDAVRecordingSyncProvider(configuration: configuration)
                let pending = try await provider.fetchPending(limit: 20)
                guard !pending.isEmpty else { return }
                let imported = await importRemoteRecordings(pending) {
                    try await provider.confirmDelivered(recordingID: $0)
                }
                if imported > 0 {
                    remoteSyncStatus = "已从 WebDAV 导入 \(imported) 条录音"
                }
            } catch {
                remoteSyncStatus = "WebDAV 同步失败：\(error.localizedDescription)"
            }
        }
    }

    private func importRemoteRecordings(
        _ pending: [RemoteRecordingPayload],
        confirm: (UUID) async throws -> Void
    ) async -> Int {
        var imported = 0
        for payload in pending {
            let file = IncomingWatchRecording(
                recordingID: payload.recordingID,
                startedAt: payload.startedAt,
                duration: payload.duration,
                temporaryAudioURL: payload.audioURL
            )
            if self.handleIncoming(file) {
                do {
                    try await confirm(payload.recordingID)
                } catch {
                    self.remoteSyncStatus = "WebDAV 记录清理失败：\(error.localizedDescription)"
                }
                imported += 1
            }
        }
        return imported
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
    private func handleIncoming(_ file: IncomingWatchRecording) -> Bool {
        do {
            let recording = try store.importFromWatch(
                recordingID: file.recordingID,
                startedAt: file.startedAt,
                duration: file.duration,
                temporaryAudioURL: file.temporaryAudioURL
            )
            try? FileManager.default.removeItem(at: file.temporaryAudioURL)
            Task { [processor] in
                await processor.process(recordingID: recording.id)
            }
            return true
        } catch {
            return false
        }
    }
}
