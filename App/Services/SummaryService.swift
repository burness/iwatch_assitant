import Foundation
import WristNoteCore

/// A summary provider. The SwiftUI layer never needs to know whether the
/// text is summarized locally or through a remote API.
protocol SummaryProviding: Sendable {
    func summarize(
        transcript: [TranscriptSegment],
        duration: TimeInterval,
        context: SummaryContext
    ) async throws -> RecordingSummary
}
