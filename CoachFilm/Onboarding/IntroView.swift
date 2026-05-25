import SwiftUI

// MARK: - Screen model

/// The four first-launch onboarding screens, per the design handoff.
enum IntroScreen: Int, CaseIterable, Identifiable {
    case welcome, annotate, timeLock, liveMode

    var id: Int { rawValue }

    /// Accent used for the eyebrow dot, active page dot, and CTA. Coral on the
    /// live-mode screen, amber everywhere else.
    var accent: Color {
        self == .liveMode ? Theme.Palette.accent2 : Theme.Palette.accent
    }

    /// Localized eyebrow label (rendered uppercase via styling).
    var eyebrowLabel: String {
        switch self {
        case .welcome:  return String(localized: "Welcome")
        case .annotate: return String(localized: "Annotate")
        case .timeLock: return String(localized: "Time-lock")
        case .liveMode: return String(localized: "Live mode")
        }
    }

    /// The "01 / 04" progress fragment of the eyebrow (not localized).
    var indexFragment: String {
        String(format: "%02d / %02d", rawValue + 1, IntroScreen.allCases.count)
    }

    /// Localized call-to-action label (rendered uppercase via styling).
    var ctaLabel: String {
        switch self {
        case .welcome:  return String(localized: "Get started")
        case .annotate, .timeLock: return String(localized: "Next")
        case .liveMode: return String(localized: "Start annotating")
        }
    }

    /// Localized body copy.
    var body: String {
        switch self {
        case .welcome:
            return String(localized: "Vid-E-Note turns any clip into a visual note. Pause the video, draw on the frame, and make your point — Apple Pencil first.")
        case .annotate:
            return String(localized: "Pen, highlighter, lines, ellipses, angle measurements. Eight inks and your favourite tools always one tap away on the left edge.")
        case .timeLock:
            return String(localized: "Every annotation lives on the timeline as a ribbon. Drag its edges to set when it appears and disappears. Scrub past, scrub back — it returns on cue.")
        case .liveMode:
            return String(localized: "Tap the flame and your marks fade after three seconds. Built for talking through a moment live — no scrubbing back to wipe the board.")
        }
    }

    /// Horizontal placement of the floating card within the landscape frame.
    var cardAlignment: HorizontalAlignment {
        switch self {
        case .welcome:  return .center
        case .annotate: return .trailing
        case .timeLock: return .leading
        case .liveMode: return .trailing
        }
    }
}

// MARK: - Callout anchor plumbing

private enum IntroAnchorRole: Hashable { case card, target }

