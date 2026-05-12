import SwiftUI

/// Flyout popover shown when the user taps a Pen, Highlight, or Color tile in the rail.
/// Presents COLOR and SIZE sections for picking ink color and stroke size.
struct ToolFlyoutView: View {
    let currentColor: UIColor
    let currentSize: CGFloat
    let onColorPick: (UIColor) -> Void
    let onSizePick: (CGFloat) -> Void

    static let sizeOptions: [CGFloat] = [3.0, 6.0, 9.0, 14.0]

    private let columns = Array(repeating: GridItem(.fixed(36), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            colorSection
            sizeSection
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 220)
        .glassSurface(cornerRadius: 14)
    }

    // MARK: – Color section

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("COLOR")
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Theme.Palette.ink, id: \.self) { swatch in
                    let selected = approxEqual(currentColor, swatch)
                    Button {
                        onColorPick(swatch)
                    } label: {
                        Circle()
                            .fill(Color(swatch))
                            .frame(width: 28, height: 28)
                            .overlay(
                                Circle()
                                    .stroke(
                                        selected ? Theme.Palette.accent : Color.white.opacity(0.3),
                                        lineWidth: selected ? 2 : 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: – Size section

    private var sizeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("SIZE")
            HStack(spacing: 0) {
                ForEach(0..<Self.sizeOptions.count, id: \.self) { idx in
                    let size = Self.sizeOptions[idx]
                    let selected = abs(size - currentSize) < 0.5
                    let diameter = max(size * 2.0, 8.0)
                    Button {
                        onSizePick(size)
                    } label: {
                        ZStack {
                            // Hit-target frame so equal spacing works across different dot sizes
                            Color.clear
                                .frame(width: 44, height: 44)
                            Circle()
                                .fill(Color(currentColor))
                                .frame(width: diameter, height: diameter)
                                .overlay(
                                    Circle()
                                        .stroke(
                                            selected ? Theme.Palette.accent : Color.white.opacity(0.1),
                                            lineWidth: selected ? 1.5 : 1
                                        )
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    if idx < Self.sizeOptions.count - 1 {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    // MARK: – Helpers

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption2, design: .monospaced))
            .tracking(1.2)
            .foregroundStyle(Theme.Palette.txtDim)
    }

    /// Approximate RGBA equality with 0.01 tolerance to handle UIColor representation quirks.
    private func approxEqual(_ a: UIColor, _ b: UIColor) -> Bool {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return false }
        return abs(r1 - r2) < 0.01 && abs(g1 - g2) < 0.01
            && abs(b1 - b2) < 0.01 && abs(a1 - a2) < 0.01
    }
}

#Preview {
    ToolFlyoutView(
        currentColor: Theme.Palette.ink[0],
        currentSize: 6.0,
        onColorPick: { _ in },
        onSizePick: { _ in }
    )
    .padding()
    .background(Color.gray)
}
