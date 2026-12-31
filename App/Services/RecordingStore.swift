import Foundation
import Combine
import WristNoteCore

@MainActor
final class RecordingStore: ObservableObject {
    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var lastError: String?

    private let fileManager = FileManager.default
    private let recordingsDirectory: URL

    init(rootDirectory: URL? = nil) {
        let base = rootDirectory
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        recordingsDirectory = base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        try? fileManager.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
        load()
    }

    func audioURL(for recording: Recording) -> URL? {
        guard let fileName = recording.audioFileName else { return nil }
        let url = folderURL(for: recording.id).appendingPathComponent(fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    /// Imports a file handed over from the watch. Returns the existing record
    /// if this file was already imported (WatchConnectivity may redeliver).
    @discardableResult
    func importFromWatch(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        temporaryAudioURL: URL
    ) throws -> Recording {
        if let existing = recordings.first(where: { $0.id == recordingID }) {
            return existing
        }

        let folder = folderURL(for: recordingID)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let audioURL = folder.appendingPathComponent("audio.m4a")
        if fileManager.fileExists(atPath: audioURL.path) {
            try fileManager.removeItem(at: audioURL)
        }
        try fileManager.copyItem(at: temporaryAudioURL, to: audioURL)

        let recording = Recording(
            id: recordingID,
            createdAt: startedAt,
            duration: duration,
            source: .watch,
            state: .transcribing,
            audioFileName: "audio.m4a"
        )
        try write(recording)
        recordings.append(recording)
        sortRecordings()
        return recording
    }

    func save(_ recording: Recording) {
        do {
            try write(recording)
            if let index = recordings.firstIndex(where: { $0.id == recording.id }) {
                recordings[index] = recording
            } else {
                recordings.append(recording)
            }
            sortRecordings()
        } catch {
            lastError = "保存失败：\(error.localizedDescription)"
        }
    }

    func delete(_ recording: Recording) {
        do {
            try fileManager.removeItem(at: folderURL(for: recording.id))
            recordings.removeAll { $0.id == recording.id }
        } catch {
            lastError = "删除失败：\(error.localizedDescription)"
        }
    }

    func deleteAll() {
        do {
            try fileManager.removeItem(at: recordingsDirectory)
            try fileManager.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
            recordings = []
        } catch {
            lastError = "清空失败：\(error.localizedDescription)"
        }
    }

    func reload() {
        load()
    }

    /// Removes raw audio after the configured retention window while keeping
    /// the transcript and summary. We never remove audio before a transcript
    /// exists, so a processing failure can still be retried with the original.
    func purgeExpiredAudio(olderThan days: Int, now: Date = Date()) {
        guard days > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)

        for index in recordings.indices {
            var recording = recordings[index]
            guard let fileName = recording.audioFileName,
                  recording.createdAt < cutoff,
                  !recording.transcript.isEmpty,
                  recording.state != .transcribing,
                  recording.state != .summarizing else {
                continue
            }

            let audioURL = folderURL(for: recording.id).appendingPathComponent(fileName)
            do {
                if fileManager.fileExists(atPath: audioURL.path) {
                    try fileManager.removeItem(at: audioURL)
                }
                recording.audioFileName = nil
                try write(recording)
                recordings[index] = recording
            } catch {
                lastError = "清理过期音频失败：\(error.localizedDescription)"
            }
        }
    }

    private func load() {
        let folders = (try? fileManager.contentsOfDirectory(
            at: recordingsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []

        let decoder = JSONDecoder()
        var loaded: [Recording] = []
        for folder in folders {
            let metadataURL = folder.appendingPathComponent("metadata.json")
            guard let data = try? Data(contentsOf: metadataURL),
                  let recording = try? decoder.decode(Recording.self, from: data) else {
                continue
            }
            loaded.append(recording)
        }

        recordings = loaded.sorted { $0.createdAt > $1.createdAt }
    }

    private func write(_ recording: Recording) throws {
        let folder = folderURL(for: recording.id)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(recording)
        try data.write(to: folder.appendingPathComponent("metadata.json"), options: .atomic)
    }

    private func folderURL(for id: UUID) -> URL {
        recordingsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func sortRecordings() {
        recordings.sort { $0.createdAt > $1.createdAt }
    }
}
