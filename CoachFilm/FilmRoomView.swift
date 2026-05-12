import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct FilmRoomView: View {
    @ObservedObject private var appState = AppState.shared

    @ObservedObject private var player = AppState.shared.player
    @ObservedObject private var settings = AppState.shared.settings
    @ObservedObject private var annotations = AppState.shared.annotations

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
    @State private var importError: String?

    // Rail popovers (landscape)
    @State private var showRailColors = false
    @State private var showRailShapes = false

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

    private static let speedSteps: [Float] = [0.25, 0.5, 1.0, 1.5, 2.0]

    private var pencilKitDrawingEnabled: Bool {
        appState.isDrawingEnabled && !appState.selectedTool.isShape
    }

    private var activeShapeTool: ShapeTool? {
        appState.isDrawingEnabled ? appState.selectedTool.shapeTool : nil
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscapeRegular = sizeClass != .compact && geo.size.width > geo.size.height

            Group {
                if isLandscapeRegular {
                    landscapeLayout
                } else {
                    portraitLayout
                }
            }
        }
        .onAppear { player.loadSampleVideo() }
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
    }

    // MARK: - Shared video + canvas + shapes stack

    private var videoCanvasStack: some View {
        GeometryReader { canvasGeo in
            ZoomableContainer {
                ZStack {
                    VideoPlayerView(player: player.player)

                    PencilCanvasView(
                        canvas: $canvas,
                        tool: appState.selectedTool,
                        isDrawingEnabled: pencilKitDrawingEnabled,
                        onPencilDoubleTap: { handle(settings.doubleTapAction) },
                        onPencilSqueeze:   { handle(settings.squeezeAction) },
                        onTwoFingerTap:    { player.togglePlayPause() },
                        onTwoFingerSwipeUp: { clearEverything() },
                        onUserBeganDrawing: { beginInputSession() },
                        onUserEndedDrawing: { drawing in commitDrawing(drawing) },
                        onDrawingDidChange: { drawing in appState.activeDrawing = drawing }
                    )
                    .opacity(appState.canvasOpacity)

                    ShapeCanvasView(
                        displayShapes: appState.activeShapes,
                        activeTool: activeShapeTool,
                        color: lastInkColor,
                        onBeganInput: { beginInputSession() },
                        onCommit: { shape in commitShape(shape) }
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
            videoCanvasStack.ignoresSafeArea()
            landscapeRailsOverlay
        }
    }

    private var landscapeRailsOverlay: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                leftRail
                    .padding(.leading, 8)
                    .padding(.vertical, 16)

                Spacer(minLength: 0)

                rightRail
                    .padding(.trailing, 8)
                    .padding(.vertical, 16)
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
                    .padding(.horizontal, Theme.Metrics.railWidth + 24)
                    .padding(.bottom, 16)
            }
        }
    }

    private var leftRail: some View {
        EdgeRailView {
            // Import (Menu)
            Menu {
                Button { showPhotosPicker = true } label: {
                    Label("Photos", systemImage: "photo.on.rectangle")
                }
                Button { showFileImporter = true } label: {
                    Label("Files", systemImage: "folder")
                }
                Divider()
                Button {
                    player.loadSampleVideo()
                    annotations.clearAll()
                    activeAnnotationID = nil
                    appState.activeShapes = []
                    canvas.drawing = PKDrawing()
                    appState.activeDrawing = PKDrawing()
                } label: {
                    Label("Sample", systemImage: "film")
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

            railSpacer

            // Live
            RailTile(
                systemImage: "flame.fill",
                style: appState.isLiveMode ? .live : .neutral,
                isPulsing: appState.isLiveMode
            ) {
                appState.isLiveMode.toggle()
            }

            // Color swatch
            colorSwatchTile

            // Pen
            RailTile(
                systemImage: "pencil.tip",
                style: isToolSelected(.pen) ? .selected : .neutral
            ) {
                appState.selectedTool = .pen(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            }

            // Highlight
            RailTile(
                systemImage: "highlighter",
                style: isToolSelected(.highlighter) ? .selected : .neutral
            ) {
                appState.selectedTool = .highlighter(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            }

            // Eraser
            RailTile(
                systemImage: "eraser",
                style: isToolSelected(.eraser) ? .selected : .neutral
            ) {
                appState.selectedTool = .eraser
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            }

            // Shapes
            shapesTile

            // Clear
            RailTile(systemImage: "trash", style: .danger) {
                clearEverything()
            }

            Spacer(minLength: 0)

            // Settings
            RailTile(systemImage: "gearshape") {
                showSettingsSheet = true
            }
        }
    }

    private var rightRail: some View {
        EdgeRailView {
            // Share — menu offers original or annotated MP4.
            // (AirPlay button removed — AVRoutePickerView only routes the
            // AVPlayer's video stream, which Mac AirPlay Receivers don't
            // accept. For screen mirroring, the user opens Control Center.)
            shareTile

            railSpacer

            // Undo
            RailTile(systemImage: "arrow.uturn.backward") {
                canvas.undoManager?.undo()
            }

            // Redo
            RailTile(systemImage: "arrow.uturn.forward") {
                canvas.undoManager?.redo()
            }

            Spacer(minLength: 0)

            // Speed
            RailTile(systemImage: nil, customLabel: speedLabel) {
                cycleSpeed()
            }
        }
    }

    private var railSpacer: some View {
        Color.clear.frame(height: 8)
    }

    private var colorSwatchTile: some View {
        Button {
            showRailColors = true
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
        .popover(isPresented: $showRailColors, arrowEdge: .leading) {
            ColorPickerGrid(selectedColor: currentInkColor) { color in
                switch appState.selectedTool {
                case .pen:
                    appState.selectedTool = .pen(color)
                case .highlighter:
                    appState.selectedTool = .highlighter(color)
                default:
                    appState.selectedTool = .pen(color)
                }
                lastInkColor = color
                showRailColors = false
            }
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
    }

    private var shapesTile: some View {
        let activeShape = appState.selectedTool.shapeTool
        let isSelected = activeShape != nil && appState.isDrawingEnabled
        return RailTile(
            systemImage: activeShape?.systemImage ?? "square.on.circle",
            style: isSelected ? .selected : .neutral
        ) {
            showRailShapes = true
        }
        .popover(isPresented: $showRailShapes, arrowEdge: .leading) {
            ShapesPopover(
                selectedTool: $appState.selectedTool,
                isDrawingEnabled: $appState.isDrawingEnabled,
                onPick: { showRailShapes = false }
            )
        }
    }

    private var currentInkColor: UIColor {
        appState.selectedTool.inkColor ?? lastInkColor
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

            Button { showSettingsSheet = true } label: {
                chromeIcon("gearshape.fill")
            }
            .accessibilityLabel("Gesture settings")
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
                player.loadSampleVideo()
                annotations.clearAll()
                activeAnnotationID = nil
                appState.activeShapes = []
                canvas.drawing = PKDrawing()
                appState.activeDrawing = PKDrawing()
            } label: {
                Label("Sample", systemImage: "film")
            }
        } label: {
            chromeIcon("square.and.arrow.down")
        }
        .accessibilityLabel("Open video source")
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
    }

    private var portraitToolDock: some View {
        // 9-col grid: Pen, Highlight, Color, Eraser, Shapes, Live, Undo, Redo, Clear.
        // (Spec calls for 8 + no Redo; Ian wants Redo too — bumped to 9.)
        let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.Metrics.tightGap), count: 9)
        return LazyVGrid(columns: columns, spacing: Theme.Metrics.tightGap) {
            dockTile(
                icon: "pencil.tip",
                label: "Pen",
                selected: isToolSelected(.pen)
            ) {
                appState.selectedTool = .pen(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
            }

            dockTile(
                icon: "highlighter",
                label: "Highlight",
                selected: isToolSelected(.highlighter)
            ) {
                appState.selectedTool = .highlighter(currentInkColor)
                if !appState.isDrawingEnabled { appState.isDrawingEnabled = true }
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
                canvas.undoManager?.undo()
            }

            dockTile(icon: "arrow.uturn.forward", label: "Redo") {
                canvas.undoManager?.redo()
            }

            dockTile(icon: "trash", label: "Clear", tint: .danger) {
                clearEverything()
            }
        }
        .padding(10)
        .glassSurface(cornerRadius: 14)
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
            .aspectRatio(1.0 / 1.05, contentMode: .fit)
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
            showRailColors = true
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
        .popover(isPresented: $showRailColors) {
            ColorPickerGrid(selectedColor: currentInkColor) { color in
                switch appState.selectedTool {
                case .pen:
                    appState.selectedTool = .pen(color)
                case .highlighter:
                    appState.selectedTool = .highlighter(color)
                default:
                    appState.selectedTool = .pen(color)
                }
                lastInkColor = color
                showRailColors = false
            }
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
        VStack(spacing: 6) {
            AnnotationTimelineView(
                store: annotations,
                duration: max(player.duration, 0.1),
                currentTime: player.currentTime
            )
            ScrubberView(viewModel: player)
                .frame(height: 18)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: 76)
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
            }
        case .clear:
            clearEverything()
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
                player.loadVideo(url: video.url)
                resetForNewVideo()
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
                player.loadVideo(url: local)
                resetForNewVideo()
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
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setStrokeColor(shape.color.cgColor)
            cg.setLineWidth(shape.lineWidth)
            switch shape.kind {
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
