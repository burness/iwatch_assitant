import SwiftUI
import WristNoteCore

struct WebDAVSettingsSection: View {
    @EnvironmentObject private var appModel: AppModel

    @State private var urlString = ""
    @State private var username = ""
    @State private var password = ""
    @State private var message: String?
    @State private var hasSavedConfiguration = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("iCloud 不可用或失败时，使用这里的 WebDAV 文件夹兜底：Watch 录完音或打开 App 自动上传，iPhone 打开 App 自动拉取并整理。不需要按钮，也不需要关闭蓝牙。")
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.muted)

            TextField("WebDAV 文件夹地址（https://…/WristNote/）", text: $urlString)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("用户名", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("应用密码", text: $password)

            Button("保存 WebDAV 设置") {
                save()
            }
            .buttonStyle(.borderedProminent)

            if hasSavedConfiguration {
                Button("清除 WebDAV 设置", role: .destructive) {
                    WebDAVSettingsStore.clear()
                    urlString = ""
                    username = ""
                    password = ""
                    hasSavedConfiguration = false
                    message = "已清除 WebDAV 设置。"
                }
            }

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }
            if let status = appModel.remoteSyncStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }

            Text("需要可从 Apple Watch 访问的 HTTPS WebDAV 文件夹（例如坚果云、Nextcloud、群晖）。Watch 端需要单独填写同一份设置；两台设备不通过 iCloud 共享设置。音频会先上传到你的 WebDAV，再在 iPhone 导入成功后删除服务器上的文件。")
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.muted)
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard let configuration = WebDAVSettingsStore.loadConfiguration() else { return }
        urlString = configuration.baseURL.absoluteString
        username = configuration.username
        password = configuration.password
        hasSavedConfiguration = true
    }

    private func save() {
        do {
            try WebDAVSettingsStore.save(
                urlString: urlString,
                username: username,
                password: password
            )
            hasSavedConfiguration = true
            message = "已保存。下次打开 App 或录完音会自动同步。"
            appModel.fetchRemoteRecordingsIfNeeded()
        } catch {
            message = "保存失败：\(error.localizedDescription)"
        }
    }
}
