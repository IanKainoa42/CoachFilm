import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct FilmRoomView: View {
    @StateObject private var player = PlayerViewModel()
    @State private var canvas = PKCanvasView()
    @State private var selectedTool: DrawingTool = .yellowPen
    @State private var isDrawingEnabled: Bool = true

    @State private var pickerItem: PhotosPickerItem?
    @State private var showPhotosPicker = false
    @State private var showFileImporter = false
    @State private var importError: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ZStack {
                VideoPlayerView(player: player.player)
                    .ignoresSafeArea()

                PencilCanvasView(
                    canvas: $canvas,
                    tool: selectedTool,
                    isDrawingEnabled: isDrawingEnabled
                )
                .ignoresSafeArea()
                .allowsHitTesting(isDrawingEnabled)
            }

            VStack {
                HStack(alignment: .top) {
                    sourceMenu
                        .padding(.leading, 16)
                    Spacer()
                    ToolPaletteView(
                        selectedTool: $selectedTool,
                        isDrawingEnabled: $isDrawingEnabled,
                        onClear: clearCanvas
                    )
                    Spacer()
                    Color.clear.frame(width: 56, height: 56)
                        .padding(.trailing, 16)
                }
                .padding(.top, 12)

                Spacer()

                TransportControlsView(viewModel: player)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
            }
        }
        .onAppear {
            player.loadSampleVideo()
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
            Button {
                showPhotosPicker = true
            } label: {
                Label("Photos", systemImage: "photo.on.rectangle")
            }
            Button {
                showFileImporter = true
            } label: {
                Label("Files", systemImage: "folder")
            }
            Divider()
            Button {
                player.loadSampleVideo()
                clearCanvas()
            } label: {
                Label("Sample", systemImage: "film")
            }
        } label: {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 56, height: 56)
                .foregroundStyle(.white)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.1), lineWidth: 1))
        }
        .accessibilityLabel("Open video source")
    }

    private func clearCanvas() {
        canvas.drawing = PKDrawing()
    }

    private func loadFromPhotos(_ item: PhotosPickerItem) async {
        defer { Task { @MainActor in pickerItem = nil } }
        do {
            guard let video = try await item.loadTransferable(type: VideoTransferable.self) else {
                await MainActor.run { importError = "No video data returned." }
                return
            }
            await MainActor.run {
                player.loadVideo(url: video.url)
                clearCanvas()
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
                clearCanvas()
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }
}

#Preview {
    FilmRoomView()
        .preferredColorScheme(.dark)
}