private struct IntroAnchorKey: PreferenceKey {
    static let defaultValue: [IntroAnchorRole: Anchor<CGRect>] = [:]
    static func reduce(value: inout [IntroAnchorRole: Anchor<CGRect>],
                       nextValue: () -> [IntroAnchorRole: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private extension View {
    /// Publish this view's bounds under `role` when `active`, for callout drawing.
    func introAnchor(_ role: IntroAnchorRole, active: Bool = true) -> some View {
        anchorPreference(key: IntroAnchorKey.self, value: .bounds) { anchor in
            active ? [role: anchor] : [:]
        }
    }
}

// MARK: - IntroView

/// First-launch onboarding overlay. Renders a dimmed, non-interactive replica of
/// the FilmRoom chrome (landscape only) behind a floating glass marketing card.
/// `onComplete` is invoked by both "Skip" and the final "Start annotating" CTA.
struct IntroView: View {
    let onComplete: () -> Void

    @State private var screen: IntroScreen = .welcome

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var transitionAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.28)
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                Theme.Palette.screenBG.ignoresSafeArea()

                IntroChrome(screen: screen, isLandscape: isLandscape, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
                    .transition(.opacity)

                dimOverlay
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // Top page chrome: wordmark (landscape only) + Skip (always, interactive).
                VStack {
                    HStack(alignment: .top) {
                        if isLandscape { wordmarkPill }
                        Spacer()
                        skipPill
                    }
                    .padding(.top, 22)
                    .padding(.horizontal, isLandscape ? 88 : 16)
                    Spacer()
                }

                cardLayer(isLandscape: isLandscape, size: geo.size)
            }
            .overlayPreferenceValue(IntroAnchorKey.self) { prefs in
                if isLandscape {
                    calloutOverlay(prefs: prefs, in: geo)
                        .allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }

    // MARK: Top chrome

    private var dimOverlay: some View {
        LinearGradient(
            stops: [
                .init(color: Theme.Palette.screenBG.opacity(0.35), location: 0),
                .init(color: Theme.Palette.screenBG.opacity(0.55), location: 0.6),
                .init(color: Theme.Palette.screenBG.opacity(0.70), location: 1.0)
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var wordmarkPill: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().fill(Theme.Palette.accent).frame(width: 22, height: 22)
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(.black)
            }
            Text("VID-E-NOTE")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .tracking(1.3)
                .foregroundStyle(Theme.Palette.txt)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .glassSurface(cornerRadius: 14)
    }

    private var skipPill: some View {
        Button(action: onComplete) {
            Text("SKIP")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(Theme.Palette.txtDim)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .glassSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Skip onboarding"))
    }

    // MARK: Card

    private func cardLayer(isLandscape: Bool, size: CGSize) -> some View {
        // Landscape: per-screen left/right/center alignment with a 96pt edge inset.
        // Portrait: pin the card near the bottom so the video frame + demo drawings
        // stay visible above it (avoids covering them with a centered card).
        let alignment: Alignment
        var padEdge: Edge.Set = []
        var padAmount: CGFloat = 0
        if isLandscape {
            switch screen.cardAlignment {
            case .leading:  alignment = .leading;  padEdge = .leading;  padAmount = 96
            case .trailing: alignment = .trailing; padEdge = .trailing; padAmount = 96
            default:        alignment = .center
            }
        } else {
            alignment = .bottom
            padEdge = .bottom
            padAmount = 28
        }

        // NOTE: position via .frame(alignment:) — do NOT wrap in a ZStack with a
        // full-screen `Color.clear`, which is hit-testable and would swallow taps
        // meant for the Skip pill sitting in the layer below this one.
        return IntroCard(
            screen: screen,
            reduceTransparency: reduceTransparency,
            cardWidth: isLandscape ? 420 : min(size.width - 48, 420),
            onPrimary: advance
        )
        .introAnchor(.card)
        .padding(padEdge, padAmount)
        .id(screen)
        .transition(.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    // MARK: Callout

    @ViewBuilder
    private func calloutOverlay(prefs: [IntroAnchorRole: Anchor<CGRect>], in geo: GeometryProxy) -> some View {
        if let target = prefs[.target], let card = prefs[.card],
           let label = calloutLabel {
            CalloutView(
                cardRect: geo[card],
                targetRect: geo[target],
                accent: screen.accent,
                label: label
            )
            .transition(.opacity)
        }
    }

    private var calloutLabel: String? {
        switch screen {
        case .annotate: return String(localized: "LEFT RAIL")
        case .timeLock: return String(localized: "ANNOTATION RIBBON")
        case .liveMode: return String(localized: "LIVE MODE")
        case .welcome:  return nil
        }
    }

    // MARK: Navigation

    private func advance() {
        guard let next = IntroScreen(rawValue: screen.rawValue + 1) else {
            onComplete()
            return
        }
        withAnimation(transitionAnimation) { screen = next }
    }
}

// MARK: - Floating card

private struct IntroCard: View {
    let screen: IntroScreen
    let reduceTransparency: Bool
    let cardWidth: CGFloat
    let onPrimary: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            eyebrow
            headline
                .font(.system(size: 40, weight: .heavy))
                .tracking(-1.2)
                .fixedSize(horizontal: false, vertical: true)
            Text(screen.body)
                .font(.system(size: 15.5))
                .foregroundStyle(Theme.Palette.txt.opacity(0.72))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            footer

            HStack(alignment: .center) {
                PageDots(count: IntroScreen.allCases.count,
                         active: screen.rawValue,
                         accent: screen.accent,
                         animate: !reduceTransparency)
                Spacer(minLength: 16)
                ctaButton
            }
            .padding(.top, 4)
        }
        .padding(32)
        .frame(width: cardWidth, alignment: .leading)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 28)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 40, x: 0, y: 30)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if reduceTransparency {
            RoundedRectangle(cornerRadius: 28).fill(Theme.Palette.screenEdge)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 28).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 28)
                    .fill(Color(red: 0.078, green: 0.078, blue: 0.094).opacity(0.74))
            }
        }
    }

