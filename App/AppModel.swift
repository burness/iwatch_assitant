import Foundation
import Combine
import UIKit
import WristNoteCore

@MainActor
final class AppModel: ObservableObject {
    let store: RecordingStore
    let connectivity: PhoneConnectivityService
    let localSync: PhoneLocalSyncServer
    private let processor: RecordingProcessor

    @Published private(set) var isPhoneReachable = false
    @Published private(set) var remoteSyncStatus: String?
    private var isFetchingRemote = false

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
        WebDAVSettingsStore.applyDebugLaunchArgumentsIfPresent()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-keepAwake") {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        #endif
        fetchRemoteRecordingsIfNeeded()
    }

    /// iCloud (CloudKit private database) is the primary route. When the
    /// current signing team has no iCloud capability, or iCloud is unavailable
    /// or fails, the configured WebDAV folder is tried as the fallback.
    func fetchRemoteRecordingsIfNeeded() {
        guard !isFetchingRemote else { return }
        isFetchingRemote = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isFetchingRemote = false }
            if RecordingCloudAvailability.hasCloudKitEntitlement {
                await self.fetchCloudRecordings()
            }
            await self.fetchWebDAVRecordings()
        }
    }

    private func fetchCloudRecordings() async {
        do {
            let provider = CloudKitRecordingSyncProvider()
            let pending = try await provider.fetchPending(limit: 20)
            guard !pending.isEmpty else { return }
            let imported = await importRemoteRecordings(pending, sourceName: "iCloud") {
                try await provider.confirmDelivered(recordingID: $0)
            }
            if imported > 0 {
                remoteSyncStatus = "已从 iCloud 导入 \(imported) 条录音"
            }
        } catch {
            remoteSyncStatus = "iCloud 同步失败：\(error.localizedDescription)；将尝试 WebDAV"
        }
    }

    private func fetchWebDAVRecordings() async {
        guard let configuration = WebDAVSettingsStore.loadConfiguration() else { return }
        do {
            let provider = WebDAVRecordingSyncProvider(configuration: configuration)
            let pending = try await provider.fetchPending(limit: 20)
            guard !pending.isEmpty else { return }
            let imported = await importRemoteRecordings(pending, sourceName: "WebDAV") {
                try await provider.confirmDelivered(recordingID: $0)
            }
            if imported > 0 {
                remoteSyncStatus = "已从 WebDAV 导入 \(imported) 条录音"
            }
        } catch {
            remoteSyncStatus = "WebDAV 同步失败：\(error.localizedDescription)"
        }
    }

    private func importRemoteRecordings(
        _ pending: [RemoteRecordingPayload],
        sourceName: String,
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
            if self.handleIncoming(file, acknowledgePhone: false) {
                do {
                    try await confirm(payload.recordingID)
                } catch {
                    self.remoteSyncStatus = "\(sourceName) 记录清理失败：\(error.localizedDescription)"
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
