import Foundation

/// A recording received from the Watch, before it is imported into the
/// recording store. Used by both the WatchConnectivity and Wi-Fi receivers.
struct IncomingWatchRecording {
    let recordingID: UUID
    let startedAt: Date
    let duration: TimeInterval
    let temporaryAudioURL: URL
}
