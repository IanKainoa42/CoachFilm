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

            ZStack {
                Theme.Palette.screenBG.ignoresSafeArea()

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
                    }
                }
                .ignoresSafeArea()

                if isLandscapeRegular {
                    landscapeRailsOverlay
                } else {
                    compactOverlay
                }
            }
        }
        .onAppear { player.loadSampleVideo() }
        .onChange(of: player.currentTime) { _, time in
            if inputStartTime != nil { return }
            refreshActiveAnnotation(at: time)
        }
        .onChange(of: annotations.annotations) { _, _ in
            if inputStartTime != nil { return }
            refreshActiveAnnotation(at: player.currentTime)
        }
        .onChange(of: activeAnnotationID) { _, newID in
            if inputStartTime != nil { return }
            loadIntoCanvas(annotationID: newID)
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

    // MARK: - Landscape (edge rails) overlay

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

    // MARK: - Compact (existing) overlay

    private var compactOverlay: some View {
        ZStack {
            VStack {
                HStack(alignment: .top) {
                    sourceMenu
                        .padding(.leading, 16)

                    Spacer()

                    if sizeClass != .compact {
                        ToolPaletteView(
                            selectedTool: $appState.selectedTool,
                            isDrawingEnabled: $appState.isDrawingEnabled,
                            isLiveMode: $appState.isLiveMode,
                            onClear: clearEverything
                        )
                        Spacer()
                    }

                    HStack(spacing: 12) {
                        compactShareButton
                        settingsButton
                    }
                    .padding(.trailing, 16)
                }
                .padding(.top, 12)

                Spacer()

                TransportControlsView(viewModel: player, annotations: annotations)
                    .padding(.horizontal, sizeClass == .compact ? 8 : 24)
                    .padding(.bottom, 18)
            }

            if sizeClass == .compact {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        ToolPaletteView(
                            selectedTool: $appState.selectedTool,
                            isDrawingEnabled: $appState.isDrawingEnabled,
                            isLiveMode: $appState.isLiveMode,
                            onClear: clearEverything
                        )
                        .padding(.trailing, 16)
                        .padding(.bottom, 150)
                    }
                }
            }
        }
    }

    private var sourceMenu: some View {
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
            cornerIcon("tray.and.arrow.down.fill")
        }
        .accessibilityLabel("Open video source")
    }

    private var settingsButton: some View {
        Button {
            showSettingsSheet = true
        } label: {
            cornerIcon("gearshape.fill")
        }
        .accessibilityLabel("Gesture settings")
    }

    private var compactShareButton: some View {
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
            cornerIcon("square.and.arrow.up")
        }
        .disabled(url == nil)
    }

    private func cornerIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 22, weight: .semibold))
            .frame(width: 56, height: 56)
            .foregroundStyle(.white)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.1), lineWidth: 1))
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

    private func commitDrawing(_ drawing: PKDrawing) {
        if appState.isLiveMode {
            Task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation(.easeInOut(duration: 1.5)) {
                    appState.canvasOpacity = 0
                }
                try? await Task.sleep(for: .seconds(1.5))
                canvas.drawing = PKDrawing()
                appState.activeDrawing = PKDrawing()
                appState.canvasOpacity = 1.0
            }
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
            appState.activeShapes.append(shape)
            Task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation(.easeInOut(duration: 1.5)) {
                    appState.shapeOpacity = 0
                }
                try? await Task.sleep(for: .seconds(1.5))
                appState.activeShapes.removeAll { $0.id == shape.id }
                appState.shapeOpacity = 1.0
            }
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
        // Snapshot canvas size before we present the sheet (which can alter layout).
        let canvasSize = UIScreen.main.bounds.size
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
