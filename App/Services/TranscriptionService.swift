import AVFAudio
import CoreMedia
import Foundation
import Speech
import WristNoteCore

enum TranscriptionServiceError: LocalizedError {
    case languageUnavailable
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .languageUnavailable:
            return "当前设备没有可用的中文语音模型。"
        case .emptyTranscript:
            return "没有从录音里识别出文字。请确认录音里有清楚的说话声。"
        }
    }
}

/// On-device transcription with SpeechAnalyzer (iOS 26+). We keep this in an
/// actor because SpeechAnalyzer owns one analysis session at a time.
actor TranscriptionService {
    func transcribe(audioURL: URL) async throws -> [TranscriptSegment] {
        let preferred = Locale(identifier: "zh-CN")
        let fallback = Locale.current
        var locale = await SpeechTranscriber.supportedLocale(equivalentTo: preferred)
        if locale == nil {
            locale = await SpeechTranscriber.supportedLocale(equivalentTo: fallback)
        }
        guard let locale else {
            throw TranscriptionServiceError.languageUnavailable
        }

        let transcriber = SpeechTranscriber(
            locale: locale,
            preset: .timeIndexedTranscriptionWithAlternatives
        )

        if let installationRequest = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installationRequest.downloadAndInstall()
        }

        let audioFile = try AVAudioFile(forReading: audioURL)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let collector = Task<[TranscriptSegment], Error> {
            var segments: [TranscriptSegment] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let start = CMTimeGetSeconds(result.range.start)
                let end = CMTimeGetSeconds(result.range.end)
                segments.append(TranscriptSegment(start: start, end: end, text: text))
            }
            return segments
        }

        do {
            let lastSampleTime = try await analyzer.analyzeSequence(from: audioFile)
            if let lastSampleTime {
                try await analyzer.finalizeAndFinish(through: lastSampleTime)
            } else {
                await analyzer.cancelAndFinishNow()
            }

            let segments = try await collector.value
                .sorted { $0.start < $1.start }
            guard !segments.isEmpty else {
                throw TranscriptionServiceError.emptyTranscript
            }
            return segments
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}