    private var eyebrow: some View {
        HStack(spacing: 6) {
            Circle().fill(screen.accent).frame(width: 5, height: 5)
            Text("\(screen.eyebrowLabel) · \(screen.indexFragment)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.8)
                .textCase(.uppercase)
                .foregroundStyle(screen.accent)
        }
    }

    /// Headline with the design's italic (and, on live mode, coral) emphasis runs.
    private var headline: Text {
        switch screen {
        case .welcome:
            return Text(verbatim: "Show, don't tell. ")
                + Text(verbatim: "Make your point.").italic()
        case .annotate:
            return Text(verbatim: "Draw on any frame.")
        case .timeLock:
            return Text(verbatim: "Marks know ")
                + Text(verbatim: "their").italic()
                + Text(verbatim: " moment.")
        case .liveMode:
            return Text(verbatim: "Drawn fast. Gone ")
                + Text(verbatim: "cleanly.").italic().foregroundColor(Theme.Palette.accent2)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch screen {
        case .annotate: EightInksRow()
        case .timeLock: StatsRow()
        case .liveMode: ShortcutCard()
        case .welcome:  EmptyView()
        }
    }

    private var ctaButton: some View {
        Button(action: onPrimary) {
            HStack(spacing: 8) {
                Text(screen.ctaLabel)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .textCase(.uppercase)
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(screen.accent, in: Capsule())
            .shadow(color: screen.accent.opacity(0.32), radius: 11, x: 0, y: 8)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var accessibilityText: String {
        "\(screen.eyebrowLabel), screen \(screen.rawValue + 1) of \(IntroScreen.allCases.count). \(screen.body)"
    }
}

// MARK: - Page dots

private struct PageDots: View {
    let count: Int
    let active: Int
    let accent: Color
    let animate: Bool

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == active ? accent : Color.white.opacity(0.30))
                    .frame(width: i == active ? 22 : 6, height: 6)
                    .animation(animate ? .easeOut(duration: 0.2) : nil, value: active)
            }
        }
    }
}

// MARK: - Card footers

private struct EightInksRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("EIGHT INKS")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(Theme.Palette.txtDim)
            HStack(spacing: 10) {
                ForEach(Array(Theme.Palette.ink.enumerated()), id: \.offset) { idx, ink in
                    Circle()
                        .fill(Color(ink))
                        .frame(width: 22, height: 22)
                        .overlay {
                            if idx == 0 {
                                Circle().stroke(Color.white, lineWidth: 2).padding(2)
                            } else {
                                Circle().stroke(Color.white.opacity(0.15), lineWidth: 1)
                            }
                        }
                        .overlay {
                            if idx == 0 {
                                Circle().stroke(Theme.Palette.accent.opacity(0.6), lineWidth: 2)
                                    .padding(-2)
                            }
                        }
                }
            }
        }
    }
}

private struct StatsRow: View {
    private let stats: [(value: String, label: String)] = [
        ("3.0s", String(localized: "Default hold")),
        ("∞", String(localized: "Marks per clip")),
        ("0.25×", String(localized: "Slow-mo min"))
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ForEach(stats, id: \.label) { stat in
                VStack(alignment: .leading, spacing: 4) {
                    Text(stat.value)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Theme.Palette.txt)
                    Text(stat.label)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(1.5)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.Palette.txtDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ShortcutCard: View {
    private let rows: [(key: String, value: String)] = [
        ("Double-tap pencil", String(localized: "Toggle eraser")),
        ("Squeeze pencil", String(localized: "Toggle drawing")),
        ("Two-finger tap", String(localized: "Play / pause")),
        ("Two-finger swipe ↑", String(localized: "Clear board"))
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PENCIL & GESTURE SHORTCUTS")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(Theme.Palette.txtDim)
                .padding(.bottom, 10)

            ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                if idx > 0 {
                    Divider().overlay(Color.white.opacity(0.06))
                }
                HStack {
                    Text(row.key)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.Palette.txt)
                    Spacer(minLength: 12)
                    Text(row.value)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.Palette.txtDim)
                }
                .padding(.vertical, 8)
            }
        }
        .padding(16)
        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Theme.Palette.railBorder, lineWidth: 1)
        )
    }
}

