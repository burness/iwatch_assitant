import Foundation

public enum RecordingTextFormatter {
    public static func copyText(for recording: Recording) -> String {
        guard let summary = recording.summary else { return "" }

        var lines: [String] = [recording.displayTitle]

        if let tldr = summary.tldr.nonEmpty {
            lines.append(tldr)
        }

        if !summary.keyPoints.isEmpty {
            lines.append("")
            lines.append("关键要点")
            lines.append(contentsOf: summary.keyPoints.map { "• \($0)" })
        }

        if !summary.decisions.isEmpty {
            lines.append("")
            lines.append("已决定")
            lines.append(contentsOf: summary.decisions.map { "• \($0)" })
        }

        if !summary.actions.isEmpty {
            lines.append("")
            lines.append("下一步")
            for action in summary.actions {
                let source = action.sourceLabel.map { "（来源 \($0)）" } ?? ""
                lines.append("- [\(action.isDone ? "x" : " ")] \(action.text) · \(action.ownerDisplay) · \(action.dueDisplay)\(source)")
            }
        }

        if !summary.openQuestions.isEmpty {
            lines.append("")
            lines.append("待确认")
            lines.append(contentsOf: summary.openQuestions.map { "• \($0)" })
        }

        return lines.joined(separator: "\n")
    }

    public static func plainTranscript(_ segments: [TranscriptSegment]) -> String {
        segments.map { "[\($0.timeLabel)] \($0.text)" }.joined(separator: "\n")
    }

    public static func plainTranscript(_ recording: Recording) -> String {
        plainTranscript(recording.transcript)
    }
}

