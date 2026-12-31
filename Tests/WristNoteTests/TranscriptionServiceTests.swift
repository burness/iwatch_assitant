import XCTest
import Speech
@testable import WristNote
import WristNoteCore

final class TranscriptionServiceTests: XCTestCase {
    func testTranscribesChineseAudioFixture() async throws {
        // The iOS Simulator runtime bundled on this machine has no installed
        // SpeechAnalyzer language assets. The same test exercises the real
        // service on a device (or a Mac with speech assets installed).
        guard await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "zh-CN")) != nil else {
            throw XCTSkip("No Chinese SpeechAnalyzer assets in the current simulator runtime.")
        }

        guard let url = Bundle(for: Self.self).url(forResource: "meeting_test", withExtension: "m4a") else {
            XCTFail("Missing meeting_test.m4a fixture")
            return
        }

        let service = TranscriptionService()
        let segments = try await service.transcribe(audioURL: url)
        let text = segments.map(\.text).joined()

        XCTAssertFalse(segments.isEmpty)
        XCTAssertFalse(text.isEmpty)
        XCTAssertTrue(
            text.contains("合规") || text.contains("客户") || text.contains("续约"),
            "Expected a transcript about the meeting fixture, got: \(text)"
        )
    }
}
