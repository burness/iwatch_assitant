import CloudKit
import Foundation

public enum RecordingCloudAvailability {
    public static let cloudKitContainerIdentifier = "iCloud.com.burness.wristnote"

    /// A personal development team cannot sign iCloud capabilities. Checking
    /// the profile keeps an unentitled build from calling CKContainer (which
    /// traps without the entitlement), while a properly signed build switches
    /// to iCloud automatically.
    public static var hasCloudKitEntitlement: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if let profileURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: profileURL),
           let profile = String(data: data, encoding: .isoLatin1) {
            return profile.contains(cloudKitContainerIdentifier)
        }
        // App Store re-signing strips embedded.mobileprovision. Entitlements
        // are verified at archive/install time; runtime account failures are
        // handled as normal errors and fall back to WebDAV.
        return true
        #endif
    }
}

public enum CloudKitRecordingSyncError: Error, LocalizedError {
    case malformedRecord
    case accountUnavailable

    public var errorDescription: String? {
        switch self {
        case .malformedRecord:
            return "iCloud 中的录音记录不完整。"
        case .accountUnavailable:
            return "未登录 iCloud，或 iCloud 暂不可用。"
        }
    }
}

/// Uses a private CloudKit database. Only the same Apple Account can see
/// these records. The audio is stored as a CKAsset.
public final class CloudKitRecordingSyncProvider: RemoteRecordingSyncProvider, @unchecked Sendable {
    public let containerIdentifier: String
    private let database: CKDatabase
    private let recordType = "RecordingTransfer"

    public init(
        containerIdentifier: String = RecordingCloudAvailability.cloudKitContainerIdentifier
    ) {
        self.containerIdentifier = containerIdentifier
        self.database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
    }

    public var displayName: String { "iCloud 私有库" }

    public func upload(
        recordingID: UUID,
        startedAt: Date,
        duration: TimeInterval,
        audioURL: URL
    ) async throws {
        let record = CKRecord(recordType: recordType, recordID: recordID(for: recordingID))
        record["recordingID"] = recordingID.uuidString as NSString
        record["startedAt"] = startedAt as NSDate
        record["duration"] = NSNumber(value: duration)
        record["audio"] = CKAsset(fileURL: audioURL)
        _ = try await database.save(record)
    }

    public func fetchPending(limit: Int = 20) async throws -> [RemoteRecordingPayload] {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        let (results, _) = try await database.records(
            matching: query,
            desiredKeys: ["recordingID", "startedAt", "duration", "audio"],
            resultsLimit: limit
        )

        var payloads: [RemoteRecordingPayload] = []
        for (_, result) in results {
            guard let record = try? result.get(),
                  let idString = record["recordingID"] as? String,
                  let recordingID = UUID(uuidString: idString),
                  let startedAt = record["startedAt"] as? Date,
                  let asset = record["audio"] as? CKAsset,
                  let sourceURL = asset.fileURL else {
                continue
            }
            let duration = (record["duration"] as? NSNumber)?.doubleValue ?? 0
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wristnote-cloud-\(recordingID.uuidString).m4a")
            do {
                try? FileManager.default.removeItem(at: copyURL)
                try FileManager.default.copyItem(at: sourceURL, to: copyURL)
                payloads.append(RemoteRecordingPayload(
                    recordingID: recordingID,
                    startedAt: startedAt,
                    duration: max(0, duration),
                    audioURL: copyURL
                ))
            } catch {
                continue
            }
        }
        return payloads.sorted { $0.startedAt < $1.startedAt }
    }

    public func confirmDelivered(recordingID: UUID) async throws {
        do {
            _ = try await database.deleteRecord(withID: recordID(for: recordingID))
        } catch let error as CKError where error.code == .unknownItem {
            // Already removed by a previous attempt.
        }
    }

    private func recordID(for recordingID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "recording-\(recordingID.uuidString)")
    }
}