// MARK: - Callout

private struct CalloutView: View {
    let cardRect: CGRect
    let targetRect: CGRect
    let accent: Color
    let label: String

    var body: some View {
        let target = CGPoint(x: targetRect.midX, y: targetRect.midY)
        // Anchor on the card edge facing the target.
        let cardEdge = CGPoint(
            x: target.x < cardRect.minX ? cardRect.minX
              : target.x > cardRect.maxX ? cardRect.maxX
              : cardRect.midX,
            y: min(max(target.y, cardRect.minY + 24), cardRect.maxY - 24)
        )
        let control = CGPoint(x: (cardEdge.x + target.x) / 2, y: cardEdge.y)

        ZStack {
            Path { p in
                p.move(to: cardEdge)
                p.addQuadCurve(to: target, control: control)
            }
            .stroke(accent.opacity(0.9),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 4]))

            // Target ring + filled dot
            Circle()
                .stroke(accent, lineWidth: 1.5)
                .frame(width: 12, height: 12)
                .position(target)
            Circle()
                .fill(accent)
                .frame(width: 5, height: 5)
                .position(target)

            // Card-side label box
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color(red: 0.078, green: 0.078, blue: 0.094).opacity(0.85),
                            in: RoundedRectangle(cornerRadius: 4))
                .overlay(
                    RoundedRectangle(cornerRadius: 4).stroke(accent, lineWidth: 1)
                )
                .fixedSize()
                .position(x: cardEdge.x + (target.x < cardEdge.x ? -52 : 52),
                          y: cardEdge.y - 14)
        }
    }
}

// MARK: - Static chrome replica

/// Orientation router. Renders the full edge-rail chrome in landscape and a
/// portrait FilmRoom replica in portrait — never blank, so rotating mid-intro
/// swaps between two complete layouts instead of dropping to a card on black.
private struct IntroChrome: View {
    let screen: IntroScreen
    let isLandscape: Bool
    let reduceMotion: Bool

    var body: some View {
        if isLandscape {
            LandscapeIntroChrome(screen: screen, reduceMotion: reduceMotion)
        } else {
            PortraitIntroChrome(screen: screen, reduceMotion: reduceMotion)
        }
    }
}

