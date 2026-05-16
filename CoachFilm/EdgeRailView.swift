import SwiftUI

/// Procreate-style vertical rail pinned to the edge of the screen.
/// Lays out a column of `RailTile`s (and optional dividers) with a glass background.
struct EdgeRailView<Content: View>: View {
    let content: Content
    var width: CGFloat = Theme.Metrics.railWidth
    var onLongPress: (() -> Void)? = nil

    init(width: CGFloat = Theme.Metrics.railWidth,
         onLongPress: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content) {
        self.width = width
        self.onLongPress = onLongPress
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 6) {
            content
        }
        .padding(.vertical, 10)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .glassSurface(cornerRadius: 18)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55)
                .onEnded { _ in onLongPress?() }
        )
    }
}

/// Visual styles for a rail tile.
enum RailTileStyle {
    case neutral
    case selected            // amber-tinted, used for the active tool
    case live                // coral, pulses when active
    case danger              // coral outline, used for Clear
    case selectedDanger      // selected but in coral (eraser when active)
}

/// 44 x 44 rail tile — icon-only by default, optional small badge label below for numerals (Speed).
struct RailTile: View {
    let systemImage: String?
    var customLabel: String? = nil          // for the speed tile ("1.0x")
    var style: RailTileStyle = .neutral
    var isPulsing: Bool = false
    var iconColor: Color? = nil             // used by the color-swatch tile to show ink color
    var isCustomizing: Bool = false
    var onHide: (() -> Void)? = nil
    var wobblePhase: Double = 0             // 0–1, staggers wobble start
    let action: () -> Void

    @State private var pulse = false
    @State private var wobbleForward = false

    var body: some View {
        Button(action: { if !isCustomizing { action() } }) {
            tileContent
                .frame(width: Theme.Metrics.tileSize, height: Theme.Metrics.tileSize)
                .background(background, in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                        .stroke(
                            isCustomizing ? Theme.Palette.accent.opacity(0.85) : borderColor,
                            style: isCustomizing
                                ? StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                                : StrokeStyle(lineWidth: 1)
                        )
                )
                .overlay(alignment: .topLeading) {
                    if isCustomizing, let hide = onHide {
                        Button(action: hide) {
                            Text("−")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 18, height: 18)
                                .background(Theme.Palette.accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: -5, y: -5)
                    }
                }
                .scaleEffect(isPulsing && pulse ? 1.06 : 1.0)
                .opacity(isPulsing ? (pulse ? 1.0 : 0.65) : 1.0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(isCustomizing ? (wobbleForward ? 1.2 : -1.2) : 0))
        .animation(
            isCustomizing
                ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true).delay(wobblePhase * 0.3)
                : .default,
            value: wobbleForward
        )
        .onAppear {
            if isCustomizing { wobbleForward = true }
            guard isPulsing else { return }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: isPulsing) { _, newValue in
            if newValue {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            } else {
                pulse = false
            }
        }
        .onChange(of: isCustomizing) { _, customizing in
            wobbleForward = customizing
        }
    }

    @ViewBuilder
    private var tileContent: some View {
        if let label = customLabel {
            Text(label)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(foregroundColor)
        } else if let icon = systemImage {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(iconColor ?? foregroundColor)
        }
    }

    private var background: Color {
        switch style {
        case .neutral:          return Color.white.opacity(0.06)
        case .selected:         return Theme.Palette.accent.opacity(0.22)
        case .live:             return Theme.Palette.accent2.opacity(0.22)
        case .danger:           return Color.white.opacity(0.06)
        case .selectedDanger:   return Theme.Palette.accent2.opacity(0.22)
        }
    }

    private var borderColor: Color {
        switch style {
        case .neutral:          return Color.white.opacity(0.10)
        case .selected:         return Theme.Palette.accent.opacity(0.85)
        case .live:             return Theme.Palette.accent2.opacity(0.85)
        case .danger:           return Theme.Palette.accent2.opacity(0.55)
        case .selectedDanger:   return Theme.Palette.accent2.opacity(0.85)
        }
    }

    private var foregroundColor: Color {
        switch style {
        case .neutral:          return Theme.Palette.txt
        case .selected:         return Theme.Palette.accent
        case .live:             return Theme.Palette.accent2
        case .danger:           return Theme.Palette.accent2
        case .selectedDanger:   return Theme.Palette.accent2
        }
    }
}

/// Floating status pill at top-center: shows mark count and timecode.
struct StatusPill: View {
    let markCount: Int
    let currentTime: Double
    let duration: Double

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.Palette.accent)
                .frame(width: 6, height: 6)
            Text("\(markCount) \(markCount == 1 ? "mark" : "marks")")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(Theme.Palette.txt)
            Text("·")
                .foregroundStyle(Theme.Palette.txtDim)
            Text("\(timeString(currentTime)) / \(timeString(duration))")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.Palette.txtDim)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(cornerRadius: Theme.Metrics.pillRadius)
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
