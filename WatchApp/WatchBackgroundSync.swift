import Foundation
import WatchKit
import WristNoteCore

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let refreshTask = task as? WKApplicationRefreshBackgroundTask {
                Task { @MainActor in
                    let uploaded = await WatchBackgroundSyncUploader.uploadPending()
                    if WatchBackgroundSyncUploader.hasPendingWork() {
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
/// with the same pending directory, iCloud entitlement, and WebDAV settings as
/// the foreground path. iCloud is always tried first.
enum WatchBackgroundSyncUploader {
    static func hasPendingWork() -> Bool {
        guard RecordingCloudAvailability.hasCloudKitEntitlement
            || WebDAVSettingsStore.loadConfiguration() != nil
        else { return false }
        return !pendingInfos().isEmpty
    }

    private static var pendingDirectory: URL {
        let fileManager = FileManager.default
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("WristNote", isDirectory: true)
            .appendingPathComponent("PendingRecordings", isDirectory: true)
    }

    private static func pendingInfos() -> [PendingRecordingInfo] {
        let directory = pendingDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        return files.compactMap { url in
            guard url.pathExtension == "json",
                  let data = try? Data(contentsOf: url)
            else { return nil }
            return try? JSONDecoder().decode(PendingRecordingInfo.self, from: data)
        }
    }

    @MainActor
    static func uploadPending() async -> Int {
        let directory = pendingDirectory
        var infos = pendingInfos()
        guard !infos.isEmpty else { return 0 }
        let cloudAvailable = RecordingCloudAvailability.hasCloudKitEntitlement
        let configuration = WebDAVSettingsStore.loadConfiguration()
        guard cloudAvailable || configuration != nil else { return 0 }

        var uploaded = 0
        if cloudAvailable {
            let provider = CloudKitRecordingSyncProvider()
            uploaded += await upload(infos, using: provider, directory: directory)
            infos = pendingInfos()
        }
        if !infos.isEmpty, let configuration {
            let provider = WebDAVRecordingSyncProvider(configuration: configuration)
            uploaded += await upload(infos, using: provider, directory: directory)
        }
        return uploaded
    }

    @MainActor
    private static func upload(
        _ infos: [PendingRecordingInfo],
        using provider: any RemoteRecordingSyncProvider,
        directory: URL
    ) async -> Int {
        let fileManager = FileManager.default
        var uploaded = 0
        for info in infos {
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
                try? fileManager.removeItem(
                    at: directory.appendingPathComponent("\(info.id.uuidString).json")
                )
                uploaded += 1
            } catch {
                print("WristNoteWatch: background upload failed: \(error.localizedDescription)")
                break
            }
        }
        return uploaded
    }
}