private struct LandscapeIntroChrome: View {
    let screen: IntroScreen
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .top) {
            DemoAnnotations(screen: screen, reduceMotion: reduceMotion)
                .id(screen)
                .padding(.horizontal, Theme.Metrics.railWidth + 24)
                .padding(.vertical, 32)

            HStack(spacing: 0) {
                leftRail.padding(.leading, 8).padding(.vertical, 16)
                Spacer(minLength: 0)
                rightRail.padding(.trailing, 8).padding(.vertical, 16)
            }

            VStack {
                StatusPill(markCount: state.marks,
                           currentTime: state.time,
                           duration: state.duration)
                    .padding(.top, 18)

                Spacer()

                IntroTransportBar(screen: screen)
                    .padding(.horizontal, Theme.Metrics.railWidth + 24)
                    .padding(.bottom, 16)
            }
        }
    }

    // Per-screen status values.
    private var state: (marks: Int, time: Double, duration: Double) {
        switch screen {
        case .welcome:  return (0, 0, 10)
        case .annotate: return (3, 24, 258)
        case .timeLock: return (4, 62, 258)
        case .liveMode: return (0, 24, 258)
        }
    }

    private var penSelected: Bool { screen == .annotate || screen == .liveMode }
    private var ellipseSelected: Bool { screen == .timeLock }
    private var liveOn: Bool { screen == .liveMode }

    private var leftRail: some View {
        EdgeRailView {
            tile("square.and.arrow.down")
            railGap
            RailTile(systemImage: "flame.fill",
                     style: liveOn ? .live : .neutral,
                     isPulsing: liveOn && !reduceMotion) {}
                .introAnchor(.target, active: screen == .liveMode)
            RailTile(systemImage: "circle.fill", iconColor: Theme.Palette.accent) {}
            RailTile(systemImage: "pencil.tip",
                     style: penSelected ? .selected : .neutral) {}
                .introAnchor(.target, active: screen == .annotate)
            tile("eraser")
            tile("line.diagonal")
            tile("rectangle")
            RailTile(systemImage: "circle",
                     style: ellipseSelected ? .selected : .neutral) {}
            tile("angle")
            Spacer(minLength: 0)
            tile("gearshape")
        }
    }

    private var rightRail: some View {
        EdgeRailView {
            tile("square.and.arrow.up")
            railGap
            tile("arrow.uturn.backward")
            tile("arrow.uturn.forward")
            RailTile(systemImage: "trash", style: .danger) {}
            Spacer(minLength: 0)
            RailTile(systemImage: nil, customLabel: "1.0×") {}
        }
    }

    private func tile(_ symbol: String) -> some View {
        RailTile(systemImage: symbol) {}
    }

    private var railGap: some View { Color.clear.frame(height: 8) }
}

// MARK: - Portrait chrome replica

/// Static replica of FilmRoomView.portraitLayout (top bar, video frame with
/// demo drawings, tool dock, scrub strip, transport). Shown behind the intro
/// card in portrait so rotating mid-intro never blanks the app.
private struct PortraitIntroChrome: View {
    let screen: IntroScreen
    let reduceMotion: Bool

    private enum DockTint { case neutral, selected, live, danger }

