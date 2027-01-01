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
                    title: "原始音频只在设备之间传输",
                    detail: "Apple Watch → iPhone 的传输不经过服务器，也不上传到第三方云。"
                )
                privacyRow(
                    icon: "lock.shield",
                    title: "转写和摘要优先在本机完成",
                    detail: "使用系统提供的本地语音与语言模型；本机模型不可用时会保留原文并提示重试，不会静默上传。"
                )
                privacyRow(
                    icon: "person.crop.circle.badge.xmark",
                    title: "不登录、不追踪、无广告",
                    detail: "没有账号，也没有第三方分析 SDK。"
                )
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

            Section("备用：同一 Wi‑Fi 直传") {
                LocalSyncReceiverView(server: appModel.localSync)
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
