import Foundation

/// Splits a long transcript into contiguous windows that fit a local model's
/// context window. A single transcript segment is never split.
public enum TranscriptChunker {
    public static func chunks(
        from segments: [TranscriptSegment],
        maxCharacters: Int = 1_800
    ) -> [[TranscriptSegment]] {
        guard !segments.isEmpty else { return [] }
        guard maxCharacters > 0 else { return [segments] }

        var result: [[TranscriptSegment]] = []
        var current: [TranscriptSegment] = []
        var characterCount = 0

        for segment in segments {
            let segmentLength = segment.text.count
            if !current.isEmpty && characterCount + segmentLength > maxCharacters {
                result.append(current)
                current = []
                characterCount = 0
            }
            current.append(segment)
            characterCount += segmentLength
        }

        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}

