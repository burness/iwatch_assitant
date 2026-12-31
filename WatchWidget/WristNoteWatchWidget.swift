import SwiftUI
import WidgetKit

struct WristNoteEntry: TimelineEntry {
    let date: Date
}

struct WristNoteTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> WristNoteEntry {
        WristNoteEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (WristNoteEntry) -> Void) {
        completion(WristNoteEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WristNoteEntry>) -> Void) {
        completion(Timeline(entries: [WristNoteEntry(date: Date())], policy: .never))
    }
}

struct WristNoteComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WristNoteEntry

    private let accent = Color(red: 0.894, green: 0.314, blue: 0.165)

    var body: some View {
        content
            .containerBackground(for: .widget) {
                Color.black
            }
            .widgetURL(URL(string: "wristnote://record"))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.system(size: 20, weight: .semibold))
            }
            .widgetLabel("腕录")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("腕录")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(accent)
                Text("点按开始录音")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("稍后在 iPhone 看重点")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
            }
        }
    }
}

struct WristNoteComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WristNoteComplication", provider: WristNoteTimelineProvider()) { entry in
            WristNoteComplicationView(entry: entry)
        }
        .configurationDisplayName("腕录")
        .description("点按开始录音，稍后在 iPhone 看整理好的重点。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

@main
struct WristNoteWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        WristNoteComplication()
    }
}

