import SwiftUI

@main
struct WristNoteApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            RecordingLibraryView()
                .environmentObject(appModel)
                .environmentObject(appModel.store)
        }
    }
}
