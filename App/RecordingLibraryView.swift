import SwiftUI
import WristNoteCore

struct RecordingLibraryView: View {
    @EnvironmentObject private var store: RecordingStore
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ZStack {
                WristNoteTheme.paper.ignoresSafeArea()

                if store.recordings.isEmpty {
                    emptyState
                } else {
                    recordingsList
                }
            }
            .navigationTitle("腕录")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
        }
        .preferredColorScheme(.light)
        .onChange(of: scenePhase) { _, value in
            if value == .active {
                appModel.resumeUnfinished()
                appModel.fetchWebDAVRecordingsIfNeeded()
            }
        }
        .onAppear {
            appModel.fetchWebDAVRecordingsIfNeeded()
        }
    }

    private var recordingsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                header
                ForEach(store.recordings) { recording in
                    NavigationLink {
                        RecordingDetailView(recordingID: recording.id)
                    } label: {
                        RecordingRow(recording: recording)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("抬腕就录，会后只看重点。")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(WristNoteTheme.ink)
            Text("\(store.recordings.count) 条记录 · 音频默认保存在本机")
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(WristNoteTheme.accentSoft)
                    .frame(width: 92, height: 92)
                Image(systemName: "waveform")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(WristNoteTheme.accent)
            }
            VStack(spacing: 7) {
                Text("还没有录音")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(WristNoteTheme.ink)
                Text("在 Apple Watch 上点「开始录音」。\n结束后，它会出现在这里。")
                    .font(.subheadline)
                    .foregroundStyle(WristNoteTheme.muted)
                    .multilineTextAlignment(.center)
            }
            Label("录音默认只在这块表上，稍后自动同步", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(WristNoteTheme.muted)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(WristNoteTheme.card)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(WristNoteTheme.line, lineWidth: 0.5))
        }
        .padding(.horizontal, 32)
    }
}

private struct RecordingRow: View {
    let recording: Recording

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(recording.displayTitle)
                    .font(.system(.headline, design: .serif, weight: .semibold))
                    .foregroundStyle(WristNoteTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                stateBadge
            }

            if let tldr = recording.tldr {
                Text(tldr)
                    .font(.subheadline)
                    .foregroundStyle(WristNoteTheme.muted)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            } else {
                Text(emptyHint)
                    .font(.subheadline)
                    .foregroundStyle(WristNoteTheme.muted)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 6) {
                Image(systemName: "applewatch")
                Text(recording.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                Text("·")
                Text(RecordingFormatting.duration(recording.duration))
                if recording.source == .watch {
                    Text("· 来自手表")
                }
            }
            .font(.caption)
            .foregroundStyle(WristNoteTheme.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WristNoteTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(WristNoteTheme.line, lineWidth: 0.7)
        )
    }

    private var emptyHint: String {
        switch recording.state {
        case .transcribing: return "转写中…"
        case .summarizing: return "正在整理重点…"
        case .failed: return "整理没有完成，点开可重试。"
        case .ready: return "整理已完成。"
        }
    }

    private var stateBadge: some View {
        Text(recording.state.displayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(stateColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(stateColor.opacity(0.12))
            .clipShape(Capsule())
            .fixedSize()
    }

    private var stateColor: Color {
        switch recording.state {
        case .ready: return Color(red: 0.31, green: 0.51, blue: 0.18)
        case .failed: return Color(red: 0.67, green: 0.24, blue: 0.14)
        case .transcribing, .summarizing: return WristNoteTheme.accent
        }
    }
}
