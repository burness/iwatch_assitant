import SwiftUI

@main
struct WristNoteApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            DebugRootView()
                .environmentObject(appModel)
                .environmentObject(appModel.store)
            #else
            RecordingLibraryView()
                .environmentObject(appModel)
                .environmentObject(appModel.store)
            #endif
        }
    }
}
