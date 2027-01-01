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

/// The Bonjour instance name carries the IPv4 address and port. WatchOS has
/// been observed to leave NWConnection stuck in `.preparing` when it is given
/// the Bonjour service endpoint itself; connecting to an explicit host/port
/// avoids that path.
public struct LocalSyncService: Equatable, Sendable {
    public static let namePrefix = "WristNote-"

    public let ipv4: String
    public let port: UInt16

    public init(ipv4: String, port: UInt16) {
        self.ipv4 = ipv4
        self.port = port
    }

    public init?(serviceName: String) {
        guard serviceName.hasPrefix(Self.namePrefix) else { return nil }
        let body = serviceName.dropFirst(Self.namePrefix.count)
        let parts = body.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 5,
              let port = UInt16(parts[4]),
              parts.prefix(4).allSatisfy({ part in
                  guard let octet = UInt8(part) else { return false }
                  return String(octet) == String(part)
              }) else {
            return nil
        }
        self.init(
            ipv4: parts.prefix(4).joined(separator: "."),
            port: port
        )
    }

    public var serviceName: String {
        Self.namePrefix + ipv4.replacingOccurrences(of: ".", with: "-") + "-\(port)"
    }
}
