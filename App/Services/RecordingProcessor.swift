import Foundation
import WristNoteCore

@MainActor
final class RecordingProcessor {
    private let store: RecordingStore
    private let transcriptionService: TranscriptionService
    private let summaryService: any SummaryProviding
    private var running: Set<UUID> = []

    init(store: RecordingStore, summaryService: any SummaryProviding = DeepSeekSummaryService()) {
        self.store = store
        self.transcriptionService = TranscriptionService()
        self.summaryService = summaryService
    }

    func process(recordingID: UUID) async {
        guard !running.contains(recordingID) else { return }
        guard var recording = store.recordings.first(where: { $0.id == recordingID }) else { return }
        guard let audioURL = store.audioURL(for: recording) else {
            recording.state = .failed
            recording.failureMessage = "找不到录音文件。"
            store.save(recording)
            return
        }

        running.insert(recordingID)
        defer { running.remove(recordingID) }

        do {
            if recording.transcript.isEmpty {
                recording.state = .transcribing
                recording.failureMessage = nil
                store.save(recording)

                let transcript = try await transcriptionService.transcribe(audioURL: audioURL)
                recording.transcript = transcript
                store.save(recording)
            }

            recording.state = .summarizing
            recording.failureMessage = nil
            store.save(recording)

            let summary = try await summaryService.summarize(
                transcript: recording.transcript,
                duration: recording.duration,
                context: SummaryContext(
                    referenceDate: recording.createdAt,
                    timeZoneIdentifier: TimeZone.current.identifier
                )
            )
            recording.summary = summary
            recording.state = .ready
            recording.failureMessage = nil
            store.save(recording)
        } catch {
            recording.state = .failed
            recording.failureMessage = friendlyMessage(for: error)
            store.save(recording)
        }
    }

    func processIfNeeded(recordingID: UUID) async {
        guard let recording = store.recordings.first(where: { $0.id == recordingID }) else { return }
        guard recording.state == .transcribing || recording.state == .summarizing || recording.state == .failed else {
            return
        }
        await process(recordingID: recordingID)
    }

    private func friendlyMessage(for error: Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return description
        }
        return "整理没有完成：\(error.localizedDescription)"
    }
}
