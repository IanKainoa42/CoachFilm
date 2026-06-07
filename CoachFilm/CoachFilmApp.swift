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
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        FilmRoomView()
            .onChange(of: scenePhase) { _, phase in
                // Persist the session the moment we leave the foreground —
                // iOS may kill the process without further warning.
                if phase == .background || phase == .inactive {
                    SessionStore.shared.save()
                }
            }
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
