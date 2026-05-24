import SwiftUI

struct PencilSettingsSheet: View {
    @ObservedObject var settings: GestureSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Action", selection: $settings.doubleTapAction) {
                        ForEach(PencilActionType.allCases) { action in
                            Label(action.displayName, systemImage: action.systemImage).tag(action)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("Apple Pencil — Double Tap")
                } footer: {
                    Text("Apple Pencil 2nd generation or later. Overrides the system Pencil setting while Vid-E-Note is in the foreground.")
                }

                Section {
                    Picker("Action", selection: $settings.squeezeAction) {
                        ForEach(PencilActionType.allCases) { action in
                            Label(action.displayName, systemImage: action.systemImage).tag(action)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("Apple Pencil — Squeeze")
                } footer: {
                    Text("Apple Pencil Pro on iPadOS 17.5 or later.")
                }

                Section {
                    fingerRow(icon: "hand.point.up.left.fill",
                              title: "Two-finger tap",
                              detail: "Play / Pause")
                    fingerRow(icon: "hand.draw.fill",
                              title: "Three-finger swipe up",
                              detail: "Clear canvas")
                } header: {
                    Text("Finger Gestures")
                } footer: {
                    Text("Finger gestures fire on the canvas — keep drawing mode on to use them.")
                }
            }
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func fingerRow(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
