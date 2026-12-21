import SwiftUI

/// Cross-promotion for Ian Richardson's coaching apps, surfaced from Help and the import menu.
struct MoreCoachingToolsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MoreCoachingToolsContent()
                .navigationTitle("More Coaching Tools")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct MoreCoachingToolsContent: View {
    var body: some View {
        List {
            Section {
                ForEach(IanRichardsonApps.listings) { listing in
                    CoachingToolRow(listing: listing) {
                        IanRichardsonApps.open(listing)
                    }
                }
            } header: {
                Text("More Coaching Tools")
            } footer: {
                Text("StuntScope opens in an App Store sheet so you can stay in Vid-e-Note. Other titles open Ian Richardson's App Store developer page.")
            }

            Section {
                Button {
                    IanRichardsonApps.openDeveloperPage()
                } label: {
                    Label("All apps on the App Store", systemImage: "arrow.up.forward.app")
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

struct CoachingToolRow: View {
    let listing: IanRichardsonApps.Listing
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: listing.systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(listing.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                        if listing.usesInAppStoreSheet {
                            Text("App Store")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .foregroundStyle(.tint)
                        }
                    }
                    Text(listing.subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityHint(listing.usesInAppStoreSheet ? "Opens the App Store product sheet." : "Opens the developer page on the App Store.")
    }
}

/// Compact StuntScope call-to-action for embedding in Help.
struct MoreCoachingToolsHelpSection: View {
    var body: some View {
        Section {
            CoachingToolRow(listing: IanRichardsonApps.stuntScope) {
                IanRichardsonApps.open(IanRichardsonApps.stuntScope)
            }
            NavigationLink {
                MoreCoachingToolsContent()
                    .navigationTitle("More Coaching Tools")
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                Label("Browse all coaching tools", systemImage: "square.grid.2x2")
            }
        } header: {
            Text("More Coaching Tools")
        } footer: {
            Text("Companion apps from the same developer — including StuntScope for instant stunt and tumbling replay.")
        }
    }
}