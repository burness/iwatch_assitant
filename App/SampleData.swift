#if DEBUG
import Foundation
import WristNoteCore

/// Debug-only fixtures used to inspect the summary UI in the simulator, where
/// Apple Intelligence is not available. Release builds do not include this file's code.
@MainActor
enum SampleData {
    static let readyID = UUID(uuidString: "A7B3C1E0-0A33-4E6D-BD68-4F0D2A1C0001")!

    static func seedIfNeeded(store: RecordingStore) {
        guard store.recordings.isEmpty else { return }

        let createdAt = Date().addingTimeInterval(-3_600)
        let summary = RecordingSummary(
            title: "客户续约沟通",
            tldr: "客户认可试点效果，但要求先补一份数据合规说明，再谈年度续约。",
            keyPoints: [
                "试点两周的使用率比预期高。",
                "客户担心数据存储位置和员工权限。",
                "年度报价还需内部确认后再回复。"
            ],
            decisions: ["下周三前补一份数据合规说明，再约一次续约会议。"],
            actions: [
                SummaryAction(
                    text: "发数据合规说明",
                    owner: "我",
                    due: "周五前",
                    sourceStart: 45,
                    sourceEnd: 72
                ),
                SummaryAction(
                    text: "确认年度报价",
                    owner: nil,
                    due: nil,
                    sourceStart: 120,
                    sourceEnd: 138
                )
            ],
            openQuestions: ["数据存储位置是否必须在境内？"],
            kind: .meeting
        )

        let recording = Recording(
            id: readyID,
            createdAt: createdAt,
            duration: 1_382,
            source: .watch,
            state: .ready,
            summary: summary,
            transcript: [
                TranscriptSegment(start: 0, end: 8, text: "今天我们来同步一下客户续约的进展。"),
                TranscriptSegment(start: 8, end: 24, text: "客户认可试点效果，但是要求我们周五之前补充一份数据合规说明。"),
                TranscriptSegment(start: 45, end: 72, text: "我负责整理合规说明，周五前发给王总，然后约下周再沟通一次。"),
                TranscriptSegment(start: 120, end: 138, text: "年度报价暂时还没有确认，我们需要内部先确认一下。")
            ],
            audioFileName: nil
        )
        store.save(recording)
    }
}
#endif
