import Foundation
import WatchKit
import WristNoteCore

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let refreshTask = task as? WKApplicationRefreshBackgroundTask {
                Task { @MainActor in
                    let uploaded = await WatchBackgroundWebDAVUploader.uploadPending()
                    if WatchBackgroundWebDAVUploader.hasPendingWork() {
                        WatchBackgroundRefreshScheduler.schedule(
                            after: uploaded > 0 ? 60 : 15 * 60
                        )
                    }
                    refreshTask.setTaskCompletedWithSnapshot(uploaded > 0)
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

enum WatchBackgroundRefreshScheduler {
    static func schedule(after delay: TimeInterval) {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date().addingTimeInterval(delay),
            userInfo: nil
        ) { error in
            if let error {
                print("WristNoteWatch: background refresh schedule error=\(error.localizedDescription)")
            }
        }
    }
}

/// Background refresh has no SwiftUI controller attached, so it works directly
/// with the same pending directory and WebDAV settings as the foreground path.
enum WatchBackgroundWebDAVUploader {
    static func hasPendingWork() -> Bool {
        guard WebDAVSettingsStore.loadConfiguration() != nil else { return false }
        let fileManager = FileManager.default
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let directory = base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("PendingRecordings", isDirectory: true)
        return (try? fileManager.contentsOfDirectory(atPath: directory.path))?
            .contains { $0.hasSuffix(".json") } ?? false
    }

    @MainActor
    static func uploadPending() async -> Int {
        guard let configuration = WebDAVSettingsStore.loadConfiguration() else { return 0 }
        let fileManager = FileManager.default
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let directory = base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("PendingRecordings", isDirectory: true)
        guard let files = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return 0 }

        let provider = WebDAVRecordingSyncProvider(configuration: configuration)
        var uploaded = 0
        for infoURL in files where infoURL.pathExtension == "json" {
            guard let data = try? Data(contentsOf: infoURL),
                  let info = try? JSONDecoder().decode(PendingRecordingInfo.self, from: data)
            else { continue }
            let audioURL = directory.appendingPathComponent(info.fileName)
            guard fileManager.fileExists(atPath: audioURL.path) else { continue }
            do {
                try await provider.upload(
                    recordingID: info.id,
                    startedAt: info.startedAt,
                    duration: info.duration,
                    audioURL: audioURL
                )
                try? fileManager.removeItem(at: audioURL)
                try? fileManager.removeItem(at: infoURL)
                uploaded += 1
            } catch {
                print("WristNoteWatch: background WebDAV upload failed: \(error.localizedDescription)")
            }
        }
        return uploaded
    }
}
