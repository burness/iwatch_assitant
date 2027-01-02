import SwiftUI
import WristNoteCore

struct WatchWebDAVSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var urlString = ""
    @State private var username = ""
    @State private var password = ""
    @State private var message: String?
    @State private var hasSavedConfiguration = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("备用 · WebDAV 同步")
                    .font(.headline)

                Text("iCloud 是首选，不需要填写此项。iCloud 不可用或失败时，才用这里的 WebDAV 兜底；填 iPhone 上同一份文件夹和账号。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                TextField("WebDAV 地址", text: $urlString)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("应用密码", text: $password)

                Button("保存") {
                    save()
                }
                .buttonStyle(.borderedProminent)

                if hasSavedConfiguration {
                    Button("清除", role: .destructive) {
                        WebDAVSettingsStore.clear()
                        urlString = ""
                        username = ""
                        password = ""
                        hasSavedConfiguration = false
                        message = "已清除 WebDAV 设置。"
                    }
                    .font(.caption2)
                }

                if let message {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .font(.caption2)

                Text("地址默认填 NAS 的 http://192.168.31.48:5007/ 。也可以改填 HTTPS，或 Apple Watch 能访问的局域网 HTTP 地址。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 4)
        }
        .navigationTitle("WebDAV")
        .onAppear(perform: load)
    }

    private func load() {
        if let configuration = WebDAVSettingsStore.loadConfiguration() {
            urlString = configuration.baseURL.absoluteString
            username = configuration.username
            password = configuration.password
            hasSavedConfiguration = true
        } else {
            urlString = WebDAVSettingsStore.defaultBaseURL.absoluteString
        }
    }

    private func save() {
        do {
            try WebDAVSettingsStore.save(
                urlString: urlString,
                username: username,
                password: password
            )
            hasSavedConfiguration = true
            message = "已保存。关闭本页后会自动开始上传。"
        } catch {
            message = "保存失败：\(error.localizedDescription)"
        }
    }
}
