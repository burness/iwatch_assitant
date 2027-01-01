import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void

    var body: some View {
        ZStack {
            WristNoteTheme.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 13) {
                        Text("腕录 / WRISTNOTE")
                            .font(.caption.weight(.bold))
                            .tracking(1.4)
                            .foregroundStyle(WristNoteTheme.accent)
                        Text("抬腕就录，\n会后只看重点。")
                            .font(.system(size: 39, weight: .semibold, design: .serif))
                            .foregroundStyle(WristNoteTheme.ink)
                            .lineSpacing(1)
                    }
                    .padding(.top, 28)

                    VStack(alignment: .leading, spacing: 22) {
                        feature(
                            icon: "applewatch",
                            title: "手表上，一键开始",
                            detail: "点表盘上的腕录，按下开始录音。放下手腕也会继续。"
                        )
                        feature(
                            icon: "text.badge.checkmark",
                            title: "iPhone 上，只看重点",
                            detail: "自动转写，整理成一句话、关键要点、决定和下一步。"
                        )
                        feature(
                            icon: "lock.fill",
                            title: "原始音频默认不上传",
                            detail: "录完默认只留在 Apple Watch 和这台 iPhone。你开启 WebDAV 同步后，录音会存到你自己的 WebDAV 服务器；DeepSeek 摘要只接收转写文字。"
                        )
                    }

                    VStack(alignment: .leading, spacing: 13) {
                        Button {
                            onComplete()
                        } label: {
                            Text("开始使用")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(WristNoteTheme.accent)

                        Text("录音前，请确认你已获得会议参与者的同意。腕录只在每段录音由你主动开始时才工作。")
                            .font(.caption)
                            .foregroundStyle(WristNoteTheme.muted)
                            .lineSpacing(2)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 28)
            }
        }
        .preferredColorScheme(.light)
    }

    private func feature(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WristNoteTheme.accent)
                .frame(width: 38, height: 38)
                .background(WristNoteTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(WristNoteTheme.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(WristNoteTheme.muted)
                    .lineSpacing(2)
            }
        }
    }
}
