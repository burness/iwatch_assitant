import SwiftUI
import WristNoteCore

struct ICloudSyncSection: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("同步第一优先级：iCloud 私有库（CloudKit）。Watch 录完音会先自动上传到当前 Apple 账户的 iCloud，iPhone 打开 App 后自动导入；不需要填写服务器。只有 iCloud 不可用或失败时才使用下方 WebDAV。")
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.muted)

            if RecordingCloudAvailability.hasCloudKitEntitlement {
                Label("已启用 iCloud capability", systemImage: "checkmark.icloud")
                    .font(.footnote)
                Text("同步时还会检查 iCloud 登录状态；未登录 iCloud 时会自动使用 WebDAV。")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            } else {
                Label("当前签名未启用 iCloud capability", systemImage: "exclamationmark.icloud")
                    .font(.footnote)
                Text("个人开发团队不支持 iCloud capability。需要切换到付费 Apple Developer Program 团队，并为 WristNote / WristNoteWatch 添加 iCloud → CloudKit，container 使用 \(RecordingCloudAvailability.cloudKitContainerIdentifier)。完成后同一份代码会自动优先走 iCloud，无需再改同步逻辑。")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }

            if let status = appModel.remoteSyncStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }
        }
    }
}
