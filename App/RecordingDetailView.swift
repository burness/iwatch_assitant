import SwiftUI
import WristNoteCore

struct RecordingDetailView: View {
    @EnvironmentObject private var store: RecordingStore
    let recordingID: UUID

    var body: some View {
        ZStack {
            WristNoteTheme.paper.ignoresSafeArea()
            if let recording = store.recordings.first(where: { $0.id == recordingID }) {
                if recording.state == .ready, let summary = recording.summary {
                    summaryContent(recording: recording, summary: summary)
                } else {
                    processingPlaceholder(recording)
                }
            } else {
                Text("这条记录已被删除。")
                    .foregroundStyle(WristNoteTheme.muted)
            }
        }
        .navigationTitle("整理结果")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func processingPlaceholder(_ recording: Recording) -> some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(WristNoteTheme.accent)
            Text(recording.state.displayName)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(WristNoteTheme.ink)
            Text(statusMessage(recording))
                .font(.subheadline)
                .foregroundStyle(WristNoteTheme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
        }
    }

    private func statusMessage(_ recording: Recording) -> String {
        switch recording.state {
        case .transcribing: return "正在把录音转成文字。\n转写和摘要都在 iPhone 上完成。"
        case .summarizing: return "正在整理重点、决定和下一步。"
        case .failed: return recording.failureMessage ?? "整理没有完成。"
        case .ready: return "整理已完成。"
        }
    }

    private func summaryContent(recording: Recording, summary: RecordingSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(summary.kind.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WristNoteTheme.accent)
                    Text(summary.title)
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .foregroundStyle(WristNoteTheme.ink)
                    Text(recording.createdAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(WristNoteTheme.muted)
                }

                if !summary.tldr.isEmpty {
                    Text(summary.tldr)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(WristNoteTheme.ink)
                        .lineSpacing(4)
                }

                if !summary.keyPoints.isEmpty {
                    summarySection("关键要点") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(summary.keyPoints.enumerated()), id: \.offset) { _, point in
                                Text("• \(point)")
                                    .font(.body)
                                    .foregroundStyle(WristNoteTheme.ink)
                            }
                        }
                    }
                }

                if !summary.actions.isEmpty {
                    summarySection("下一步") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(summary.actions) { action in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("□ \(action.text)")
                                        .font(.body)
                                        .foregroundStyle(WristNoteTheme.ink)
                                    Text("\(action.ownerDisplay) · \(action.dueDisplay)\(action.sourceLabel.map { " · 来源 \($0)" } ?? "")")
                                        .font(.caption)
                                        .foregroundStyle(WristNoteTheme.muted)
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private func summarySection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(WristNoteTheme.accent)
            content()
        }
    }
}

