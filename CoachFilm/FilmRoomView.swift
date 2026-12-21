import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import AVKit

enum DragRail { case left, right }

struct RailDrag {
    var id: String
    var fromRail: DragRail?        // nil = dragged from drawer (hidden-tool restore)
    var globalLocation: CGPoint    // finger position in filmRoom coordinate space
    var targetRail: DragRail
    var targetIndex: Int           // insertion slot in the target rail's visible list
}

private enum PendingDestructiveAction: Identifiable {
    case clearAll
    case replaceWithSample
    case replaceWithVideo(URL)

    var id: String {
        switch self {
        case .clearAll:
            return "clear-all"
        case .replaceWithSample:
            return "replace-with-sample"
        case .replaceWithVideo(let url):
            return "replace-with-video-\(url.absoluteString)"
        }
    }

    var title: String {
        switch self {
        case .clearAll:
            return "Clear all marks?"
        case .replaceWithSample, .replaceWithVideo:
            return "Replace the current video?"
        }
    }

    var confirmLabel: String {
        switch self {
        case .clearAll:
            return "Clear All Marks"
        case .replaceWithSample, .replaceWithVideo:
            return "Replace Video"
        }
    }

    func message(annotationCount: Int) -> String {
        let markWord = annotationCount == 1 ? "mark" : "marks"
        switch self {
        case .clearAll:
            return "This permanently removes all \(annotationCount) \(markWord) from the current video."
        case .replaceWithSample, .replaceWithVideo:
            return "Loading another video permanently removes all \(annotationCount) \(markWord) from the current session."
        }
    }
}

private struct DestructiveActionAlertModifier: ViewModifier {
    @Binding var action: PendingDestructiveAction?
    let annotationCount: Int
    let onConfirm: (PendingDestructiveAction) -> Void
    let onCancel: (PendingDestructiveAction) -> Void

    func body(content: Content) -> some View {
        content.alert(item: $action) { action in
            Alert(
                title: Text(action.title),
                message: Text(action.message(annotationCount: annotationCount)),
                primaryButton: .destructive(Text(action.confirmLabel)) {
                    onConfirm(action)
                },
                secondaryButton: .cancel {
                    onCancel(action)
                }
            )
        }
    }
}

struct FilmRoomView: View {
    @ObservedObject private var appState = AppState.shared

    @ObservedObject private var player = AppState.shared.player
    @ObservedObject private var settings = AppState.shared.settings
    @ObservedObject private var annotations = AppState.shared.annotations
    @ObservedObject private var onboarding = AppState.shared.onboarding

    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var canvas = PKCanvasView()
    @State private var lastTool: DrawingTool = .yellowPen
    @State private var lastInkColor: UIColor = .systemYellow

    @State private var activeAnnotationID: UUID? = nil
    @State private var inputStartTime: Double? = nil

    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showFileImporter = false
    @State private var showSettingsSheet = false
    @State private var showHelpSheet = false
    @State private var showMoreCoachingToolsSheet = false
    @State private var coachAnchors: [String: CGRect] = [:]
    @State private var hasFiredDrawToggleHint = false
    @State private var importError: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    // Phase 3 preferences + customize
    @ObservedObject private var prefs = AppState.shared.prefs

    // Flyout state (replaces showRailColors — landscape + portrait share this)
    @State private var showPenFlyout = false
    @State private var showHighlightFlyout = false
    @State private var showColorFlyout = false

    // Auto-dim: tracks whether user is actively drawing
    @State private var isUserDrawing = false

    // Rail popovers (landscape)
    @State private var showRailShapes = false

    // Drag-to-reorder / cross-rail drag state
    @State private var activeDrag: RailDrag? = nil
    @State private var filmRoomSize: CGSize = UIScreen.main.bounds.size
    private let tileStep: CGFloat = 50   // tileSize(44) + VStack spacing(6)

    // Annotated-MP4 export state
    @State private var exporter: AnnotatedVideoExporter?
    @StateObject private var exportProgress = AnnotatedVideoExporter.Progress()
    @State private var showExportProgress = false
    @State private var exportedURL: URL?
    @State private var showShareSheet = false
    @State private var exportError: String?

    /// Tracked live by the `videoCanvasStack` GeometryReader so the annotated-MP4
    /// exporter knows the actual canvas coordinate space (PKDrawing strokes are
    /// stored in this space). In portrait it is the 16:9 video frame, not the
    /// full screen — passing UIScreen.main.bounds here previously caused the
    /// exporter to crash or render off-screen annotations.
    @State private var canvasFrameSize: CGSize = .zero

    /// Live-mode fading snapshots. Each completed stroke or shape becomes its
    /// own snapshot with an independent 3s hold → 1.5s fade timer driven by
    /// `LiveSnapshotView.task`. Replaces the old global `canvasOpacity` /
    /// `shapeOpacity` modulation, which made every stroke fade together AND
    /// wiped preloaded saved annotations along with the live ink.
    @State private var liveSnapshots: [LiveSnapshot] = []

    @StateObject private var zoomProxy = ZoomProxy()

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private static let speedSteps: [Float] = [0.25, 0.5, 1.0, 1.5, 2.0]

    /// Canonical list of hideable tool IDs used by both the rail filter and the customize drawer.
    private static let hideableTools: [(id: String, icon: String, label: String)] = [
        ("live",             "flame.fill",           "Live"),
        ("color",            "circle.fill",          "Color"),
        ("pen",              "pencil.tip",           "Pen"),
        ("highlight",        "highlighter",          "Highlight"),
        ("eraser",           "eraser",               "Eraser"),
        ("shape.line",       "line.diagonal",        "Line"),
        ("shape.rectangle",  "rectangle",            "Rectangle"),
        ("shape.ellipse",    "circle",               "Ellipse"),
        ("shape.angle",      "angle",                "Angle"),
        ("clear",            "trash",                "Clear"),
        ("undo",             "arrow.uturn.backward", "Undo"),
        ("redo",             "arrow.uturn.forward",  "Redo"),
        ("speed",            "timer",                "Speed"),
    ]

    private var orderedVisibleLeftTools: [String] {
        prefs.leftRailOrder.filter { !prefs.hiddenTools.contains($0) }
    }
    private var orderedVisibleRightTools: [String] {
        prefs.rightRailOrder.filter { !prefs.hiddenTools.contains($0) }
    }
    private var visibleLeftTools: [String] {
        RailLayoutPolicy.cappedTools(orderedVisibleLeftTools, limit: leftRailToolLimit)
    }
    private var visibleRightTools: [String] {
        RailLayoutPolicy.cappedTools(orderedVisibleRightTools, limit: rightRailToolLimit)
    }
    private var overflowLeftTools: [String] {
        RailLayoutPolicy.overflowTools(orderedVisibleLeftTools, limit: leftRailToolLimit)
    }
    private var overflowRightTools: [String] {
        RailLayoutPolicy.overflowTools(orderedVisibleRightTools, limit: rightRailToolLimit)
    }
    private var overflowToolIDs: Set<String> {
        Set(overflowLeftTools + overflowRightTools)
    }
    private var pencilKitDrawingEnabled: Bool {
        appState.isDrawingEnabled && !appState.selectedTool.isShape
    }

    private var activeShapeTool: ShapeTool? {
        appState.isDrawingEnabled ? appState.selectedTool.shapeTool : nil
    }

    private var usesPhoneLandscapeRailLimits: Bool {
        isPhone && filmRoomSize.width > filmRoomSize.height
    }

