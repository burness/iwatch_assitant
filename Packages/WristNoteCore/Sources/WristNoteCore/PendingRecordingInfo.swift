import Foundation

/// Metadata that travels beside the audio file while it waits on Apple Watch
/// for a connection to the iPhone companion app.
public struct PendingRecordingInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    public var duration: TimeInterval
    public var fileName: String

    public init(id: UUID = UUID(), startedAt: Date = Date(), duration: TimeInterval, fileName: String) {
        self.id = id
        self.startedAt = startedAt
        self.duration = max(0, duration)
        self.fileName = fileName
    }
}

