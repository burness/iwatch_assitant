import XCTest
@testable import WristNote
import WristNoteCore

final class RecordingStoreTests: XCTestCase {
    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("WristNoteStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    @MainActor
    func testImportCopiesAudioAndDeduplicates() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.m4a")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1, 2, 3, 4]).write(to: source)

        let store = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        let id = UUID()
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let recording = try store.importFromWatch(
            recordingID: id,
            startedAt: date,
            duration: 13,
            temporaryAudioURL: source
        )

        XCTAssertEqual(recording.id, id)
        XCTAssertEqual(recording.state, .transcribing)
        XCTAssertNotNil(store.audioURL(for: recording))

        let again = try store.importFromWatch(
            recordingID: id,
            startedAt: date,
            duration: 13,
            temporaryAudioURL: source
        )
        XCTAssertEqual(again.id, id)
        XCTAssertEqual(store.recordings.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(store.audioURL(for: recording))), Data([1, 2, 3, 4]))
    }

    @MainActor
    func testSavedRecordReloadsAndDeleteAllClearsFiles() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.m4a")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([9, 8, 7]).write(to: source)

        let store = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        let recording = try store.importFromWatch(
            recordingID: UUID(),
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            duration: 42,
            temporaryAudioURL: source
        )
        var updated = recording
        updated.transcript = [TranscriptSegment(start: 0, end: 1, text: "你好")]
        updated.state = .ready
        store.save(updated)

        let reloaded = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        XCTAssertEqual(reloaded.recordings.count, 1)
        XCTAssertEqual(reloaded.recordings.first?.transcript.first?.text, "你好")

        reloaded.deleteAll()
        XCTAssertTrue(reloaded.recordings.isEmpty)
        let reloadedAfterDelete = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        XCTAssertTrue(reloadedAfterDelete.recordings.isEmpty)
    }

    @MainActor
    func testRetentionPurgesOldAudioButKeepsTranscriptAndSummary() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.m4a")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([5, 6]).write(to: source)

        let store = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        var recording = try store.importFromWatch(
            recordingID: UUID(),
            startedAt: Date().addingTimeInterval(-31 * 86_400),
            duration: 42,
            temporaryAudioURL: source
        )
        recording.transcript = [TranscriptSegment(start: 0, end: 2, text: "很久以前的会议")]
        recording.state = .ready
        recording.summary = RecordingSummary(title: "旧会议", tldr: "旧摘要", keyPoints: ["要点"])
        store.save(recording)
        XCTAssertNotNil(store.audioURL(for: recording))

        store.purgeExpiredAudio(olderThan: 30)

        let afterPurge = try XCTUnwrap(store.recordings.first)
        XCTAssertNil(afterPurge.audioFileName)
        XCTAssertNil(store.audioURL(for: afterPurge))
        XCTAssertEqual(afterPurge.transcript.first?.text, "很久以前的会议")
        XCTAssertEqual(afterPurge.summary?.title, "旧会议")
    }

    @MainActor
    func testRetentionKeepsAudioWhenThereIsNoTranscriptYet() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.m4a")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1]).write(to: source)

        let store = RecordingStore(rootDirectory: root.appendingPathComponent("store"))
        let recording = try store.importFromWatch(
            recordingID: UUID(),
            startedAt: Date().addingTimeInterval(-31 * 86_400),
            duration: 30,
            temporaryAudioURL: source
        )

        store.purgeExpiredAudio(olderThan: 30)

        XCTAssertNotNil(store.audioURL(for: recording))
        XCTAssertEqual(store.recordings.first?.state, .transcribing)
    }
}

