import SwiftUI

@main
struct CoachFilmApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

/// Hosts the FilmRoom and presents the first-launch onboarding intro over it.
private struct RootView: View {
    @AppStorage("hasSeenIntro") private var hasSeenIntro = false
    @State private var showIntro = false

    var body: some View {
        FilmRoomView()
            .fullScreenCover(isPresented: $showIntro) {
                IntroView {
                    hasSeenIntro = true
                    showIntro = false
                    AppState.shared.onboarding.markAllSeen()
                }
                .interactiveDismissDisabled()
            }
            .onAppear {
                #if DEBUG
                if CommandLine.arguments.contains("-ResetIntro") { hasSeenIntro = false }
                #endif
                if !hasSeenIntro { showIntro = true }
            }
    }
}
