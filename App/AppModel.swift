import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    let store: RecordingStore
    let connectivity: PhoneConnectivityService

    @Published private(set) var isPhoneReachable = false

    init(store: RecordingStore? = nil) {
        let store = store ?? RecordingStore()
        let connectivity = PhoneConnectivityService()
        self.store = store
        self.connectivity = connectivity

        connectivity.onIncomingFile = { [weak self] file in
            Task { @MainActor [weak self] in
                self?.handleIncoming(file)
            }
        }
        connectivity.onReachabilityChange = { [weak self] reachable in
            self?.isPhoneReachable = reachable
        }
        connectivity.activate()
    }

    private func handleIncoming(_ file: PhoneConnectivityService.IncomingFile) {
        do {
            let recording = try store.importFromWatch(
                recordingID: file.recordingID,
                startedAt: file.startedAt,
                duration: file.duration,
                temporaryAudioURL: file.temporaryAudioURL
            )
            connectivity.acknowledge(recordingID: recording.id)
            try? FileManager.default.removeItem(at: file.temporaryAudioURL)
        } catch {
            // No acknowledgement: the watch keeps the file and will retry.
        }
    }
}

