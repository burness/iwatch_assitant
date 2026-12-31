#if DEBUG
import SwiftUI
import WristNoteCore

struct DebugRootView: View {
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-settings") {
            NavigationStack {
                SettingsView()
            }
        } else if ProcessInfo.processInfo.arguments.contains("-demo-detail") {
            NavigationStack {
                RecordingDetailView(recordingID: SampleData.readyID)
            }
        } else {
            WristNoteRootView()
        }
    }
}
#endif