    private var leftRailToolLimit: Int? {
        guard usesPhoneLandscapeRailLimits else { return nil }
        return RailLayoutPolicy.toolSlotLimit(containerHeight: filmRoomSize.height, reservesBottomItem: false)
    }

    private var rightRailToolLimit: Int? {
        guard usesPhoneLandscapeRailLimits else { return nil }
        return RailLayoutPolicy.toolSlotLimit(
            containerHeight: filmRoomSize.height,
            reservesBottomItem: !prefs.hiddenTools.contains("speed")
        )
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscapeRegular = geo.size.width > geo.size.height

            ZStack {
                Group {
                    if isLandscapeRegular {
                        landscapeLayout
                    } else {
                        portraitLayout
                    }
                }

                if let mark = onboarding.activeMark {
                    CoachMarkOverlay(
                        mark: mark,
                        anchors: coachAnchors,
                        containerSize: geo.size,
                        onDismiss: { onboarding.dismiss() }
                    )
                    .zIndex(1000)
                    .transition(.opacity.animation(.easeInOut(duration: 0.18)))
                }
            }
            .coordinateSpace(name: CoachMarkSpace.coordinateSpace)
            .onPreferenceChange(CoachMarkAnchorsKey.self) { coachAnchors = $0 }
            .onChange(of: isLandscapeRegular) { _, _ in
                // Avoid an orphaned spotlight pointing at a now-moved view
                onboarding.cancelActiveWithoutPersisting()
            }
        }
        .onAppear {
            if !SessionStore.shared.restore() {
                player.loadSampleVideo()
            }
            SessionStore.shared.startAutosave()
        }
        .task {
            // Fire immediately so this beats the sample-video duration onChange
            // (which would otherwise queue drawToggle ahead of tray).
            onboarding.request(.tray)
        }
        .onChange(of: player.duration) { _, dur in
            guard dur > 0, !hasFiredDrawToggleHint else { return }
            hasFiredDrawToggleHint = true
            onboarding.request(.drawToggle)
        }
        .onChange(of: annotations.annotations.count) { oldCount, newCount in
            if newCount > oldCount {
                onboarding.request(.customize)
            }
        }
        .onChange(of: player.isPlaying) { _, isPlaying in
            if !isPlaying, !annotations.annotations.isEmpty {
                onboarding.request(.export)
            }
        }
        .sheet(isPresented: $showHelpSheet) {
            HelpSheet(onboarding: onboarding)
        }
        .sheet(isPresented: $showMoreCoachingToolsSheet) {
            MoreCoachingToolsSheet()
        }
        .onChange(of: player.currentTime) { _, time in
            if inputStartTime != nil { return }
            if appState.isLiveMode { return }
            refreshActiveAnnotation(at: time)
        }
        .onChange(of: annotations.annotations) { _, _ in
            if inputStartTime != nil { return }
            if appState.isLiveMode { return }
            refreshActiveAnnotation(at: player.currentTime)
        }
        .onChange(of: activeAnnotationID) { _, newID in
            if inputStartTime != nil { return }
            if appState.isLiveMode { return }
            loadIntoCanvas(annotationID: newID)
        }
        .onChange(of: appState.isLiveMode) { _, isLive in
            // Entering live: blank the canvas so the live stroke doesn't
            // visually merge with — and on commit wipe — a preloaded saved
            // annotation. Exiting live: restore whatever annotation belongs
            // at the current time.
            if isLive {
                activeAnnotationID = nil
                canvas.drawing = PKDrawing()
                appState.activeDrawing = PKDrawing()
                appState.activeShapes = []
            } else {
                refreshActiveAnnotation(at: player.currentTime)
                loadIntoCanvas(annotationID: activeAnnotationID)
            }
        }
        .onChange(of: appState.selectedTool) { oldValue, newValue in
            if oldValue != newValue && oldValue != .eraser && !oldValue.isShape {
                lastTool = oldValue
            }
            if let color = newValue.inkColor { lastInkColor = color }
        }
        .photosPicker(
            isPresented: $showPhotosPicker,
            selection: $pickerItem,
            matching: .videos,
            preferredItemEncoding: .current
        )
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await loadFromPhotos(newItem) }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.movie, .quickTimeMovie, .mpeg4Movie]
        ) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $showSettingsSheet) {
            PencilSettingsSheet(settings: settings)
        }
        .sheet(isPresented: $showExportProgress) {
            ExportProgressSheet(progress: exportProgress) {
                exporter?.cancel()
                showExportProgress = false
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showShareSheet) {
            if let url = exportedURL {
                ActivityShareView(items: [url]) { showShareSheet = false }
            }
        }
        .alert(
            "Export failed",
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            ),
            presenting: exportError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { msg in
            Text(msg)
        }
        .alert(
            "Couldn't open video",
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            ),
            presenting: importError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { msg in
            Text(msg)
        }
        .modifier(
            DestructiveActionAlertModifier(
                action: $pendingDestructiveAction,
                annotationCount: annotations.annotations.count,
                onConfirm: performDestructiveAction,
                onCancel: cancelDestructiveAction
            )
        )
    }

    // MARK: - Shared video + canvas + shapes stack

    private var videoCanvasStack: some View {
        GeometryReader { canvasGeo in
            ZoomableContainer(
                onTwoFingerSwipeUp: { requestClearEverything() },
                requiresTwoFingerPan: activeShapeTool != nil,
                proxy: zoomProxy
            ) {
                ZStack {
                    VideoPlayerView(player: player.player)

                    PencilCanvasView(
                        canvas: $canvas,
                        tool: appState.selectedTool,
                        isDrawingEnabled: pencilKitDrawingEnabled,
                        strokeSize: prefs.strokeSize,
                        onPencilDoubleTap: { handle(settings.doubleTapAction) },
                        onPencilSqueeze:   { handle(settings.squeezeAction) },
                        onTwoFingerTap:    { player.togglePlayPause() },
                        onTwoFingerSwipeUp: {},
                        onUserBeganDrawing: { beginInputSession(); isUserDrawing = true },
                        onUserLiftedTool: { isUserDrawing = false },
                        onUserEndedDrawing: { drawing in commitDrawing(drawing); isUserDrawing = false },
                        onDrawingDidChange: { drawing in appState.activeDrawing = drawing },
                        onFirstPencilTouch: { onboarding.request(.pencilGestures) }
                    )
                    .opacity(appState.canvasOpacity)

                    ShapeCanvasView(
                        displayShapes: appState.activeShapes,
                        activeTool: activeShapeTool,
                        color: lastInkColor,
                        onBeganInput: { beginInputSession(); isUserDrawing = true },
                        onCommit: { shape in commitShape(shape); isUserDrawing = false },
                        onCancelInput: { isUserDrawing = false }
                    )
                    .opacity(appState.shapeOpacity)

                    // Live-mode fading snapshots: each is a frozen UIImage of
                    // one stroke or one shape, with its own 3s hold + 1.5s
                    // fade timer driven inside LiveSnapshotView.
                    ForEach(liveSnapshots) { snap in
                        LiveSnapshotView(snapshot: snap) {
                            liveSnapshots.removeAll { $0.id == snap.id }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .onAppear { canvasFrameSize = canvasGeo.size }
            .onChange(of: canvasGeo.size) { _, newSize in canvasFrameSize = newSize }
        }
    }

    // MARK: - Landscape layout (edge rails over full-bleed video)

    private var landscapeLayout: some View {
        ZStack {
            Theme.Palette.screenBG.ignoresSafeArea()
            videoCanvasStack
            landscapeRailsOverlay
                .opacity(prefs.dimRails && isUserDrawing ? 0.18 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isUserDrawing)

            // Customize drawer — inset so it doesn't cover the trailing rail
            if appState.isCustomizing {
                HStack {
                    Spacer()
                    CustomizeDrawerView(
                        prefs: prefs,
                        allHideableTools: Self.hideableTools,
                        overflowToolIDs: overflowToolIDs,
                        onTapOverflowTool: { promoteOverflowTool($0) },
                        onDragHiddenTool: { id, pt in startDragFromDrawer(id: id, at: pt) },
                        onDropHiddenTool: { id in
                            if activeDrag?.id == id, activeDrag?.fromRail == nil { commitDrag() }
                        }
                    )
                    .transition(.move(edge: .trailing))
                }
                .padding(.trailing, prefs.railSize.width + 8)
                .ignoresSafeArea(edges: .vertical)
            }

            // Banner
            if appState.isCustomizing {
                VStack {
                    customizeBannerPill
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                }
                .padding(.top, 18)
                .ignoresSafeArea(edges: .horizontal)
            }

            // Zoom buttons — iPhone landscape only
            if isPhone {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        zoomButtonPair
                            .padding(.trailing, prefs.railSize.width + 12)
                            .padding(.bottom, 56)
                    }
                }
            }

            // Floating tile that follows the finger during drag
            if let drag = activeDrag {
                floatingDragTile(id: drag.id, at: drag.globalLocation)
            }
        }
        .coordinateSpace(name: "filmRoom")
        .background(
            GeometryReader { geo in
                Color.clear.onAppear { filmRoomSize = geo.size }
                    .onChange(of: geo.size) { _, s in filmRoomSize = s }
            }
        )
        .animation(.easeInOut(duration: 0.25), value: appState.isCustomizing)
        // A drag whose gesture was cancelled never reaches its end handler;
        // leaving customize mode must not leave its floating tile behind.
        .onChange(of: appState.isCustomizing) { _, customizing in
            if !customizing { activeDrag = nil }
        }
    }

    private func floatingDragTile(id: String, at pt: CGPoint) -> some View {
        railTilePreview(id: id)
            .frame(width: prefs.railSize.width - 8, height: Theme.Metrics.tileSize)
            .scaleEffect(1.08)
            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
            .opacity(0.92)
            .position(pt)
            .allowsHitTesting(false)
            .animation(nil, value: pt)
    }

    @ViewBuilder
    private func railTilePreview(id: String) -> some View {
        let info = Self.hideableTools.first { $0.id == id }
        let icon = info?.icon ?? "questionmark"
        Image(systemName: icon)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(Theme.Palette.txt)
            .frame(width: Theme.Metrics.tileSize, height: Theme.Metrics.tileSize)
            .background(Theme.Palette.accent.opacity(0.28), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                    .stroke(Theme.Palette.accent.opacity(0.85), lineWidth: 1.5)
            )
    }

    private var landscapeRailsOverlay: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                if prefs.lefty {
                    rightRail.padding(.leading, 8).padding(.vertical, 16)
                    Spacer(minLength: 0)
                    leftRail.padding(.trailing, 8).padding(.vertical, 16)
                } else {
                    leftRail.padding(.leading, 8).padding(.vertical, 16)
                    Spacer(minLength: 0)
                    rightRail.padding(.trailing, 8).padding(.vertical, 16)
                }
            }

            VStack {
                StatusPill(
                    markCount: annotations.annotations.count,
                    currentTime: player.currentTime,
                    duration: player.duration
                )
                .padding(.top, 18)

                Spacer()

                RailsTransportView(viewModel: player, annotations: annotations)
                    .padding(.horizontal, prefs.railSize.width + 24)
                    .padding(.bottom, 16)
            }
        }
    }

    private var customizeBannerPill: some View {
        HStack(spacing: 10) {
            Text("Customize — long-press to hide · drag to reorder")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(Theme.Palette.txt)
            Spacer()
            Button {
                withAnimation { appState.isCustomizing = false }
            } label: {
                Text("Done")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(cornerRadius: Theme.Metrics.pillRadius)
        .padding(.top, 8)
    }

    private var leftRail: some View {
        EdgeRailView(
            width: prefs.railSize.width,
            onLongPress: { withAnimation { appState.isCustomizing = true } }
        ) {
            // Import — always visible, always top, not reorderable
            importMenuTile
            railSpacer

            // Hideable tools in user-defined order, draggable during customize
            ForEach(Array(visibleLeftTools.enumerated()), id: \.element) { visIdx, toolID in
                leftRailTile(id: toolID, wobblePhase: Double(visIdx) * 0.1)
                    .opacity(activeDrag?.id == toolID ? 0.15 : 1.0)
                    .offset(y: activeDrag?.id == toolID ? 0 : leftShift(visIdx: visIdx))
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: activeDrag?.targetIndex)
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: activeDrag?.targetRail == .left)
                    .highPriorityGesture(
                        appState.isCustomizing ?
                        DragGesture(minimumDistance: 8, coordinateSpace: .named("filmRoom"))
                            .onChanged { value in
                                if activeDrag == nil {
                                    let (rail, idx) = computeTarget(pt: value.location)
                                    activeDrag = RailDrag(
                                        id: toolID,
                                        fromRail: .left,
                                        globalLocation: value.location,
                                        targetRail: rail,
                                        targetIndex: idx
                                    )
                                } else if activeDrag?.id == toolID {
                                    let (rail, idx) = computeTarget(pt: value.location)
                                    activeDrag?.globalLocation = value.location
                                    activeDrag?.targetRail = rail
                                    activeDrag?.targetIndex = idx
                                }
                            }
                            .onEnded { _ in
                                if activeDrag?.id == toolID { commitDrag() }
                            }
                        : nil
                    )
            }

            Spacer(minLength: 0)

            // Settings — iPad only (Apple Pencil settings are irrelevant on iPhone)
            if !isPhone {
                RailTile(systemImage: "gearshape", isCustomizing: appState.isCustomizing) {
                    showSettingsSheet = true
                }
            }
        }
    }

    @ViewBuilder
    private func leftRailTile(id: String, wobblePhase: Double) -> some View {
        switch id {
        case "live":             liveTile(wobblePhase: wobblePhase)
        case "color":            colorSwatchTile(wobblePhase: wobblePhase)
        case "pen":              penTile(wobblePhase: wobblePhase)
        case "highlight":        highlightTile(wobblePhase: wobblePhase)
        case "eraser":           eraserTile(wobblePhase: wobblePhase)
        case "shape.line":       individualShapeTile(.line, id: "shape.line", wobblePhase: wobblePhase)
        case "shape.rectangle":  individualShapeTile(.rectangle, id: "shape.rectangle", wobblePhase: wobblePhase)
        case "shape.ellipse":    individualShapeTile(.ellipse, id: "shape.ellipse", wobblePhase: wobblePhase)
        case "shape.angle":      individualShapeTile(.angle, id: "shape.angle", wobblePhase: wobblePhase)
        case "clear":            clearTile(wobblePhase: wobblePhase)
        case "undo":
            RailTile(
                systemImage: "arrow.uturn.backward",
                isCustomizing: appState.isCustomizing,
                onHide: { prefs.hiddenTools.insert("undo") },
                wobblePhase: wobblePhase
            ) { performUndo() }
        case "redo":
            RailTile(
                systemImage: "arrow.uturn.forward",
                isCustomizing: appState.isCustomizing,
                onHide: { prefs.hiddenTools.insert("redo") },
                wobblePhase: wobblePhase
            ) { performRedo() }
        default:                 EmptyView()
        }
    }

    private var importMenuTile: some View {
        Menu {
            Button { showPhotosPicker = true } label: {
                Label("Photos", systemImage: "photo.on.rectangle")
            }
            Button { showFileImporter = true } label: {
                Label("Files", systemImage: "folder")
            }
            Divider()
            Button {
                requestVideoReplacement(.replaceWithSample)
            } label: {
                Label("Sample", systemImage: "film")
            }
            Divider()
            Button { showHelpSheet = true } label: {
                Label("Help & Gestures", systemImage: "questionmark.circle")
            }
            Button { showMoreCoachingToolsSheet = true } label: {
                Label("More Coaching Tools", systemImage: "square.grid.2x2")
            }
        } label: {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Theme.Palette.txt)
                .frame(width: Theme.Metrics.tileSize, height: Theme.Metrics.tileSize)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
        }
        .menuStyle(.button)
        .coachMarkAnchor("anchor.tray")
    }

    private func liveTile(wobblePhase: Double) -> some View {
        RailTile(
            systemImage: "flame.fill",
            style: appState.isLiveMode ? .live : .neutral,
            isPulsing: appState.isLiveMode,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert("live") },
            wobblePhase: wobblePhase
        ) {
            appState.isLiveMode.toggle()
        }
    }

    private func penTile(wobblePhase: Double) -> some View {
        RailTile(
            systemImage: "pencil.tip",
            style: isToolSelected(.pen) ? .selected : .neutral,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert("pen") },
            wobblePhase: wobblePhase
        ) {
            appState.selectedTool = .pen(currentInkColor)
            if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            showPenFlyout = true
        }
        .popover(isPresented: $showPenFlyout, arrowEdge: .leading) {
            ToolFlyoutView(
                currentColor: currentInkColor,
                currentSize: prefs.strokeSize,
                onColorPick: { color in applyColor(color) },
                onSizePick: { size in prefs.strokeSize = size; showPenFlyout = false }
            )
            .presentationCompactAdaptation(.none)
        }
        .coachMarkAnchor("anchor.drawToggle")
    }

    private func highlightTile(wobblePhase: Double) -> some View {
        RailTile(
            systemImage: "highlighter",
            style: isToolSelected(.highlighter) ? .selected : .neutral,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert("highlight") },
            wobblePhase: wobblePhase
        ) {
            appState.selectedTool = .highlighter(currentInkColor)
            if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            showHighlightFlyout = true
        }
        .popover(isPresented: $showHighlightFlyout, arrowEdge: .leading) {
            ToolFlyoutView(
                currentColor: currentInkColor,
                currentSize: prefs.strokeSize,
                onColorPick: { color in applyColor(color) },
                onSizePick: { size in prefs.strokeSize = size; showHighlightFlyout = false }
            )
            .presentationCompactAdaptation(.none)
        }
    }

    private func eraserTile(wobblePhase: Double) -> some View {
        RailTile(
            systemImage: "eraser",
            style: isToolSelected(.eraser) ? .selected : .neutral,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert("eraser") },
            wobblePhase: wobblePhase
        ) {
            appState.selectedTool = .eraser
            if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
        }
    }

    private func clearTile(wobblePhase: Double) -> some View {
        RailTile(
            systemImage: "trash",
            style: .danger,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert("clear") },
            wobblePhase: wobblePhase
        ) {
            requestClearEverything()
        }
    }

    private var rightRail: some View {
        EdgeRailView(
            width: prefs.railSize.width,
            onLongPress: { withAnimation { appState.isCustomizing = true } }
        ) {
            // Share — always top, not hideable or reorderable
            shareTile
            railSpacer

            // Undo / Redo — hideable, reorderable via drag in customize mode
            ForEach(Array(visibleRightTools.enumerated()), id: \.element) { visIdx, toolID in
                rightRailTile(id: toolID, wobblePhase: Double(visIdx) * 0.15)
                    .opacity(activeDrag?.id == toolID ? 0.15 : 1.0)
                    .offset(y: activeDrag?.id == toolID ? 0 : rightShift(visIdx: visIdx))
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: activeDrag?.targetIndex)
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: activeDrag?.targetRail == .right)
                    .highPriorityGesture(
                        appState.isCustomizing ?
                        DragGesture(minimumDistance: 8, coordinateSpace: .named("filmRoom"))
                            .onChanged { value in
                                if activeDrag == nil {
                                    let (rail, idx) = computeTarget(pt: value.location)
                                    activeDrag = RailDrag(
                                        id: toolID,
                                        fromRail: .right,
                                        globalLocation: value.location,
                                        targetRail: rail,
                                        targetIndex: idx
                                    )
                                } else if activeDrag?.id == toolID {
                                    let (rail, idx) = computeTarget(pt: value.location)
                                    activeDrag?.globalLocation = value.location
                                    activeDrag?.targetRail = rail
                                    activeDrag?.targetIndex = idx
                                }
                            }
                            .onEnded { _ in
                                if activeDrag?.id == toolID { commitDrag() }
                            }
                        : nil
                    )
            }

            Spacer(minLength: 0)

            // Speed — always bottom, hideable but not reorderable
            if !prefs.hiddenTools.contains("speed") {
                RailTile(
                    systemImage: nil,
                    customLabel: speedLabel,
                    isCustomizing: appState.isCustomizing,
                    onHide: { prefs.hiddenTools.insert("speed") },
                    wobblePhase: 0.35
                ) {
                    cycleSpeed()
                }
            }
        }
    }

    @ViewBuilder
    private func rightRailTile(id: String, wobblePhase: Double) -> some View {
        switch id {
        case "undo":
            RailTile(
                systemImage: "arrow.uturn.backward",
                isCustomizing: appState.isCustomizing,
                onHide: { prefs.hiddenTools.insert("undo") },
                wobblePhase: wobblePhase
            ) {
                performUndo()
            }
        case "redo":
            RailTile(
                systemImage: "arrow.uturn.forward",
                isCustomizing: appState.isCustomizing,
                onHide: { prefs.hiddenTools.insert("redo") },
                wobblePhase: wobblePhase
            ) {
                performRedo()
            }
        default:
            // Any tool dragged from the left rail renders with its full action
            leftRailTile(id: id, wobblePhase: wobblePhase)
        }
    }

    private var railSpacer: some View {
        Color.clear.frame(height: 8)
    }

    private func colorSwatchTile(wobblePhase: Double) -> some View {
        Button {
            showColorFlyout = true
        } label: {
            ZStack {
                Circle()
                    .fill(Color(currentInkColor))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1.5))
            }
            .frame(width: Theme.Metrics.tileSize, height: Theme.Metrics.tileSize)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if appState.isCustomizing {
                Button(action: { prefs.hiddenTools.insert("color") }) {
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
        .popover(isPresented: $showColorFlyout, arrowEdge: .leading) {
            ToolFlyoutView(
                currentColor: currentInkColor,
                currentSize: prefs.strokeSize,
                onColorPick: { color in applyColor(color); showColorFlyout = false },
                onSizePick: { size in prefs.strokeSize = size; showColorFlyout = false }
            )
            .presentationCompactAdaptation(.none)
        }
    }

    private var shareTile: some View {
        let url = (player.player.currentItem?.asset as? AVURLAsset)?.url
        let hasAnnotations = !annotations.annotations.isEmpty

        return Menu {
            if let url {
                ShareLink(item: url) {
                    Label("Share original video", systemImage: "film")
                }
            }
            Button {
                guard let url else { return }
                startAnnotatedExport(sourceURL: url)
            } label: {
                Label(
                    hasAnnotations ? "Share with annotations" : "Share with annotations (none yet)",
                    systemImage: "scribble.variable"
                )
            }
            .disabled(!hasAnnotations || url == nil)
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(url == nil ? Theme.Palette.txt.opacity(0.35) : Theme.Palette.txt)
                .frame(width: Theme.Metrics.tileSize, height: Theme.Metrics.tileSize)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
        }
        .disabled(url == nil)
        .coachMarkAnchor("anchor.export")
    }

    private func individualShapeTile(_ shape: ShapeTool, id: String, wobblePhase: Double) -> some View {
        let isSelected = appState.selectedTool == .shape(shape) && appState.isDrawingEnabled
        return RailTile(
            systemImage: shape.systemImage,
            style: isSelected ? .selected : .neutral,
            isCustomizing: appState.isCustomizing,
            onHide: { prefs.hiddenTools.insert(id) },
            wobblePhase: wobblePhase
        ) {
            appState.selectedTool = .shape(shape)
            if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
        }
    }

    private var currentInkColor: UIColor {
        appState.selectedTool.inkColor ?? lastInkColor
    }

    private func applyColor(_ color: UIColor) {
        switch appState.selectedTool {
        case .pen:        appState.selectedTool = .pen(color)
        case .highlighter: appState.selectedTool = .highlighter(color)
        default:          appState.selectedTool = .pen(color)
        }
        lastInkColor = color
    }

    private func isToolSelected(_ kind: SelectableTool) -> Bool {
        guard appState.isDrawingEnabled else { return false }
        switch (kind, appState.selectedTool) {
        case (.pen, .pen):                 return true
        case (.highlighter, .highlighter): return true
        case (.eraser, .eraser):           return true
        default:                           return false
        }
    }

    private enum SelectableTool { case pen, highlighter, eraser }

    private var speedLabel: String {
        let s = player.speed
        if s == 0.25 { return "¼×" }
        if s == 0.5  { return "½×" }
        return String(format: "%.1f×", s)
    }

    private func cycleSpeed() {
        let current = player.speed
        let idx = Self.speedSteps.firstIndex(where: { abs($0 - current) < 0.001 }) ?? 2
        let next = Self.speedSteps[(idx + 1) % Self.speedSteps.count]
        player.speed = next
        // Update player rate immediately even when paused so the next play uses it.
        if player.player.rate != 0 { player.player.rate = next }
    }

    // MARK: - Portrait layout (videNoTE Phase 2)

    private var portraitLayout: some View {
        ZStack {
            Theme.Palette.screenBG.ignoresSafeArea()

            VStack(spacing: 12) {
                portraitTopChrome
                    .padding(.horizontal, Theme.Metrics.standardPad)

                portraitVideoFrame
                    .padding(.horizontal, Theme.Metrics.standardPad)

                portraitToolDock
                    .padding(.horizontal, Theme.Metrics.standardPad)

                portraitScrubStrip
                    .padding(.horizontal, Theme.Metrics.standardPad)

                portraitTransport
                    .padding(.horizontal, Theme.Metrics.standardPad)
                    .padding(.bottom, 12)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var portraitTopChrome: some View {
        HStack(spacing: 12) {
            portraitImportMenu

            Spacer()

            StatusPill(
                markCount: annotations.annotations.count,
                currentTime: player.currentTime,
                duration: player.duration
            )

            Spacer()

            portraitShareButton

            if !isPhone {
                Button { showSettingsSheet = true } label: {
                    chromeIcon("gearshape.fill")
                }
                .accessibilityLabel("Gesture settings")
            }
        }
        .frame(height: 56)
    }

    private var portraitImportMenu: some View {
        Menu {
            Button { showPhotosPicker = true } label: {
                Label("Photos", systemImage: "photo.on.rectangle")
            }
            Button { showFileImporter = true } label: {
                Label("Files", systemImage: "folder")
            }
            Divider()
            Button {
                requestVideoReplacement(.replaceWithSample)
            } label: {
                Label("Sample", systemImage: "film")
            }
            Divider()
            Button { showHelpSheet = true } label: {
                Label("Help & Gestures", systemImage: "questionmark.circle")
            }
            Button { showMoreCoachingToolsSheet = true } label: {
                Label("More Coaching Tools", systemImage: "square.grid.2x2")
            }
        } label: {
            chromeIcon("square.and.arrow.down")
        }
        .accessibilityLabel("Open video source")
        .coachMarkAnchor("anchor.tray")
    }

    private var portraitShareButton: some View {
        let url = (player.player.currentItem?.asset as? AVURLAsset)?.url
        let hasAnnotations = !annotations.annotations.isEmpty

        return Menu {
            if let url {
                ShareLink(item: url) {
                    Label("Share original video", systemImage: "film")
                }
            }
            Button {
                guard let url else { return }
                startAnnotatedExport(sourceURL: url)
            } label: {
                Label(
                    hasAnnotations ? "Share with annotations" : "Share with annotations (none yet)",
                    systemImage: "scribble.variable"
                )
            }
            .disabled(!hasAnnotations || url == nil)
        } label: {
            chromeIcon("square.and.arrow.up", dimmed: url == nil)
        }
        .disabled(url == nil)
        .coachMarkAnchor("anchor.export")
    }

    private func chromeIcon(_ systemName: String, dimmed: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(dimmed ? Theme.Palette.txt.opacity(0.35) : Theme.Palette.txt)
            .frame(width: 44, height: 44)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                    .stroke(Theme.Palette.railBorder, lineWidth: 1)
            )
    }

    private var portraitVideoFrame: some View {
        videoCanvasStack
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.videoRadius))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metrics.videoRadius)
                    .stroke(Theme.Palette.railBorder, lineWidth: 1)
            )
            .overlay(alignment: .bottomTrailing) {
                if isPhone {
                    zoomButtonPair.padding(8)
                }
            }
    }

    private var zoomButtonPair: some View {
        VStack(spacing: 4) {
            Button { zoomProxy.zoomIn() } label: {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.txt)
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.Palette.railBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Button { zoomProxy.zoomOut() } label: {
                Image(systemName: "minus.magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.txt)
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.Palette.railBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var portraitToolDock: some View {
        // Phones use a 5/4 split so every control remains comfortably tappable.
        // iPad keeps the single-row nine-tool workspace.
        let columnCount = PortraitToolDockLayoutPolicy.columnCount(isPhone: isPhone)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: PortraitToolDockLayoutPolicy.spacing),
            count: columnCount
        )
        return LazyVGrid(columns: columns, spacing: PortraitToolDockLayoutPolicy.spacing) {
            dockTile(
                icon: "pencil.tip",
                label: "Pen",
                selected: isToolSelected(.pen)
            ) {
                appState.selectedTool = .pen(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
                showPenFlyout = true
            }
            .popover(isPresented: $showPenFlyout) {
                ToolFlyoutView(
                    currentColor: currentInkColor,
                    currentSize: prefs.strokeSize,
                    onColorPick: { color in applyColor(color) },
                    onSizePick: { size in prefs.strokeSize = size; showPenFlyout = false }
                )
                .presentationCompactAdaptation(.none)
            }
            .coachMarkAnchor("anchor.drawToggle")

            dockTile(
                icon: "highlighter",
                label: "Highlight",
                selected: isToolSelected(.highlighter)
            ) {
                appState.selectedTool = .highlighter(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
                showHighlightFlyout = true
            }
            .popover(isPresented: $showHighlightFlyout) {
                ToolFlyoutView(
                    currentColor: currentInkColor,
                    currentSize: prefs.strokeSize,
                    onColorPick: { color in applyColor(color) },
                    onSizePick: { size in prefs.strokeSize = size; showHighlightFlyout = false }
                )
                .presentationCompactAdaptation(.none)
            }

            dockColorTile

            dockTile(
                icon: "eraser",
                label: "Eraser",
                selected: isToolSelected(.eraser)
            ) {
                appState.selectedTool = .eraser
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            }

            dockShapesTile

            dockTile(
                icon: "flame.fill",
                label: "Live",
                selected: appState.isLiveMode,
                tint: .live
            ) {
                appState.isLiveMode.toggle()
            }

            dockTile(icon: "arrow.uturn.backward", label: "Undo") {
                performUndo()
            }

            dockTile(icon: "arrow.uturn.forward", label: "Redo") {
                performRedo()
            }

            dockTile(icon: "trash", label: "Clear", tint: .danger) {
                requestClearEverything()
            }
        }
        .padding(PortraitToolDockLayoutPolicy.innerPadding)
        .glassSurface(cornerRadius: 14)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                withAnimation { appState.isCustomizing = true }
            }
        )
    }

    private enum DockTint { case neutral, selected, live, danger }

    private func dockTile(
        icon: String,
        label: String,
        selected: Bool = false,
        tint: DockTint = .neutral,
        iconColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(iconColor ?? dockForeground(selected: selected, tint: tint))
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(dockForeground(selected: selected, tint: tint).opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: Theme.Metrics.tileSize)
            .aspectRatio(1.0 / 1.05, contentMode: .fit)
            .contentShape(Rectangle())
            .background(
                dockBackground(selected: selected, tint: tint),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(dockBorder(selected: selected, tint: tint), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                withAnimation { appState.isCustomizing = true }
            }
        )
    }

    private func dockBackground(selected: Bool, tint: DockTint) -> Color {
        if selected {
            switch tint {
            case .danger: return Theme.Palette.accent2.opacity(0.22)
            case .live:   return Theme.Palette.accent2.opacity(0.22)
            default:      return Theme.Palette.accent.opacity(0.22)
            }
        }
        return Color.white.opacity(0.06)
    }

    private func dockBorder(selected: Bool, tint: DockTint) -> Color {
        if selected {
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

    private func dockForeground(selected: Bool, tint: DockTint) -> Color {
        if selected {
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

    private var dockColorTile: some View {
        Button {
            showColorFlyout = true
        } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(Color(currentInkColor))
                    .frame(width: 20, height: 20)
                    .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1.5))
                Text("Color")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(Theme.Palette.txt.opacity(0.85))
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1.0 / 1.05, contentMode: .fit)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                withAnimation { appState.isCustomizing = true }
            }
        )
        .popover(isPresented: $showColorFlyout) {
            ToolFlyoutView(
                currentColor: currentInkColor,
                currentSize: prefs.strokeSize,
                onColorPick: { color in applyColor(color); showColorFlyout = false },
                onSizePick: { size in prefs.strokeSize = size; showColorFlyout = false }
            )
            .presentationCompactAdaptation(.none)
        }
    }

    private var dockShapesTile: some View {
        let activeShape = appState.selectedTool.shapeTool
        let isSelected = activeShape != nil && appState.isDrawingEnabled
        return dockTile(
            icon: activeShape?.systemImage ?? "square.on.circle",
            label: "Shapes",
            selected: isSelected
        ) {
            showRailShapes = true
        }
        .popover(isPresented: $showRailShapes) {
            ShapesPopover(
                selectedTool: $appState.selectedTool,
                isDrawingEnabled: $appState.isDrawingEnabled,
                onPick: { showRailShapes = false }
            )
        }
    }

    private var portraitScrubStrip: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                TimelineTrackLabel(title: "MARKS")
                AnnotationTimelineView(
                    store: annotations,
                    duration: max(player.duration, 0.1),
                    currentTime: player.currentTime,
                    onScrubStart: { player.beginScrubbing() },
                    onScrubUpdate: { t in player.seekSmoothly(to: t, precise: false) },
                    onScrubEnd: { t in
                        player.seekSmoothly(to: t, precise: true)
                        player.endScrubbing()
                    }
                )
            }
            HStack(spacing: 8) {
                TimelineTrackLabel(title: "PLAYBACK")
                ScrubberView(viewModel: player)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(height: 88)
        .glassSurface(cornerRadius: 14)
    }

    private var portraitTransport: some View {
        HStack(spacing: Theme.Metrics.transportGap) {
            transportSpeakerButton

            Spacer()

            HStack(spacing: Theme.Metrics.transportGap) {
                transportFrameButton(systemName: "backward.frame.fill", label: "Step back") {
                    player.stepBackward()
                }

                portraitPlayButton

                transportFrameButton(systemName: "forward.frame.fill", label: "Step forward") {
                    player.stepForward()
                }
            }

            Spacer()

            Button(action: cycleSpeed) {
                Text(speedLabel)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txt)
                    .frame(width: 56, height: 44)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                            .stroke(Theme.Palette.railBorder, lineWidth: 1)
                    )
            }
            .accessibilityLabel("Playback speed")
        }
    }

    private var portraitPlayButton: some View {
        Button {
            player.togglePlayPause()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 64, height: 64)
                .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: Theme.Palette.accent.opacity(0.35), radius: 9, y: 6)
        }
        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
    }

    private func transportFrameButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.Palette.txt)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                        .stroke(Theme.Palette.railBorder, lineWidth: 1)
                )
        }
        .accessibilityLabel(label)
    }

    private var transportSpeakerButton: some View {
        Button {
            player.isMuted.toggle()
        } label: {
            Image(systemName: player.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.Palette.txt)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Metrics.tileRadius)
                        .stroke(Theme.Palette.railBorder, lineWidth: 1)
                )
        }
        .accessibilityLabel(player.isMuted ? "Unmute" : "Mute")
    }

    // MARK: - Rail drag system

    // The rail starts below: top padding(16) + fixed top tile(44) + spacing(6) + spacer(8) ≈ 74pt
    private let railContentStartY: CGFloat = 74

    /// Determine which rail and which insertion slot the finger is over.
    private func computeTarget(pt: CGPoint) -> (DragRail, Int) {
        let w = filmRoomSize.width

        // In lefty mode the rails are swapped
        let fingerIsLeftSide = pt.x < w / 2
        let targetRail: DragRail = prefs.lefty
            ? (fingerIsLeftSide ? .right : .left)
            : (fingerIsLeftSide ? .left  : .right)

        // Insertion slot from Y position within the reorderable section
        let relY = max(0, pt.y - railContentStartY)
        let visCount = (targetRail == .left ? visibleLeftTools : visibleRightTools).count
        // Exclude the dragged tile from the count when it came from the same rail
        var slotCount = visCount
        if let drag = activeDrag, drag.fromRail == targetRail {
            slotCount = max(0, visCount - 1)
        }
        let idx = min(slotCount, Int(relY / tileStep))

        return (targetRail, idx)
    }

    /// Y-shift for a non-dragged tile in the left rail.
    private func leftShift(visIdx: Int) -> CGFloat {
        guard let drag = activeDrag else { return 0 }
        let visible = visibleLeftTools
        guard visIdx < visible.count else { return 0 }
        let tileID = visible[visIdx]
        guard tileID != drag.id else { return 0 }

        let isTargetLeft = drag.targetRail == .left
        let tgt = drag.targetIndex

        if drag.fromRail == .left, let src = visible.firstIndex(of: drag.id) {
            // Tile came from this rail — animate existing tiles around the gap
            if isTargetLeft {
                if src < tgt { if visIdx > src && visIdx <= tgt { return -tileStep } }
                else         { if visIdx < src && visIdx >= tgt { return  tileStep } }
            } else {
                // Tile has left this rail — close the gap
                if visIdx > src { return -tileStep }
            }
        } else if isTargetLeft {
            // Tile coming in from the right rail or drawer — open a gap
            if visIdx >= tgt { return tileStep }
        }
        return 0
    }

    /// Y-shift for a non-dragged tile in the right rail.
    private func rightShift(visIdx: Int) -> CGFloat {
        guard let drag = activeDrag else { return 0 }
        let visible = visibleRightTools
        guard visIdx < visible.count else { return 0 }
        let tileID = visible[visIdx]
        guard tileID != drag.id else { return 0 }

        let isTargetRight = drag.targetRail == .right
        let tgt = drag.targetIndex

        if drag.fromRail == .right, let src = visible.firstIndex(of: drag.id) {
            if isTargetRight {
                if src < tgt { if visIdx > src && visIdx <= tgt { return -tileStep } }
                else         { if visIdx < src && visIdx >= tgt { return  tileStep } }
            } else {
                if visIdx > src { return -tileStep }
            }
        } else if isTargetRight {
            if visIdx >= tgt { return tileStep }
        }
        return 0
    }

    /// Called for every move of a drawer tile's drag: starts the drag on the
    /// first call and follows the finger on the rest. The drawer's `onEnded`
    /// commits it (see `onDropHiddenTool`).
    private func startDragFromDrawer(id: String, at pt: CGPoint) {
        // A rail tile's own drag is in progress: leave it alone.
        if let drag = activeDrag, drag.fromRail != nil { return }
        let (rail, idx) = computeTarget(pt: pt)
        if activeDrag?.id == id {
            activeDrag?.globalLocation = pt
            activeDrag?.targetRail = rail
            activeDrag?.targetIndex = idx
        } else {
            activeDrag = RailDrag(id: id, fromRail: nil, globalLocation: pt,
                                  targetRail: rail, targetIndex: idx)
        }
    }

    private func commitDrag() {
        guard let drag = activeDrag else { return }
        defer { activeDrag = nil }

        let id = drag.id
        let toRail = drag.targetRail
        let toIdx = drag.targetIndex

        var leftOrder = prefs.leftRailOrder
        var rightOrder = prefs.rightRailOrder

        // A tool must live in exactly one rail — remove from both unconditionally.
        leftOrder.removeAll  { $0 == id }
        rightOrder.removeAll { $0 == id }
        // If from drawer: unhide the tool so it's visible after insertion.
        if drag.fromRail == nil { prefs.hiddenTools.remove(id) }

        // Insert at target slot
        func insert(id: String, into order: inout [String], at visIdx: Int, hiddenSet: Set<String>) {
            let visible = order.filter { !hiddenSet.contains($0) }
            if visIdx >= visible.count {
                order.append(id)
            } else {
                let anchor = visible[visIdx]
                if let i = order.firstIndex(of: anchor) {
                    order.insert(id, at: i)
                } else {
                    order.append(id)
                }
            }
        }

        let hidden = prefs.hiddenTools
        if toRail == .left  { insert(id: id, into: &leftOrder,  at: toIdx, hiddenSet: hidden) }
        if toRail == .right { insert(id: id, into: &rightOrder, at: toIdx, hiddenSet: hidden) }

        prefs.leftRailOrder  = leftOrder
        prefs.rightRailOrder = rightOrder
    }

    private func promoteOverflowTool(_ id: String) {
        if prefs.hiddenTools.contains(id) {
            prefs.hiddenTools.remove(id)
            return
        }

        if prefs.leftRailOrder.contains(id) {
            prefs.leftRailOrder = RailLayoutPolicy.moveIntoLastVisibleSlot(
                id,
                in: prefs.leftRailOrder,
                hiddenTools: prefs.hiddenTools,
                limit: leftRailToolLimit
            )
        } else if prefs.rightRailOrder.contains(id) {
            prefs.rightRailOrder = RailLayoutPolicy.moveIntoLastVisibleSlot(
                id,
                in: prefs.rightRailOrder,
                hiddenTools: prefs.hiddenTools,
                limit: rightRailToolLimit
            )
        }
    }

    // MARK: - Annotation flow

    private func refreshActiveAnnotation(at time: Double) {
        let id = annotations.annotationID(at: time)
        if id != activeAnnotationID { activeAnnotationID = id }
    }

    private func loadIntoCanvas(annotationID: UUID?) {
        if let id = annotationID, let ann = annotations.annotation(id: id) {
            canvas.drawing = ann.drawing
            appState.activeShapes = ann.shapes
        } else {
            canvas.drawing = PKDrawing()
            appState.activeShapes = []
        }
        appState.activeDrawing = canvas.drawing
    }

    private func beginInputSession() {
        if appState.isLiveMode {
            inputStartTime = player.currentTime
            return
        }
        let time = player.currentTime
        inputStartTime = time
        if let id = annotations.annotationID(at: time) {
            if id != activeAnnotationID { activeAnnotationID = id }
        } else {
            let id = annotations.create(at: time, maxTime: max(player.duration, time + 1))
            activeAnnotationID = id
        }
    }

    private func liveSnapshotCanvasSize() -> CGSize {
        if canvasFrameSize.width > 1, canvasFrameSize.height > 1 {
            return canvasFrameSize
        }
        return UIScreen.main.bounds.size
    }

    private func commitDrawing(_ drawing: PKDrawing) {
        if appState.isLiveMode {
            // Snapshot the just-finished stroke(s) as a UIImage, push it to
            // the live overlay (it has its own per-snapshot fade timer), and
            // immediately clear the PencilKit canvas so the next stroke is
            // independent.
            if !drawing.strokes.isEmpty {
                let size = liveSnapshotCanvasSize()
                let rect = CGRect(origin: .zero, size: size)
                let image = drawing.image(from: rect, scale: 0)
                liveSnapshots.append(LiveSnapshot(image: image))
            }
            canvas.drawing = PKDrawing()
            appState.activeDrawing = PKDrawing()
            inputStartTime = nil
            return
        }
        let time = inputStartTime ?? player.currentTime
        let id: UUID
        if let existing = activeAnnotationID, annotations.annotation(id: existing) != nil {
            id = existing
        } else if let foundID = annotations.annotationID(at: time) {
            id = foundID
        } else {
            id = annotations.create(at: time, maxTime: max(player.duration, time + 1))
            activeAnnotationID = id
        }
        annotations.updateDrawing(for: id, drawing: drawing)
        annotations.deleteIfEmpty(id: id)
        inputStartTime = nil
        refreshActiveAnnotation(at: player.currentTime)
    }

    private func performUndo() {
        if let id = activeAnnotationID,
           var ann = annotations.annotation(id: id),
           !ann.shapes.isEmpty {
            ann.shapes.removeLast()
            annotations.setShapes(for: id, shapes: ann.shapes)
            if let refreshed = annotations.annotation(id: id) {
                appState.activeShapes = refreshed.shapes
            }
        } else {
            canvas.undoManager?.undo()
            DispatchQueue.main.async {
                guard let id = self.activeAnnotationID else { return }
                self.annotations.updateDrawing(for: id, drawing: self.canvas.drawing)
                self.annotations.deleteIfEmpty(id: id)
            }
        }
    }

    private func performRedo() {
        canvas.undoManager?.redo()
        DispatchQueue.main.async {
            guard let id = self.activeAnnotationID else { return }
            self.annotations.updateDrawing(for: id, drawing: self.canvas.drawing)
            self.annotations.deleteIfEmpty(id: id)
        }
    }

    private func commitShape(_ shape: ShapeAnnotation) {
        if appState.isLiveMode {
            // Render the shape into a UIImage and push to the live overlay,
            // which fades it on its own timer. Don't add to activeShapes —
            // we don't want the regular shape renderer to also draw it.
            let size = liveSnapshotCanvasSize()
            let image = LiveSnapshot.render(shape: shape, canvasSize: size)
            liveSnapshots.append(LiveSnapshot(image: image))
            inputStartTime = nil
            return
        }
        let time = inputStartTime ?? player.currentTime
        let id: UUID
        if let existing = activeAnnotationID, annotations.annotation(id: existing) != nil {
            id = existing
        } else if let foundID = annotations.annotationID(at: time) {
            id = foundID
        } else {
            id = annotations.create(at: time, maxTime: max(player.duration, time + 1))
            activeAnnotationID = id
        }
        annotations.appendShape(for: id, shape: shape)
        if let updated = annotations.annotation(id: id) {
            appState.activeShapes = updated.shapes
        }
        inputStartTime = nil
        refreshActiveAnnotation(at: player.currentTime)
    }

    // MARK: - Annotated MP4 export

    private func startAnnotatedExport(sourceURL: URL) {
        // PKDrawing strokes are stored in the canvas-local coordinate space —
        // not screen space. In portrait that's a 16:9 inset frame, not the
        // full screen, so we use the size we captured via GeometryReader.
        // Fallback to screen bounds only if the canvas hasn't laid out yet.
        let canvasSize: CGSize = {
            if canvasFrameSize.width > 1, canvasFrameSize.height > 1 {
                return canvasFrameSize
            }
            return UIScreen.main.bounds.size
        }()
        let snapshot = annotations.annotations

        exportProgress.fraction = 0
        exportProgress.stage = "Preparing…"
        exportedURL = nil
        exportError = nil
        showExportProgress = true

        let newExporter = AnnotatedVideoExporter()
        exporter = newExporter

        Task { @MainActor in
            do {
                let outURL = try await newExporter.export(
                    sourceURL: sourceURL,
                    annotations: snapshot,
                    canvasSize: canvasSize,
                    progress: exportProgress
                )
                exportedURL = outURL
                showExportProgress = false
                // Defer the share sheet a tick so the progress sheet dismisses cleanly.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    showShareSheet = true
                }
            } catch AnnotatedExportError.exportCancelled {
                showExportProgress = false
            } catch {
                showExportProgress = false
                exportError = (error as? AnnotatedExportError)?.localizedDescription ?? error.localizedDescription
            }
            exporter = nil
        }
    }

    private func clearEverything() {
        annotations.clearAll()
        activeAnnotationID = nil
        canvas.drawing = PKDrawing()
        appState.activeDrawing = PKDrawing()
        appState.activeShapes = []
    }

    private func requestClearEverything() {
        guard FilmRoomSafetyPolicy.requiresDiscardConfirmation(
            annotationCount: annotations.annotations.count
        ) else { return }
        pendingDestructiveAction = .clearAll
    }

    private func requestVideoReplacement(_ action: PendingDestructiveAction) {
        if FilmRoomSafetyPolicy.requiresDiscardConfirmation(
            annotationCount: annotations.annotations.count
        ) {
            pendingDestructiveAction = action
        } else {
            performDestructiveAction(action)
        }
    }

    private func performDestructiveAction(_ action: PendingDestructiveAction) {
        pendingDestructiveAction = nil
        switch action {
        case .clearAll:
            clearEverything()
        case .replaceWithSample:
            player.loadSampleVideo()
            SessionStore.shared.setSampleVideo()
            resetForNewVideo()
            SessionStore.shared.save()
        case .replaceWithVideo(let url):
            let kept = SessionStore.shared.adopt(videoAt: url)
            player.loadVideo(url: kept)
            resetForNewVideo()
            SessionStore.shared.save()
        }
    }

    private func cancelDestructiveAction(_ action: PendingDestructiveAction) {
        pendingDestructiveAction = nil
        guard case .replaceWithVideo(let url) = action else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Pencil / gesture action handler

    private func handle(_ action: PencilActionType) {
        switch action {
        case .off:
            break
        case .toggleEraser:
            if appState.selectedTool == .eraser {
                appState.selectedTool = lastTool
            } else {
                lastTool = appState.selectedTool
                appState.selectedTool = .eraser
            }
        case .lastTool:
            let current = appState.selectedTool
            appState.selectedTool = lastTool
            lastTool = current
        case .undo:
            performUndo()
        case .clear:
            requestClearEverything()
        case .playPause:
            player.togglePlayPause()
        case .stepForward:
            player.stepForward()
        case .stepBackward:
            player.stepBackward()
        case .toggleDrawMode:
            appState.isDrawingEnabled.toggle()
        case .showSettings:
            showSettingsSheet = true
        }
    }

    // MARK: - Video import

    private func loadFromPhotos(_ item: PhotosPickerItem) async {
        defer { Task { @MainActor in pickerItem = nil } }
        do {
            guard let video = try await item.loadTransferable(type: VideoTransferable.self) else {
                await MainActor.run { importError = "No video data returned." }
                return
            }
            await MainActor.run {
                requestVideoReplacement(.replaceWithVideo(video.url))
            }
        } catch {
            await MainActor.run { importError = error.localizedDescription }
        }
    }

    private func handleFileImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let local = try VideoImport.copyToTemp(url)
                requestVideoReplacement(.replaceWithVideo(local))
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private func resetForNewVideo() {
        annotations.clearAll()
        activeAnnotationID = nil
        appState.activeShapes = []
        canvas.drawing = PKDrawing()
        appState.activeDrawing = PKDrawing()
    }
}

