import Testing
@testable import WristNoteCore

@Suite("Transcript chunking")
struct TranscriptChunkerTests {
    @Test("keeps short transcripts in a single chunk")
    func shortTranscript() {
        let segments = [
            TranscriptSegment(start: 0, end: 1, text: "一二三"),
            TranscriptSegment(start: 1, end: 2, text: "四五六")
        ]
        let chunks = TranscriptChunker.chunks(from: segments, maxCharacters: 10)
        #expect(chunks.count == 1)
        #expect(chunks[0].count == 2)
    }

    @Test("splits between segments and preserves order")
    func splitsBetweenSegments() {
        let segments = [
            TranscriptSegment(start: 0, end: 1, text: "abc"),
            TranscriptSegment(start: 1, end: 2, text: "def"),
            TranscriptSegment(start: 2, end: 3, text: "ghi")
        ]
        let chunks = TranscriptChunker.chunks(from: segments, maxCharacters: 6)
        #expect(chunks.map { $0.map(\.text).joined() } == ["abcdef", "ghi"])
    }

    @Test("keeps an oversized segment intact")
    func oversizedSegment() {
        let longSegment = TranscriptSegment(start: 0, end: 5, text: String(repeating: "字", count: 25))
        let chunks = TranscriptChunker.chunks(from: [longSegment], maxCharacters: 10)
        #expect(chunks.count == 1)
        #expect(chunks[0][0].text.count == 25)
    }

    @Test("empty transcript produces no chunks")
    func emptyTranscript() {
        #expect(TranscriptChunker.chunks(from: []).isEmpty)
    }

    @Test("merge prompt includes source timestamps and no-fabrication instruction")
    func mergePrompt() {
        let partial = RecordingSummary(
            title: "第一段",
            tldr: "客户要求补充合规说明。",
            keyPoints: ["周五前补齐"],
            decisions: ["补合规说明"],
            actions: [SummaryAction(text: "发合规说明", sourceStart: 45)],
            kind: .meeting
        )

        let prompt = SummaryPromptBuilder.mergePrompt(partials: [partial])

        #expect(prompt.contains("\"title\":\"第一段\""))
        #expect(prompt.contains("\"sourceStart\":45"))
        #expect(SummaryPromptBuilder.mergeInstructions.contains("不得引入"))
    }
}
