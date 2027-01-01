import Foundation

/// A recording downloaded from a cloud provider, ready to be imported.
public struct RemoteRecordingPayload: Sendable {
    public let recordingID: UUID
    public let startedAt: Date
    public let duration: TimeInterval
    public let audioURL: URL

    public init(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioURL: URL
    ) {
        self.recordingID = recordingID
        self.startedAt = startedAt
        self.duration = duration
        self.audioURL = audioURL
    }
}

/// A replaceable cloud sync backend. CloudKit and WebDAV both implement this
/// protocol; the recording UI and store never depend on a specific vendor.
public protocol RemoteRecordingSyncProvider: Sendable {
    var displayName: String { get }
    func upload(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioURL: URL
    ) async throws
    func fetchPending(limit: Int) async throws -> [RemoteRecordingPayload]
    func confirmDelivered(recordingID: UUID) async throws
}
