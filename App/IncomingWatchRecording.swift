import Foundation

/// A recording downloaded from WebDAV, before it is imported into the
/// recording store.
struct IncomingWatchRecording {
    let recordingID: UUID
    let startedAt: Date
    let duration: TimeInterval
    let temporaryAudioURL: URL
}
