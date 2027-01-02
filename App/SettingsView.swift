import SwiftUI
import WristNoteCore

struct SettingsView: View {
    @EnvironmentObject private var store: RecordingStore
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var showDeleteAllConfirmation = false
    @AppStorage("audioRetentionDays") private var retentionDays = 30

    var body: some View {
        List {
            Section("隐私与数据") {
                privacyRow(
                    icon: "iphone",
                    title: "原始音频默认只在本机",
                    detail: "未开启 WebDAV 时，原始音频只在 Apple Watch 和 iPhone 上。你填写 WebDAV 后，录音会先上传到你自己的服务器，再由 iPhone 自动拉取；DeepSeek 摘要始终只接收转写文字。"
                )
                privacyRow(
                    icon: "lock.shield",
                    title: "转写在本机，摘要走 DeepSeek",
                    detail: "语音转写使用系统本地模型。摘要需要配置 DeepSeek API Key；未配置时转写仍保留，摘要暂不可用。"
                )
                privacyRow(
                    icon: "person.crop.circle.badge.xmark",
                    title: "不登录、不追踪、无广告",
                    detail: "没有账号，也没有第三方分析 SDK。"
                )
            }

            Section("AI 整理 · DeepSeek") {
                DeepSeekSettingsSection()
            }

            Section("自动同步 · iCloud（首选）") {
                ICloudSyncSection()
            }

            Section("备用同步 · WebDAV") {
                WebDAVSettingsSection()
            }

            Section("录音的边界") {
                Text("每次录音都必须由你主动开始；腕录不会在后台监听。")
                Text("录音前，请确认你已获得会议参与者的同意，并遵守当地法律和公司政策。")
            }
            .font(.subheadline)
            .foregroundStyle(WristNoteTheme.ink)

            Section("存储") {
                LabeledContent("已保存记录", value: "\(store.recordings.count) 条")
                Picker("原始音频保留", selection: $retentionDays) {
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                    Text("90 天").tag(90)
                    Text("永不自动删除").tag(0)
                }
                .onChange(of: retentionDays) { _, _ in
                    appModel.applyRetentionPolicy()
                }
                Text("到期后会自动删除原始音频，只保留转写和摘要。转写与摘要保留到你在腕录里手动删除；删除记录会同时移除音频、转写和摘要。")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
                Button(role: .destructive) {
                    showDeleteAllConfirmation = true
                } label: {
                    Text("删除全部记录")
                }
                .disabled(store.recordings.isEmpty)
            }

            Section("关于") {
                LabeledContent("版本", value: appVersion)
                Text("腕录 · 抬腕就录，会后只看重点。")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }
        }
        .scrollContentBackground(.hidden)
        .background(WristNoteTheme.paper.ignoresSafeArea())
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "删除全部记录？",
            isPresented: $showDeleteAllConfirmation,
            titleVisibility: .visible
        ) {
            Button("全部删除", role: .destructive) {
                appModel.deleteAllRecordings()
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(store.recordings.count) 条记录的音频、转写和摘要都会被删除，不能恢复。")
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        return version
    }

    private func privacyRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(WristNoteTheme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WristNoteTheme.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(WristNoteTheme.muted)
                    .lineSpacing(1.5)
            }
        }
    }
}

private struct DeepSeekSettingsSection: View {
    @AppStorage("deepSeekModel") private var model = DeepSeekConfiguration.defaultModel
    @State private var apiKeyDraft = ""
    @State private var hasAPIKey = DeepSeekConfiguration.hasAPIKey
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("API Key", systemImage: "key.fill")
                Spacer()
                Text(hasAPIKey ? "已保存到钥匙串" : "未设置")
                    .font(.footnote)
                    .foregroundStyle(hasAPIKey ? WristNoteTheme.accent : WristNoteTheme.muted)
            }

            SecureField(hasAPIKey ? "输入新的 DeepSeek API Key 可替换" : "sk-...", text: $apiKeyDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)

            HStack(spacing: 12) {
                Button("保存 API Key") {
                    saveDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(WristNoteTheme.accent)
                .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if hasAPIKey {
                    Button("清除", role: .destructive) {
                        DeepSeekConfiguration.deleteAPIKey()
                        hasAPIKey = false
                        message = "已清除 API Key"
                    }
                }
            }

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }

            Picker("模型", selection: $model) {
                ForEach(DeepSeekConfiguration.availableModels) { option in
                    Text(option.title).tag(option.id)
                }
            }

            Text("摘要时只会把转写文字通过 HTTPS 发送到 api.deepseek.com，DeepSeek 不会收到音频。API Key 只保存在本机钥匙串。保存后，失败记录可在详情页点「重试整理」。")
                .font(.caption)
                .foregroundStyle(WristNoteTheme.muted)

            Link("去 DeepSeek 开放平台获取 API Key",
                 destination: URL(string: "https://platform.deepseek.com/api_keys")!)
                .font(.footnote)
        }
        .padding(.vertical, 4)
        .onAppear {
            hasAPIKey = DeepSeekConfiguration.hasAPIKey
        }
    }

    private func saveDraft() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if DeepSeekConfiguration.saveAPIKey(trimmed) {
            hasAPIKey = true
            apiKeyDraft = ""
            message = "已保存到本机钥匙串。回到失败记录点「重试整理」即可使用。"
        } else {
            message = "API Key 保存失败，请重试。"
        }
    }
}

private struct LocalSyncReceiverView: View {
    @ObservedObject var server: PhoneLocalSyncServer

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("系统的手表通道传不过来时，可以让两台设备连接同一个 Wi‑Fi，直接接收手表录音。")
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.muted)

            Text(server.statusText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(statusColor)

            if server.receivedCount > 0 {
                Text("本次已接收 \(server.receivedCount) 条录音")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }

            Button(server.isListening ? "停止接收" : "开始等待手表直传") {
                if server.isListening {
                    server.stop()
                } else {
                    server.start()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(WristNoteTheme.accent)

            Text("请保持这个页面打开，然后在 Apple Watch 腕录里点「Wi‑Fi 直传」。如果 iPhone 蓝牙开着，请先到系统设置 → 蓝牙里暂时关闭，传完再打开。首次使用需允许腕录访问本地网络。")
                .font(.caption)
                .foregroundStyle(WristNoteTheme.muted)
        }
        .padding(.vertical, 4)
        .onDisappear {
            server.stop()
        }
    }

    private var statusColor: Color {
        if case .failed = server.state {
            return WristNoteTheme.accent
        }
        return WristNoteTheme.ink
    }
}