    private var state: (marks: Int, time: Double, duration: Double) {
        switch screen {
        case .welcome:  return (0, 0, 10)
        case .annotate: return (3, 24, 258)
        case .timeLock: return (4, 62, 258)
        case .liveMode: return (0, 24, 258)
        }
    }
    private var penSelected: Bool { screen == .annotate || screen == .liveMode }
    private var shapesSelected: Bool { screen == .timeLock }
    private var liveOn: Bool { screen == .liveMode }
    private var playhead: CGFloat {
        switch screen {
        case .welcome:             return 0
        case .annotate, .liveMode: return 0.09
        case .timeLock:            return 0.28
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            topBar
            videoFrame
            toolDock
            scrubStrip
            transport
        }
        .padding(.horizontal, Theme.Metrics.standardPad)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            chromeIcon("square.and.arrow.down")
            Spacer()
            StatusPill(markCount: state.marks, currentTime: state.time, duration: state.duration)
            Spacer()
            // Right slot left clear so the Skip pill overlay doesn't collide.
            Color.clear.frame(width: 44, height: 44)
        }
        .frame(height: 56)
    }

    private var videoFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Metrics.videoRadius)
                .fill(Color.black.opacity(0.6))
            DemoAnnotations(screen: screen, reduceMotion: reduceMotion)
                .id(screen)
                .padding(8)
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.videoRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Metrics.videoRadius)
                .stroke(Theme.Palette.railBorder, lineWidth: 1)
        )
    }

    private var toolDock: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: Theme.Metrics.tightGap), count: 9)
        return LazyVGrid(columns: cols, spacing: Theme.Metrics.tightGap) {
            dockTile("pencil.tip", "Pen", selected: penSelected)
            dockTile("highlighter", "Highlight")
            dockColorTile
            dockTile("eraser", "Eraser")
            dockTile(shapesSelected ? "circle" : "square.on.circle", "Shapes", selected: shapesSelected)
            dockTile("flame.fill", "Live", selected: liveOn, tint: .live)
            dockTile("arrow.uturn.backward", "Undo")
            dockTile("arrow.uturn.forward", "Redo")
            dockTile("trash", "Clear", tint: .danger)
        }
        .padding(10)
        .glassSurface(cornerRadius: 14)
    }

    private var scrubStrip: some View {
        VStack(spacing: 6) {
            IntroRibbonStrip(screen: screen).frame(height: 28)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                    Capsule().fill(Theme.Palette.accent).frame(width: w * playhead, height: 4)
                    Circle().fill(.white).frame(width: 12, height: 12).offset(x: max(0, w * playhead - 6))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: 76)
        .glassSurface(cornerRadius: 14)
    }

    private var transport: some View {
        HStack(spacing: Theme.Metrics.transportGap) {
            squareChip("speaker.wave.2.fill", 16)
            Spacer()
            HStack(spacing: Theme.Metrics.transportGap) {
                squareChip("backward.frame.fill", 18)
                playButton
                squareChip("forward.frame.fill", 18)
            }
            Spacer()
            Text("1.0×")
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.Palette.txt)
                .frame(width: 56, height: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius).stroke(Theme.Palette.railBorder, lineWidth: 1))
        }
    }

    private var playButton: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 64, height: 64)
            .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: Theme.Palette.accent.opacity(0.35), radius: 9, y: 6)
    }

    private var dockColorTile: some View {
        VStack(spacing: 4) {
            Circle().fill(Theme.Palette.accent).frame(width: 20, height: 20)
                .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1.5))
            Text("Color")
                .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(0.5)
                .foregroundStyle(Theme.Palette.txt.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0 / 1.05, contentMode: .fit)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func dockTile(_ icon: String, _ label: String, selected: Bool = false, tint: DockTint = .neutral) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(fg(selected, tint))
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(0.5)
                .foregroundStyle(fg(selected, tint).opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1.0 / 1.05, contentMode: .fit)
        .background(bg(selected, tint), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(border(selected, tint), lineWidth: 1))
    }

    private func bg(_ sel: Bool, _ tint: DockTint) -> Color {
        if sel {
            switch tint {
            case .danger, .live: return Theme.Palette.accent2.opacity(0.22)
            default:             return Theme.Palette.accent.opacity(0.22)
            }
        }
        return Color.white.opacity(0.06)
    }
    private func border(_ sel: Bool, _ tint: DockTint) -> Color {
        if sel {
            switch tint {
            case .danger, .live: return Theme.Palette.accent2.opacity(0.85)
            default:             return Theme.Palette.accent.opacity(0.85)
            }
        }
        switch tint {
        case .danger: return Theme.Palette.accent2.opacity(0.55)
        default:      return Color.white.opacity(0.10)
        }
    }
    private func fg(_ sel: Bool, _ tint: DockTint) -> Color {
        if sel {
            switch tint {
            case .danger, .live: return Theme.Palette.accent2
            default:             return Theme.Palette.accent
            }
        }
        switch tint {
        case .danger: return Theme.Palette.accent2
        default:      return Theme.Palette.txt
        }
    }

    private func chromeIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.Palette.txt)
            .frame(width: 44, height: 44)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius).stroke(Theme.Palette.railBorder, lineWidth: 1))
    }

    private func squareChip(_ name: String, _ size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Theme.Palette.txt)
            .frame(width: 44, height: 44)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius).stroke(Theme.Palette.railBorder, lineWidth: 1))
    }
}

// MARK: - Static transport replica

private struct IntroTransportBar: View {
    let screen: IntroScreen

