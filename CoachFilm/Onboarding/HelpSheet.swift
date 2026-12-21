import SwiftUI

struct HelpSheet: View {
    @ObservedObject var onboarding: OnboardingController
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onboarding.resetAll()
                        // Fire the first tip from the help sheet so the user
                        // sees something immediately on dismiss.
                        onboarding.request(.tray)
                        dismiss()
                    } label: {
                        Label("Replay tour", systemImage: "play.circle.fill")
                            .foregroundStyle(.tint)
                    }
                } footer: {
                    Text("Resets the tooltips so they appear again as you use the app.")
                }

                Section("Gestures & shortcuts") {
                    GestureRow(
                        icon: "square.and.arrow.down",
                        title: "Load a video",
                        detail: "Tap the tray icon. Pick from Photos, Files, or the sample clip."
                    )
                    GestureRow(
                        icon: "scribble.variable",
                        title: "Draw",
                        detail: "Tap any tool (pen, highlighter, eraser, shape) to start drawing."
                    )
                    GestureRow(
                        icon: "magnifyingglass",
                        title: "Zoom & pan",
                        detail: "Pinch on the video to zoom. Drag with two fingers to pan."
                    )
                    GestureRow(
                        icon: "hand.point.up.left.fill",
                        title: "Two-finger tap",
                        detail: "Toggles play/pause without leaving an ink mark."
                    )
                    GestureRow(
                        icon: "hand.draw.fill",
                        title: "Three-finger swipe up",
                        detail: "Clears the canvas."
                    )
                    GestureRow(
                        icon: "applepencil",
                        title: "Pencil double-tap & squeeze",
                        detail: "Swap tools or open the quick palette. Configure in Settings."
                    )
                    GestureRow(
                        icon: "slider.horizontal.3",
                        title: "Customize rails",
                        detail: "Long-press a tool to drag. Tap the gear in customize mode to hide tools."
                    )
                    GestureRow(
                        icon: "square.and.arrow.up",
                        title: "Export",
                        detail: "Share the original or burn your annotations into an MP4."
                    )
                }

                MoreCoachingToolsHelpSection()
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Help & Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct GestureRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
