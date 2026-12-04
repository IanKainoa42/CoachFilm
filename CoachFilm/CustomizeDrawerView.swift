import SwiftUI

struct CustomizeDrawerView: View {
    @ObservedObject var prefs: CustomizePreferences
    let allHideableTools: [(id: String, icon: String, label: String)]
    var overflowToolIDs: Set<String> = []
    var onTapOverflowTool: ((String) -> Void)? = nil
    var onDragHiddenTool: ((String, CGPoint) -> Void)? = nil
    var onDropHiddenTool: ((String) -> Void)? = nil

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                hiddenToolsSection
                Divider().overlay(Theme.Palette.railBorder)
                handednessSection
                railSizeSection
                autoDimSection
            }
            .padding(16)
        }
        .frame(width: 240)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.Palette.railBG)
        .overlay(
            Rectangle()
                .frame(width: 1)
                .foregroundStyle(Theme.Palette.railBorder),
            alignment: .leading
        )
    }

    // MARK: — Hidden Tools

    private var hiddenToolsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("HIDDEN TOOLS · TAP TO RESTORE")

            let hiddenList = allHideableTools.filter { prefs.hiddenTools.contains($0.id) }
            let overflowList = allHideableTools.filter {
                overflowToolIDs.contains($0.id) && !prefs.hiddenTools.contains($0.id)
            }

            if hiddenList.isEmpty && overflowList.isEmpty {
                Text("All tools visible")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                if !hiddenList.isEmpty {
                    toolGrid(hiddenList, isOverflow: false)
                }

                if !overflowList.isEmpty {
                    sectionLabel("OFF-SCREEN ON THIS IPHONE · TAP TO SWAP IN")
                        .padding(.top, hiddenList.isEmpty ? 0 : 6)
                    toolGrid(overflowList, isOverflow: true)
                }
            }
        }
    }

    private func toolGrid(_ tools: [(id: String, icon: String, label: String)], isOverflow: Bool) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 8
        ) {
            ForEach(tools, id: \.id) { tool in
                hiddenToolTile(tool: tool, isOverflow: isOverflow)
            }
        }
    }

    private func hiddenToolTile(tool: (id: String, icon: String, label: String), isOverflow: Bool) -> some View {
        Button {
            if isOverflow {
                onTapOverflowTool?(tool.id)
            } else {
                prefs.hiddenTools.remove(tool.id)
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tool.icon)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.Palette.txt)
                Text(tool.label)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .lineLimit(1)
            }
            .frame(width: 44, height: 44)
            .frame(maxWidth: .infinity)
            .glassSurface(cornerRadius: Theme.Metrics.tileRadius)
        }
        .buttonStyle(.plain)
        .highPriorityGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("filmRoom"))
                .onChanged { value in
                    onDragHiddenTool?(tool.id, value.location)
                }
                .onEnded { _ in
                    onDropHiddenTool?(tool.id)
                }
        )
    }

    // MARK: — Handedness

    private var handednessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("HANDEDNESS")
            segControl(
                options: [false, true],
                labels: ["Right", "Left"],
                selected: prefs.lefty,
                onPick: { prefs.lefty = $0 }
            )
        }
    }

    // MARK: — Rail Size

    private var railSizeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("RAIL SIZE")
            segControl(
                options: RailSize.allCases,
                labels: RailSize.allCases.map { $0.rawValue.capitalized },
                selected: prefs.railSize,
                onPick: { prefs.railSize = $0 }
            )
        }
    }

    // MARK: — Auto-Dim

    private var autoDimSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("AUTO-DIM WHILE DRAWING")
            segControl(
                options: [false, true],
                labels: ["Off", "On"],
                selected: prefs.dimRails,
                onPick: { prefs.dimRails = $0 }
            )
        }
    }

    // MARK: — Helpers

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption2, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(Theme.Palette.txtDim)
    }

    @ViewBuilder
    private func segControl<T: Equatable & Hashable>(
        options: [T],
        labels: [String],
        selected: T,
        onPick: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(zip(options, labels)), id: \.0) { option, label in
                let isSelected = option == selected
                Button {
                    onPick(option)
                } label: {
                    Text(label)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(isSelected ? Color.black : Theme.Palette.txtDim)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(
                            isSelected
                                ? Theme.Palette.accent.opacity(0.9)
                                : Theme.Palette.railBG,
                            in: RoundedRectangle(cornerRadius: Theme.Metrics.pillRadius)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Metrics.pillRadius)
                                .stroke(Theme.Palette.railBorder, lineWidth: isSelected ? 0 : 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
