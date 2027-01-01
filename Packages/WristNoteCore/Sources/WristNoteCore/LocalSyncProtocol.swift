import Foundation

/// Wire format for the Wi-Fi/Direct fallback used when WatchConnectivity is
/// unavailable or its queue is stuck.
///
/// Each recording is sent over one TCP connection:
///
///     <JSON header>\n<exactly header.audioByteCount bytes of m4a audio>
///
/// The receiver answers with an `OK\n` or `ERR\n` line before closing.
public enum LocalSyncProtocol {
    public static let serviceType = "_wristnote._tcp"
    public static let lineDelimiter: UInt8 = 0x0A
    public static let maxHeaderBytes = 4_096
    public static let maxAudioByteCount = 200 * 1024 * 1024
    public static let successLine = Data("OK\n".utf8)
    public static let failureLine = Data("ERR\n".utf8)
}

public struct LocalSyncHeader: Codable, Equatable, Sendable {
    public var recordingID: UUID
    public var startedAt: Date
    public var duration: TimeInterval
    public var audioByteCount: Int

    public init(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioByteCount: Int
    ) {
        self.recordingID = recordingID
        self.startedAt = startedAt
        self.duration = max(0, duration)
        self.audioByteCount = audioByteCount
    }

    public func encodedLine() throws -> Data {
        guard Self.isValidAudioByteCount(audioByteCount) else {
            throw LocalSyncProtocolError.invalidAudioByteCount
        }
        var data = try JSONEncoder().encode(self)
        data.append(LocalSyncProtocol.lineDelimiter)
        guard data.count <= LocalSyncProtocol.maxHeaderBytes else {
            throw LocalSyncProtocolError.headerTooLarge
        }
        return data
    }

    public static func decode(line: Data) throws -> LocalSyncHeader {
        var payload = line
        if payload.last == LocalSyncProtocol.lineDelimiter {
            payload.removeLast()
        }
        guard !payload.isEmpty, payload.count <= LocalSyncProtocol.maxHeaderBytes else {
            throw LocalSyncProtocolError.invalidHeader
        }
        let header = try JSONDecoder().decode(LocalSyncHeader.self, from: payload)
        guard isValidAudioByteCount(header.audioByteCount) else {
            throw LocalSyncProtocolError.invalidAudioByteCount
        }
        return header
    }

    public static func isValidAudioByteCount(_ count: Int) -> Bool {
        count > 0 && count <= LocalSyncProtocol.maxAudioByteCount
    }
}

public enum LocalSyncProtocolError: Error, LocalizedError, Equatable {
    case invalidHeader
    case headerTooLarge
    case invalidAudioByteCount

    public var errorDescription: String? {
        switch self {
        case .invalidHeader:
            return "录音头信息格式不正确"
        case .headerTooLarge:
            return "录音头信息过大"
        case .invalidAudioByteCount:
            return "录音大小无效"
        }
    }
}