    var body: some View {
        VStack(spacing: 6) {
            IntroRibbonStrip(screen: screen)
                .frame(height: 28)
                .padding(.horizontal, 4)

            HStack(spacing: 12) {
                chip("speaker.wave.2.fill", size: 15)
                outlineChip("backward.frame.fill")
                playChip
                outlineChip("forward.frame.fill")

                Text(timeString(layout.time))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .frame(width: 44, alignment: .leading)

                scrubber
                    .frame(maxWidth: .infinity)

                Text(timeString(layout.duration))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassSurface(cornerRadius: 18)
    }

    private var layout: (time: Double, duration: Double, playhead: Double) {
        switch screen {
        case .welcome:  return (0, 10, 0.0)
        case .annotate: return (24, 258, 0.09)
        case .timeLock: return (62, 258, 0.28)
        case .liveMode: return (24, 258, 0.09)
        }
    }

    private var scrubber: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 4)
                Capsule().fill(Theme.Palette.accent).frame(width: w * layout.playhead, height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: 12, height: 12)
                    .offset(x: max(0, w * layout.playhead - 6))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 12)
    }

    private var playChip: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 38, height: 38)
            .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 11))
            .shadow(color: Theme.Palette.accent.opacity(0.35), radius: 9, y: 6)
    }

    private func chip(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Theme.Palette.txt)
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.Palette.railBorder, lineWidth: 1))
    }

    private func outlineChip(_ symbol: String) -> some View {
        chip(symbol, size: 16)
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Static annotation ribbons + playhead for the transport replica.
private struct IntroRibbonStrip: View {
    let screen: IntroScreen

    /// (start%, end%, isActive)
    private var ribbons: [(Double, Double, Bool)] {
        switch screen {
        case .welcome:  return []
        case .annotate: return [(0.06, 0.14, true), (0.28, 0.38, false), (0.62, 0.74, false)]
        case .timeLock: return [(0.04, 0.16, false), (0.22, 0.36, true), (0.48, 0.60, false), (0.70, 0.88, false)]
        case .liveMode: return []
        }
    }

    private var playhead: Double {
        switch screen {
        case .welcome:  return 0.0
        case .annotate: return 0.09
        case .timeLock: return 0.28
        case .liveMode: return 0.09
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h: CGFloat = 22
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.06))
                    .frame(height: h)

                ForEach(Array(ribbons.enumerated()), id: \.offset) { idx, r in
                    let x = CGFloat(r.0) * w
                    let width = max(8, CGFloat(r.1 - r.0) * w)
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.yellow.opacity(r.2 ? 0.55 : 0.28))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(Color.yellow.opacity(r.2 ? 0.95 : 0.55), lineWidth: r.2 ? 2 : 1)
                        )
                        .frame(width: width, height: h)
                        .offset(x: x)
                        .introAnchor(.target, active: screen == .timeLock && r.2)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 1.5, height: h + 6)
                    .offset(x: CGFloat(playhead) * w - 0.75, y: -3)
            }
            .frame(height: h + 6)
        }
    }
}

// MARK: - Demo annotations (Path primitives, not PencilKit)

/// Decorative annotations drawn directly as paths over the demo video surface.
/// Deliberately avoids seeding a real `AnnotationStore` / `PencilCanvasView`
/// (fragile area) — these are static marketing visuals only.
private struct DemoAnnotations: View {
    let screen: IntroScreen
    var reduceMotion: Bool = false

