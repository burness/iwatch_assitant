import Foundation

public enum TransferConstants {
    public static let recordingID = "recordingID"
    public static let startedAt = "startedAt"
    public static let duration = "duration"
    public static let audioFileName = "audioFileName"
    public static let messageType = "type"
    public static let typeRecordingReceived = "recordingReceived"

    public static func metadata(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioFileName: String
    ) -> [String: Any] {
        [
            TransferConstants.recordingID: recordingID.uuidString,
            TransferConstants.startedAt: ISO8601DateFormatter().string(from: startedAt),
            TransferConstants.duration: duration,
            TransferConstants.audioFileName: audioFileName
        ]
    }

    public static func metadata(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval
    ) -> [String: Any] {
        [
            TransferConstants.recordingID: recordingID.uuidString,
            TransferConstants.startedAt: ISO8601DateFormatter().string(from: startedAt),
            TransferConstants.duration: duration
        ]
    }
}

