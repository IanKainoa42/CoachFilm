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
    @AppStorage("dismissedStuntScopeFreePromo") private var dismissedStuntScopeDiscoveryPromo = false
    @State private var showIntro = false
    @State private var showStuntScopeDiscoveryPromo = false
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
            .sheet(isPresented: $showStuntScopeDiscoveryPromo, onDismiss: { dismissedStuntScopeDiscoveryPromo = true }) {
                StuntScopeDiscoveryPromoSheet()
            }
            .onAppear {
                #if DEBUG
                if CommandLine.arguments.contains("-ResetIntro") { hasSeenIntro = false }
                #endif
                if !hasSeenIntro { showIntro = true }
                presentStuntScopeDiscoveryPromoIfNeeded()
            }
            .onChange(of: showIntro) { _, showing in
                if !showing { presentStuntScopeDiscoveryPromoIfNeeded() }
            }
    }

    /// One-time sheet after onboarding. Evergreen copy — Help and the import menu always list coaching tools.
    private func presentStuntScopeDiscoveryPromoIfNeeded() {
        guard hasSeenIntro, !showIntro, !dismissedStuntScopeDiscoveryPromo else { return }
        showStuntScopeDiscoveryPromo = true
    }
}

/// One-time StuntScope introduction. Permanent discovery lives in Help and More Coaching Tools.
private struct StuntScopeDiscoveryPromoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Meet StuntScope")
                .font(.title2.weight(.semibold))
            Text("Record a stunt or tumbling pass and replay the moment you stop — a companion app for quick video review, like Vid-e-Note.")
                .foregroundStyle(.secondary)
            Button {
                IanRichardsonApps.open(IanRichardsonApps.stuntScope)
            } label: {
                Text("View on the App Store")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("View StuntScope on the App Store.")
            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity)
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}