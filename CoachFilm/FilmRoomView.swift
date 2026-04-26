import PencilKit
import SwiftUI

struct FilmRoomView: View {
    @StateObject private var player = PlayerViewModel()
    @State private var canvas = PKCanvasView()
    @State private var selectedTool: DrawingTool = .yellowPen
    @State private var isDrawingEnabled: Bool = true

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
                HStack {
                    Spacer()
                    ToolPaletteView(
                        selectedTool: $selectedTool,
                        isDrawingEnabled: $isDrawingEnabled,
                        onClear: clearCanvas
                    )
                    Spacer()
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
    }

    private func clearCanvas() {
        canvas.drawing = PKDrawing()
    }
}

#Preview {
    FilmRoomView()
        .preferredColorScheme(.dark)
}
