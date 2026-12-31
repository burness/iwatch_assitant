import Foundation

public enum RecordingKind: String, Codable, Sendable, CaseIterable {
    case meeting
    case quickNote = "quick_note"

    public var displayName: String {
        switch self {
        case .meeting: return "会议纪要"
        case .quickNote: return "随手记"
        }
    }
}

public enum RecordingSource: String, Codable, Sendable {
    case watch
    case phone

    public var displayName: String {
        switch self {
        case .watch: return "Apple Watch"
        case .phone: return "iPhone"
        }
    }
}

public enum RecordingState: String, Codable, Sendable {
    case transcribing
    case summarizing
    case ready
    case failed

    public var displayName: String {
        switch self {
        case .transcribing: return "转写中"
        case .summarizing: return "整理中"
        case .ready: return "已完成"
        case .failed: return "需要重试"
        }
    }
}

public struct TranscriptSegment: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, text: String) {
        self.id = id
        self.start = max(0, start)
        self.end = max(self.start, end)
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var timeLabel: String {
        RecordingFormatting.timestamp(start)
    }

    public var timeRangeLabel: String {
        "\(RecordingFormatting.timestamp(start))–\(RecordingFormatting.timestamp(end))"
    }
}

public struct SummaryAction: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var owner: String?
    public var due: String?
    public var sourceStart: TimeInterval?
    public var sourceEnd: TimeInterval?
    public var isDone: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        owner: String? = nil,
        due: String? = nil,
        sourceStart: TimeInterval? = nil,
        sourceEnd: TimeInterval? = nil,
        isDone: Bool = false
    ) {
        self.id = id
        self.text = text
        self.owner = owner
        self.due = due
        self.sourceStart = sourceStart
        self.sourceEnd = sourceEnd
        self.isDone = isDone
    }

    public var ownerDisplay: String {
        owner?.nonEmpty ?? "未提及"
    }

    public var dueDisplay: String {
        due?.nonEmpty ?? "未提及"
    }

    public var sourceLabel: String? {
        guard let sourceStart else { return nil }
        return RecordingFormatting.timestamp(sourceStart)
    }
}

public struct RecordingSummary: Codable, Hashable, Sendable {
    public var title: String
    public var tldr: String
    public var keyPoints: [String]
    public var decisions: [String]
    public var actions: [SummaryAction]
    public var openQuestions: [String]
    public var kind: RecordingKind

    public init(
        title: String,
        tldr: String,
        keyPoints: [String],
        decisions: [String] = [],
        actions: [SummaryAction] = [],
        openQuestions: [String] = [],
        kind: RecordingKind = .meeting
    ) {
        self.title = title
        self.tldr = tldr
        self.keyPoints = keyPoints
        self.decisions = decisions
        self.actions = actions
        self.openQuestions = openQuestions
        self.kind = kind
    }
}

public struct Recording: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var createdAt: Date
    public var duration: TimeInterval
    public var source: RecordingSource
    public var state: RecordingState
    public var summary: RecordingSummary?
    public var transcript: [TranscriptSegment]
    public var audioFileName: String?
    public var failureMessage: String?

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        duration: TimeInterval,
        source: RecordingSource = .watch,
        state: RecordingState = .transcribing,
        summary: RecordingSummary? = nil,
        transcript: [TranscriptSegment] = [],
        audioFileName: String? = nil,
        failureMessage: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.duration = max(0, duration)
        self.source = source
        self.state = state
        self.summary = summary
        self.transcript = transcript
        self.audioFileName = audioFileName
        self.failureMessage = failureMessage
    }

    public var displayTitle: String {
        if let title = summary?.title.nonEmpty {
            return title
        }
        return RecordingFormatting.recordingTitle(createdAt)
    }

    public var tldr: String? {
        summary?.tldr.nonEmpty
    }

    public var hasSummary: Bool {
        summary != nil
    }

    public var canRetry: Bool {
        state == .failed && audioFileName != nil
    }
}

public enum RecordingFormatting {
    public static func timestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        timestamp(seconds)
    }

    public static func recordingTitle(_ date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let month = components.month ?? 0
        let day = components.day ?? 0
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        return String(format: "%d月%d日 %02d:%02d 的录音", month, day, hour, minute)
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

