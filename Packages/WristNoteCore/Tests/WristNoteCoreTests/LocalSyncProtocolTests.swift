import XCTest
@testable import WristNoteCore

final class LocalSyncProtocolTests: XCTestCase {
    func testServiceNameCarriesAddressAndPort() throws {
        let service = LocalSyncService(ipv4: "192.168.31.105", port: 51234)
        XCTAssertEqual(service.serviceName, "WristNote-192-168-31-105-51234")
        XCTAssertEqual(LocalSyncService(serviceName: service.serviceName), service)
        XCTAssertNil(LocalSyncService(serviceName: "Other-192-168-31-105-51234"))
        XCTAssertNil(LocalSyncService(serviceName: "WristNote-192-168-31-999-51234"))
    }

    func testAudioByteCountBounds() {
        XCTAssertFalse(LocalSyncProtocol.isValidAudioByteCount(0))
        XCTAssertTrue(LocalSyncProtocol.isValidAudioByteCount(1))
        XCTAssertTrue(LocalSyncProtocol.isValidAudioByteCount(LocalSyncProtocol.maxAudioByteCount))
        XCTAssertFalse(LocalSyncProtocol.isValidAudioByteCount(LocalSyncProtocol.maxAudioByteCount + 1))
    }
}
