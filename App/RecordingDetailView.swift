import SwiftUI
import WristNoteCore

struct RecordingDetailView: View {
    @EnvironmentObject private var store: RecordingStore
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    let recordingID: UUID

    @State private var showDeleteConfirmation = false
    @State private var copied = false
    @State private var showRename = false
    @State private var titleDraft = ""
    @StateObject private var audioPlayer = RecordingAudioPlayer()
    @State private var calendarProposalToConfirm: CalendarEventProposal?
    @State private var calendarMessage: String?
    @State private var showCalendarMessage = false
    @State private var addingCalendarProposalID: UUID?

    private var recording: Recording? {
        store.recordings.first(where: { $0.id == recordingID })
    }

    var body: some View {
        ZStack {
            WristNoteTheme.paper.ignoresSafeArea()
            if let recording {
                content(for: recording)
            } else {
                Text("这条记录已被删除。")
                    .foregroundStyle(WristNoteTheme.muted)
            }
        }
        .navigationTitle("整理结果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let recording {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if recording.state == .ready, recording.summary != nil {
                            Button {
                                titleDraft = recording.displayTitle
                                showRename = true
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            Button {
                                UIPasteboard.general.string = RecordingTextFormatter.copyText(for: recording)
                                copied = true
                            } label: {
                                Label("复制摘要", systemImage: "doc.on.doc")
                            }
                            ShareLink(item: RecordingTextFormatter.copyText(for: recording)) {
                                Label("分享摘要", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("删除这条记录", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .confirmationDialog(
            "删除这条记录？",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                deleteRecording()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("音频、转写和摘要都会从这台 iPhone 上删除，不能恢复。")
        }
        .alert("已复制", isPresented: $copied) {
            Button("好", role: .cancel) {}
        } message: {
            Text("摘要已复制到剪贴板。")
        }
        .alert("重命名录音", isPresented: $showRename) {
            TextField("标题", text: $titleDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                appModel.rename(recordingID: recordingID, title: titleDraft)
            }
        }
        .alert(
            "添加到日历？",
            isPresented: Binding(
                get: { calendarProposalToConfirm != nil },
                set: { presented in
                    if !presented { calendarProposalToConfirm = nil }
                }
            ),
            presenting: calendarProposalToConfirm
        ) { proposal in
            Button("取消", role: .cancel) {
                calendarProposalToConfirm = nil
            }
            Button("确认添加") {
                calendarProposalToConfirm = nil
                addCalendarEvent(for: proposal)
            }
        } message: { proposal in
            Text(calendarConfirmationMessage(proposal))
        }
        .alert("日历", isPresented: $showCalendarMessage) {
            Button("好", role: .cancel) {}
        } message: {
            Text(calendarMessage ?? "")
        }
        .onDisappear {
            audioPlayer.stop()
        }
    }

    @ViewBuilder
    private func content(for recording: Recording) -> some View {
        if recording.state == .ready, let summary = recording.summary {
            summaryContent(recording: recording, summary: summary)
        } else {
            statusContent(recording)
        }
    }

    private func statusContent(_ recording: Recording) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(recording.displayTitle)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(WristNoteTheme.ink)
                    Text("\(recording.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(RecordingFormatting.duration(recording.duration))")
                        .font(.caption)
                        .foregroundStyle(WristNoteTheme.muted)
                }

                playbackSection(recording)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 9) {
                        if recording.state == .failed {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        } else {
                            ProgressView()
                                .tint(WristNoteTheme.accent)
                        }
                        Text(recording.state.displayName)
                            .font(.headline)
                            .foregroundStyle(WristNoteTheme.ink)
                    }

                    Text(statusMessage(recording))
                        .font(.subheadline)
                        .foregroundStyle(WristNoteTheme.muted)
                        .lineSpacing(3)

                    if recording.state == .failed {
                        Button("重试整理") {
                            appModel.retry(recordingID: recording.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WristNoteTheme.accent)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WristNoteTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(WristNoteTheme.line, lineWidth: 0.7)
                )

                if !recording.transcript.isEmpty {
                    transcriptSection(recording)
                }
            }
            .padding(22)
        }
    }

    private func statusMessage(_ recording: Recording) -> String {
        switch recording.state {
        case .transcribing: return "正在把录音转成文字。转写和摘要都在 iPhone 上完成。"
        case .summarizing: return "转写完成，正在整理重点、决定和下一步。"
        case .failed: return recording.failureMessage ?? "整理没有完成。"
        case .ready: return "整理已完成。"
        }
    }

    private func summaryContent(recording: Recording, summary: RecordingSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(summary.kind.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WristNoteTheme.accent)
                    Text(summary.title)
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .foregroundStyle(WristNoteTheme.ink)
                    Text("\(recording.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(RecordingFormatting.duration(recording.duration)) · \(recording.source.displayName)")
                        .font(.caption)
                        .foregroundStyle(WristNoteTheme.muted)
                }

                playbackSection(recording)

                if !summary.tldr.isEmpty {
                    Text(summary.tldr)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(WristNoteTheme.ink)
                        .lineSpacing(4)
                }

                if !summary.keyPoints.isEmpty {
                    detailSection("关键要点") {
                        VStack(alignment: .leading, spacing: 11) {
                            ForEach(Array(summary.keyPoints.enumerated()), id: \.offset) { _, point in
                                HStack(alignment: .firstTextBaseline, spacing: 9) {
                                    Text("•")
                                        .foregroundStyle(WristNoteTheme.accent)
                                    Text(point)
                                        .foregroundStyle(WristNoteTheme.ink)
                                }
                                .font(.body)
                            }
                        }
                    }
                }

                if !summary.decisions.isEmpty {
                    detailSection("已决定") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(summary.decisions.enumerated()), id: \.offset) { _, decision in
                                Text("— \(decision)")
                                    .font(.body)
                                    .foregroundStyle(WristNoteTheme.ink)
                            }
                        }
                    }
                }

                if !summary.actions.isEmpty {
                    detailSection("下一步") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(summary.actions) { action in
                                Button {
                                    appModel.toggleAction(recordingID: recording.id, actionID: action.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(action.isDone ? "☑" : "☐") \(action.text)")
                                            .font(.body)
                                            .foregroundStyle(WristNoteTheme.ink)
                                            .strikethrough(action.isDone)
                                            .multilineTextAlignment(.leading)
                                        Text(actionMetadata(action))
                                            .font(.caption)
                                            .foregroundStyle(WristNoteTheme.muted)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !summary.calendarProposals.isEmpty {
                    detailSection("建议的日程") {
                        VStack(spacing: 11) {
                            ForEach(summary.calendarProposals) { proposal in
                                calendarProposalRow(proposal)
                            }
                            Text("只有你确认后，才会写入 iPhone 的默认日历。")
                                .font(.caption2)
                                .foregroundStyle(WristNoteTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                if !summary.openQuestions.isEmpty {
                    detailSection("待确认") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(summary.openQuestions.enumerated()), id: \.offset) { _, question in
                                Text("？ \(question)")
                                    .font(.body)
                                    .foregroundStyle(WristNoteTheme.ink)
                            }
                        }
                    }
                }

                if !recording.transcript.isEmpty {
                    transcriptSection(recording)
                }
            }
            .padding(22)
        }
    }

    private func actionMetadata(_ action: SummaryAction) -> String {
        var parts = ["负责人：\(action.ownerDisplay)", "截止：\(action.dueDisplay)"]
        if let source = action.sourceLabel {
            parts.append("来源 \(source)")
        }
        return parts.joined(separator: " · ")
    }

    private func calendarProposalRow(_ proposal: CalendarEventProposal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "calendar")
                    .foregroundStyle(WristNoteTheme.accent)
                Text(proposal.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WristNoteTheme.ink)
                Spacer()
                if proposal.isAddedToCalendar {
                    Label("已添加", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(WristNoteTheme.accent)
                }
            }

            Text(calendarTimeText(proposal))
                .font(.footnote)
                .foregroundStyle(WristNoteTheme.ink)
            if let location = proposal.location {
                Text("地点：\(location)")
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }
            if let notes = proposal.notes {
                Text(notes)
                    .font(.footnote)
                    .foregroundStyle(WristNoteTheme.muted)
            }

            HStack {
                if let source = proposal.sourceLabel {
                    Text("原文 \(source)")
                        .font(.caption)
                        .foregroundStyle(WristNoteTheme.muted)
                }
                Spacer()
                if !proposal.isAddedToCalendar {
                    Button("添加到日历…") {
                        calendarProposalToConfirm = proposal
                    }
                    .font(.footnote)
                    .buttonStyle(.bordered)
                    .disabled(addingCalendarProposalID != nil)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WristNoteTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(WristNoteTheme.line, lineWidth: 0.7)
        )
    }

    private func calendarTimeText(_ proposal: CalendarEventProposal) -> String {
        if proposal.isAllDay {
            return "\(proposal.start.formatted(date: .abbreviated, time: .omitted)) · 全天"
        }
        let start = proposal.start.formatted(date: .abbreviated, time: .shortened)
        let end = proposal.effectiveEnd.formatted(date: .abbreviated, time: .shortened)
        return "\(start) – \(end)"
    }

    private func calendarConfirmationMessage(_ proposal: CalendarEventProposal) -> String {
        var lines = [
            "标题：\(proposal.title)",
            "时间：\(calendarTimeText(proposal))"
        ]
        if let location = proposal.location {
            lines.append("地点：\(location)")
        }
        if let source = proposal.sourceLabel {
            lines.append("原文位置：\(source)")
        }
        lines.append("确认后会添加到 iPhone 的默认日历。")
        return lines.joined(separator: "\n")
    }

    private func addCalendarEvent(for proposal: CalendarEventProposal) {
        guard let recording else { return }
        addingCalendarProposalID = proposal.id
        Task { @MainActor in
            defer { addingCalendarProposalID = nil }
            do {
                _ = try await CalendarEventService().add(
                    proposal: proposal,
                    recording: recording
                )
                if var updated = store.recordings.first(where: { $0.id == recording.id }),
                   var summary = updated.summary,
                   let index = summary.calendarProposals.firstIndex(where: { $0.id == proposal.id }) {
                    summary.calendarProposals[index].isAddedToCalendar = true
                    updated.summary = summary
                    store.save(updated)
                }
                calendarMessage = "已添加到 iPhone 的默认日历。"
            } catch {
                calendarMessage = error.localizedDescription
            }
            showCalendarMessage = true
        }
    }

    private func transcriptSection(_ recording: Recording) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 15) {
                ForEach(recording.transcript) { segment in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(segment.timeLabel)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(WristNoteTheme.accent)
                        Text(segment.text)
                            .font(.subheadline)
                            .foregroundStyle(WristNoteTheme.ink)
                            .lineSpacing(2)
                    }
                }
            }
            .padding(.top, 13)
        } label: {
            Text("原文（\(recording.transcript.count) 段）")
                .font(.headline)
                .foregroundStyle(WristNoteTheme.ink)
        }
        .padding(18)
        .background(WristNoteTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(WristNoteTheme.line, lineWidth: 0.7)
        )
    }

    private func detailSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(WristNoteTheme.accent)
            content()
        }
    }

    @ViewBuilder
    private func playbackSection(_ recording: Recording) -> some View {
        if let audioURL = store.audioURL(for: recording) {
            let isThisRecording = audioPlayer.playingRecordingID == recording.id
            let isPlayingThis = isThisRecording && audioPlayer.isPlaying
            let progressDuration = max(
                isThisRecording ? audioPlayer.duration : 0,
                recording.duration,
                0.01
            )
            let progressValue = isThisRecording ? min(audioPlayer.currentTime, progressDuration) : 0

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    Button {
                        audioPlayer.toggle(recordingID: recording.id, url: audioURL)
                    } label: {
                        Image(systemName: isPlayingThis ? "pause.fill" : "play.fill")
                            .font(.headline)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WristNoteTheme.accent)
                    .accessibilityLabel(isPlayingThis ? "暂停录音" : "播放录音")

                    VStack(alignment: .leading, spacing: 5) {
                        Text("原始录音")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WristNoteTheme.ink)
                        ProgressView(value: progressValue, total: progressDuration)
                            .tint(WristNoteTheme.accent)
                    }

                    Text(isThisRecording
                         ? RecordingFormatting.timestamp(audioPlayer.currentTime)
                         : RecordingFormatting.timestamp(recording.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(WristNoteTheme.muted)
                }

                if let error = audioPlayer.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(16)
            .background(WristNoteTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(WristNoteTheme.line, lineWidth: 0.7)
            )
        }
    }

    private func deleteRecording() {
        guard let recording else { return }
        store.delete(recording)
        dismiss()
    }
}
