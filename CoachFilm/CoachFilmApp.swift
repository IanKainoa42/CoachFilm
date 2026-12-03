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
    @AppStorage("dismissedStuntScopeFreePromo") private var dismissedStuntScopePromo = false
    @State private var showIntro = false
    @State private var showStuntScopePromo = false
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
            .sheet(isPresented: $showStuntScopePromo, onDismiss: { dismissedStuntScopePromo = true }) {
                StuntScopePromoSheet()
            }
            .onAppear {
                #if DEBUG
                if CommandLine.arguments.contains("-ResetIntro") { hasSeenIntro = false }
                #endif
                if !hasSeenIntro { showIntro = true }
                presentStuntScopePromoIfNeeded()
            }
            .onChange(of: showIntro) { _, showing in
                if !showing { presentStuntScopePromoIfNeeded() }
            }
    }

    /// The film room has no home list, so the announcement is a one-time sheet
    /// instead of a banner over the video. StuntScope 1.0 is free for a limited time.
    private func presentStuntScopePromoIfNeeded() {
        guard hasSeenIntro, !showIntro, !dismissedStuntScopePromo, StuntScopeFreePromo.isActive else { return }
        showStuntScopePromo = true
    }
}

/// The StuntScope "free right now" promo. Its last day is 31 December 2026 on the device's clock;
/// from 1 January 2027 the announcement stops showing by itself, so a build that is never updated
/// does not keep saying it after the subscription starts.
private enum StuntScopeFreePromo {
    static let end = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current,
                                    year: 2027, month: 1, day: 1).date ?? .distantPast
    static var isActive: Bool { Date() < end }
}

private struct StuntScopePromoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private static let storeURL = URL(string: "https://apps.apple.com/app/id6823235453")!

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("StuntScope is free right now")
                .font(.title2.weight(.semibold))
            Text("Record a stunt or tumbling pass. The replay opens the moment you stop. Version 1.0 costs nothing — a subscription comes later.")
                .foregroundStyle(.secondary)
            Button {
                openURL(Self.storeURL)
            } label: {
                Text("Get StuntScope")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Get StuntScope. Opens the App Store.")
            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity)
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}
