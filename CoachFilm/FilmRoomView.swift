import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct FilmRoomView: View {
    @StateObject private var player = PlayerViewModel()
    @StateObject private var settings = GestureSettings()
    @StateObject private var annotations = AnnotationStore()

    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var canvas = PKCanvasView()
    @State private var selectedTool: DrawingTool = .yellowPen
    @State private var lastTool: DrawingTool = .yellowPen
    @State private var lastInkColor: UIColor = .systemYellow
    @State private var isDrawingEnabled: Bool = true

    @State private var isLiveMode: Bool = false
    @State private var canvasOpacity: Double = 1.0
    @State private var shapeOpacity: Double = 1.0

    @State private var activeAnnotationID: UUID? = nil
    @State private var displayShapes: [ShapeAnnotation] = []
    @State private var inputStartTime: Double? = nil

    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showFileImporter = false
    @State private var showSettingsSheet = false
    @State private var importError: String?

    private var pencilKitDrawingEnabled: Bool {
        isDrawingEnabled && !selectedTool.isShape
    }

    private var activeShapeTool: ShapeTool? {
        isDrawingEnabled ? selectedTool.shapeTool : nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ZStack {
                VideoPlayerView(player: player.player)
                    .ignoresSafeArea()

                PencilCanvasView(
                    canvas: $canvas,
                    tool: selectedTool,
                    isDrawingEnabled: pencilKitDrawingEnabled,
                    onPencilDoubleTap: { handle(settings.doubleTapAction) },
                    onPencilSqueeze:   { handle(settings.squeezeAction) },
                    onTwoFingerTap:    { player.togglePlayPause() },
                    onTwoFingerSwipeUp: { clearEverything() },
                    onUserBeganDrawing: { beginInputSession() },
                    onUserEndedDrawing: { drawing in
                        commitDrawing(drawing)
                    }
                )
                .opacity(canvasOpacity)
                .ignoresSafeArea()

                ShapeCanvasView(
                    displayShapes: displayShapes,
                    activeTool: activeShapeTool,
                    color: lastInkColor,
                    onBeganInput: { beginInputSession() },
                    onCommit: { shape in
                        commitShape(shape)
                    }
                )
                .opacity(shapeOpacity)
                .ignoresSafeArea()
            }

            VStack {
                HStack(alignment: .top) {
                    HStack(spacing: 12) {
                        sourceMenu
                        actionsMenu
                    }
                    .padding(.leading, 16)
                    
                    Spacer()
                    
                    if sizeClass != .compact {
                        ToolPaletteView(
                            selectedTool: $selectedTool,
                            isDrawingEnabled: $isDrawingEnabled,
                            isLiveMode: $isLiveMode,
                            onClear: clearEverything
                        )
                        Spacer()
                    }
                    
                    settingsButton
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
                            selectedTool: $selectedTool,
                            isDrawingEnabled: $isDrawingEnabled,
                            isLiveMode: $isLiveMode,
                            onClear: clearEverything
                        )
                        .padding(.trailing, 16)
                        .padding(.bottom, 150)
                    }
                }
            }
        }
        .onAppear {
            player.loadSampleVideo()
        }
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
        .onChange(of: selectedTool) { oldValue, newValue in
            if oldValue != newValue && oldValue != .eraser && !oldValue.isShape {
                lastTool = oldValue
            }
            if let color = newValue.inkColor {
                lastInkColor = color
            }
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
                displayShapes = []
                canvas.drawing = PKDrawing()
            } label: {
                Label("Sample", systemImage: "film")
            }
        } label: {
            cornerIcon("tray.and.arrow.down.fill")
        }
        .accessibilityLabel("Open video source")
    }

    private var actionsMenu: some View {
        Menu {
            // AirPlay / Screen Mirroring
            ControlGroup {
                AirPlayView()
                    .frame(width: 44, height: 44)
            }
            
            // Share Video
            if let url = (player.player.currentItem?.asset as? AVURLAsset)?.url {
                ShareLink(item: url) {
                    Label("Share Video", systemImage: "square.and.arrow.up")
                }
            }
            
            Divider()
            
            Button(role: .destructive) {
                clearEverything()
            } label: {
                Label("Clear All Drawings", systemImage: "trash")
            }
        } label: {
            cornerIcon("ellipsis.circle.fill")
        }
        .accessibilityLabel("Additional actions")
    }

    private var settingsButton: some View {
        Button {
            showSettingsSheet = true
        } label: {
            cornerIcon("gearshape.fill")
        }
        .accessibilityLabel("Gesture settings")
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
        if id != activeAnnotationID {
            activeAnnotationID = id
        }
    }

    private func loadIntoCanvas(annotationID: UUID?) {
        if let id = annotationID, let ann = annotations.annotation(id: id) {
            canvas.drawing = ann.drawing
            displayShapes = ann.shapes
        } else {
            canvas.drawing = PKDrawing()
            displayShapes = []
        }
    }

    private func beginInputSession() {
        if isLiveMode {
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
        if isLiveMode {
            Task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation(.easeInOut(duration: 1.5)) {
                    canvasOpacity = 0
                }
                try? await Task.sleep(for: .seconds(1.5))
                canvas.drawing = PKDrawing()
                canvasOpacity = 1.0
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
        if isLiveMode {
            displayShapes.append(shape)
            Task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation(.easeInOut(duration: 1.5)) {
                    shapeOpacity = 0
                }
                try? await Task.sleep(for: .seconds(1.5))
                displayShapes.removeAll { $0.id == shape.id }
                shapeOpacity = 1.0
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
            displayShapes = updated.shapes
        }
        inputStartTime = nil
        refreshActiveAnnotation(at: player.currentTime)
    }

    private func clearEverything() {
        annotations.clearAll()
        activeAnnotationID = nil
        canvas.drawing = PKDrawing()
        displayShapes = []
    }

    // MARK: - Pencil / gesture action handler

    private func handle(_ action: PencilActionType) {
        switch action {
        case .off:
            break
        case .toggleEraser:
            if selectedTool == .eraser {
                selectedTool = lastTool
            } else {
                lastTool = selectedTool
                selectedTool = .eraser
            }
        case .lastTool:
            let current = selectedTool
            selectedTool = lastTool
            lastTool = current
        case .undo:
            if let id = activeAnnotationID,
               var ann = annotations.annotation(id: id),
               !ann.shapes.isEmpty {
                ann.shapes.removeLast()
                annotations.setShapes(for: id, shapes: ann.shapes)
                if let refreshed = annotations.annotation(id: id) {
                    displayShapes = refreshed.shapes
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
            isDrawingEnabled.toggle()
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
        displayShapes = []
        canvas.drawing = PKDrawing()
    }
}

#Preview {
    FilmRoomView()
        .preferredColorScheme(.dark)
}