    /// Drives the draw-on (`.trim`) animation for screens 2 & 3.
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            ZStack {
                switch screen {
                case .welcome:
                    EmptyView()
                case .annotate:
                    routeArc(in: s, color: .yellow)
                    coralEllipse(in: s, opacity: 1.0)
                    angleMark(in: s)
                case .timeLock:
                    routeArc(in: s, color: .yellow)
                    coralEllipse(in: s, opacity: 1.0)
                    timeAnchorRing(in: s)
                case .liveMode:
                    fadingStroke(in: s)
                    coralEllipseStatic(in: s, opacity: 0.12)
                }
            }
        }
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                progress = 0
                withAnimation(.easeInOut(duration: 1.7)) { progress = 1 }
            }
        }
    }

    /// Maps the master 0→1 progress into a local 0→1 window, so the strokes
    /// draw one after another (deliberate) instead of all at once (which read
    /// as random/janky). Windows: arc 0–0.42, ellipse 0.40–0.70, angle/ring 0.68–1.
    private func phase(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        max(0, min(1, (progress - a) / (b - a)))
    }

    /// Opacity for an end-of-stroke flourish (arrowhead, angle label): fades in
    /// over the last 30% of its stroke's own progress.
    private func tail(_ p: CGFloat) -> Double {
        Double(max(0, min(1, (p - 0.7) / 0.3)))
    }

    private func routeArc(in s: CGSize, color: Color) -> some View {
        let start = CGPoint(x: s.width * 0.10, y: s.height * 0.80)
        let end = CGPoint(x: s.width * 0.60, y: s.height * 0.34)
        let control = CGPoint(x: s.width * 0.30, y: s.height * 0.30)
        let p = phase(0, 0.42)
        return ZStack {
            Path { pt in
                pt.move(to: start)
                pt.addQuadCurve(to: end, control: control)
            }
            .trim(from: 0, to: p)
            .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            arrowhead(at: end, from: control, color: color)
                .opacity(tail(p))
        }
    }

    private func arrowhead(at tip: CGPoint, from: CGPoint, color: Color) -> some View {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 14
        let spread: CGFloat = 0.5
        let p1 = CGPoint(x: tip.x - len * cos(angle - spread), y: tip.y - len * sin(angle - spread))
        let p2 = CGPoint(x: tip.x - len * cos(angle + spread), y: tip.y - len * sin(angle + spread))
        return Path { p in
            p.move(to: p1); p.addLine(to: tip); p.addLine(to: p2)
        }
        .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    private func coralEllipse(in s: CGSize, opacity: Double) -> some View {
        Ellipse()
            .trim(from: 0, to: phase(0.40, 0.70))
            .stroke(Theme.Palette.accent2.opacity(opacity), lineWidth: 3)
            .frame(width: 110, height: 70)
            .position(x: s.width * 0.40, y: s.height * 0.70)
    }

    private func coralEllipseStatic(in s: CGSize, opacity: Double) -> some View {
        Ellipse()
            .stroke(Theme.Palette.accent2.opacity(opacity), lineWidth: 3)
            .frame(width: 110, height: 70)
            .position(x: s.width * 0.40, y: s.height * 0.70)
    }

    private func angleMark(in s: CGSize) -> some View {
        let vertex = CGPoint(x: s.width * 0.66, y: s.height * 0.60)
        let a = CGPoint(x: s.width * 0.52, y: s.height * 0.50)
        let b = CGPoint(x: s.width * 0.72, y: s.height * 0.40)
        let p = phase(0.68, 1.0)
        return ZStack {
            Path { pt in
                pt.move(to: a); pt.addLine(to: vertex); pt.addLine(to: b)
            }
            .trim(from: 0, to: p)
            .stroke(Theme.Palette.accent.opacity(0.9),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4]))
            Text("34°")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.Palette.accent)
                .position(x: vertex.x + 18, y: vertex.y + 18)
                .opacity(tail(p))
        }
    }

    private func timeAnchorRing(in s: CGSize) -> some View {
        Circle()
            .trim(from: 0, to: phase(0.68, 1.0))
            .stroke(Theme.Palette.accent.opacity(0.7),
                    style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            .frame(width: 72, height: 72)
            .position(x: s.width * 0.40, y: s.height * 0.70)
    }

    private func fadingStroke(in s: CGSize) -> some View {
        // Three overlaid segments at decreasing opacity to suggest auto-fade.
        let pts: [CGPoint] = [
            CGPoint(x: s.width * 0.12, y: s.height * 0.40),
            CGPoint(x: s.width * 0.30, y: s.height * 0.30),
            CGPoint(x: s.width * 0.46, y: s.height * 0.44),
            CGPoint(x: s.width * 0.60, y: s.height * 0.30)
        ]
        return ZStack {
            segment(pts[0], pts[1], opacity: 1.0)
            segment(pts[1], pts[2], opacity: 0.55)
            segment(pts[2], pts[3], opacity: 0.18)
        }
    }

    private func segment(_ a: CGPoint, _ b: CGPoint, opacity: Double) -> some View {
        Path { p in p.move(to: a); p.addLine(to: b) }
            .stroke(Theme.Palette.accent2.opacity(opacity),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }
}
