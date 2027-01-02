import SwiftUI
import WatchKit

@main
struct WristNoteWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WatchCaptureView()
        }
    }
}
