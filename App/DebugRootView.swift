#if DEBUG
import SwiftUI
import WristNoteCore

struct DebugRootView: View {
    @EnvironmentObject private var store: RecordingStore

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-demo-detail") {
            NavigationStack {
                RecordingDetailView(recordingID: SampleData.readyID)
            }
        } else {
            RecordingLibraryView()
        }
    }
}
#endif

