import SwiftUI

struct WristNoteRootView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        if hasCompletedOnboarding {
            RecordingLibraryView()
        } else {
            OnboardingView {
                hasCompletedOnboarding = true
            }
        }
    }
}

