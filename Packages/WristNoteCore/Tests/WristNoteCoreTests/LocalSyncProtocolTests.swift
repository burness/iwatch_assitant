import XCTest
@testable import WristNoteCore

final class LocalSyncProtocolTests: XCTestCase {
    func testHeaderLineRoundTrip() throws {
        let id = UUID()
        let started = Date(timeIntervalSince1970: 1_799_000_000.25)
        let header = LocalSyncHeader(
            recordingID: id,
            startedAt: started,
            duration: 12.5,
            audioByteCount: 42_000
        )

        let line = try header.encodedLine()

        XCTAssertEqual(line.last, LocalSyncProtocol.lineDelimiter)
        let decoded = try LocalSyncHeader.decode(line: line)
        XCTAssertEqual(decoded.recordingID, id)
        XCTAssertEqual(decoded.startedAt.timeIntervalSince1970,
                       started.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(decoded.duration, 12.5)
        XCTAssertEqual(decoded.audioByteCount, 42_000)
    }

    func testDecodeAcceptsLineWithoutDelimiter() throws {
        let header = LocalSyncHeader(
            recordingID: UUID(),
            startedAt: Date(timeIntervalSince1970: 1_000),
            duration: 1,
            audioByteCount: 1
        )
        let line = try header.encodedLine().dropLast()

        XCTAssertEqual(try LocalSyncHeader.decode(line: Data(line)), header)
    }

    func testInvalidByteCountsAreRejected() throws {
        let header = LocalSyncHeader(
            recordingID: UUID(),
            startedAt: Date(),
            duration: 1,
            audioByteCount: 0
        )
        XCTAssertThrowsError(try header.encodedLine())

        let tooLarge = LocalSyncHeader(
            recordingID: UUID(),
            startedAt: Date(),
            duration: 1,
            audioByteCount: LocalSyncProtocol.maxAudioByteCount + 1
        )
        XCTAssertThrowsError(try tooLarge.encodedLine())
    }

    func testMalformedJSONIsRejected() {
        XCTAssertThrowsError(try LocalSyncHeader.decode(line: Data("{not-json}".utf8)))
    }
}
