import SwiftUI
import WristNoteCore

struct WatchCaptureView: View {
    @StateObject private var controller = WatchRecordingController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showWebDAVSettings = false

    private let brand = Color(red: 0.894, green: 0.314, blue: 0.165)

    var body: some View {
        Group {
            switch controller.phase {
            case .idle:
                idleView
            case .recording:
                recordingView
            case .saved:
                savedView
            case .permissionDenied:
                permissionDeniedView
            case .failed(let message):
                failedView(message: message)
            }
        }
        .padding(.horizontal, 4)
        .onAppear { controller.handleActivation() }
        .onChange(of: scenePhase) { _, newValue in
            if newValue == .active {
                controller.handleActivation()
            }
        }
        .onOpenURL { url in
            guard url.scheme == "wristnote", url.host == "record" else { return }
            Task { await controller.startRecording() }
        }
        .sheet(isPresented: $showWebDAVSettings, onDismiss: {
            controller.handleActivation()
        }) {
            NavigationStack {
                WatchWebDAVSettingsView()
            }
        }
    }

    private var idleView: some View {
        ScrollView {
            VStack(spacing: 9) {
                Text("腕录")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)

                Button {
                    Task { await controller.startRecording() }
                } label: {
                    Label("开始录音", systemImage: "mic.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(brand)
                .disabled(controller.isBusy)

                Text("录音默认只保存在这块表上")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    showWebDAVSettings = true
                } label: {
                    Label("WebDAV 同步设置", systemImage: "network")
                }
                .font(.caption2)
                .buttonStyle(.bordered)

                if controller.pendingCount > 0 {
                    Label("\(controller.pendingCount) 条等待上传", systemImage: "arrow.up.circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var recordingView: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(.red)
                        .frame(width: 8, height: 8)
                    Text("正在录音")
                        .font(.headline)
                }

                Text(RecordingFormatting.timestamp(controller.elapsed))
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.8)

                Button {
                    controller.stopRecording()
                } label: {
                    Text("结束")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)

                Text("放下手腕也会继续")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var savedView: some View {
        ScrollView {
            VStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)

                Text("已保存")
                    .font(.headline)

                Text(controller.savedStatusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("再录一条") {
                    controller.continueToIdle()
                }
                .buttonStyle(.bordered)

                Button("WebDAV 同步设置") {
                    showWebDAVSettings = true
                }
                .font(.caption2)
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        }
    }

    private var permissionDeniedView: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "mic.slash.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)

                Text("需要麦克风权限")
                    .font(.headline)

                Text("请在 iPhone 的 Watch App 中允许腕录使用麦克风，然后回来重试。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("重试") {
                    Task { await controller.startRecording() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        }
    }

    private func failedView(message: String) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)

                Text("录音没有开始")
                    .font(.headline)

                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("重试") {
                    Task { await controller.startRecording() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        }
    }
}
