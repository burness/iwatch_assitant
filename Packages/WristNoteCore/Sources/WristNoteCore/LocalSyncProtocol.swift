import Foundation

/// Shared constants for the Wi-Fi/Direct fallback used when WatchConnectivity
/// is unavailable or its queue is stuck.
///
/// Recording audio is uploaded with URLSession over HTTP. watchOS blocks raw
/// NWConnection networking for normal apps (see Apple TN3135), so the Watch
/// only uses Network.framework to browse the Bonjour service name/port.
public enum LocalSyncProtocol {
    public static let serviceType = "_wristnote._tcp"
    public static let maxAudioByteCount = 200 * 1024 * 1024

    public static func isValidAudioByteCount(_ count: Int) -> Bool {
        count > 0 && count <= maxAudioByteCount
    }
}

/// The Bonjour instance name carries the IPv4 address and port so the Watch
/// can construct an HTTP URL without resolving a Bonjour endpoint itself.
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