#Preview {
    FilmRoomView()
        .preferredColorScheme(.dark)
}

// MARK: - Live-mode snapshots

/// A single live-mode stroke or shape captured as a UIImage, fading on its
/// own per-instance timer (3 s hold → 1.5 s fade out). Replaces the old
/// global canvasOpacity/shapeOpacity fade, which made every live stroke
/// fade together AND wiped any preloaded saved annotations off the canvas.
struct LiveSnapshot: Identifiable {
    let id = UUID()
    let image: UIImage

    /// Render one shape into a UIImage sized to the canvas.
    static func render(shape: ShapeAnnotation, canvasSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        let kind = ShapeAnnotation.denormalizeKind(shape.kind, in: canvasSize)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setStrokeColor(shape.color.cgColor)
            cg.setLineWidth(shape.lineWidth)
            switch kind {
            case .line(let s, let e):
                cg.move(to: s); cg.addLine(to: e); cg.strokePath()
            case .rectangle(let r):
                cg.stroke(r)
            case .ellipse(let r):
                cg.strokeEllipse(in: r)
            case .angle(let rayA, let vertex, let rayB):
                cg.move(to: rayA); cg.addLine(to: vertex); cg.addLine(to: rayB); cg.strokePath()
            }
        }
    }
}

private struct LiveSnapshotView: View {
    let snapshot: LiveSnapshot
    let onExpire: () -> Void

    @State private var opacity: Double = 1.0

    var body: some View {
        Image(uiImage: snapshot.image)
            .resizable()
            .opacity(opacity)
            .task {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(.easeInOut(duration: 1.5)) {
                    opacity = 0
                }
                try? await Task.sleep(for: .milliseconds(1600))
                onExpire()
            }
    }
}
