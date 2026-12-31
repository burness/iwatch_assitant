import Foundation
import Testing
@testable import WristNoteCore

@Suite("Recording formatting")
struct RecordingFormattingTests {
    @Test("formats timestamps for short and long recordings")
    func formatsTimestamps() {
        #expect(RecordingFormatting.timestamp(0) == "00:00")
        #expect(RecordingFormatting.timestamp(75.8) == "01:15")
        #expect(RecordingFormatting.timestamp(3661) == "01:01:01")
        #expect(RecordingFormatting.duration(65) == "01:05")
    }

    @Test("copy text includes sections, checkboxes, and source timestamps")
    func copyText() {
        let summary = RecordingSummary(
            title: "测试会议",
            tldr: "一句话总结。",
            keyPoints: ["要点一"],
            decisions: ["决定一"],
            actions: [SummaryAction(text: "发资料", owner: "我", due: "周五", sourceStart: 72)],
            openQuestions: ["有什么风险？"]
        )
        let recording = Recording(
            createdAt: Date(timeIntervalSince1970: 0),
            duration: 300,
            state: .ready,
            summary: summary
        )

        let text = RecordingTextFormatter.copyText(for: recording)

        #expect(text.contains("测试会议"))
        #expect(text.contains("关键要点"))
        #expect(text.contains("- [ ] 发资料 · 我 · 周五（来源 01:12）"))
        #expect(text.contains("待确认"))
    }

    @Test("falls back to a date title when there is no summary")
    func fallbackTitle() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20, minute: 5))!

        let title = RecordingFormatting.recordingTitle(date, calendar: calendar)

        #expect(title == "12月31日 20:05 的录音")
    }

    @Test("prompt includes timestamped transcript and no-fabrication constraints")
    func prompt() {
        let transcript = [
            TranscriptSegment(start: 1, end: 3, text: "周五前把报价单发给我。"),
            TranscriptSegment(start: 65, end: 70, text: "好的。")
        ]

        let prompt = SummaryPromptBuilder.prompt(transcript: transcript, duration: 90)

        #expect(prompt.contains("[00:01] 周五前把报价单发给我。"))
        #expect(prompt.contains("[01:05] 好的。"))
        #expect(SummaryPromptBuilder.instructions.contains("不得编造"))
        #expect(prompt.contains("\"openQuestions\""))
    }
}

