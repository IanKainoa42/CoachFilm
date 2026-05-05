import PencilKit
import SwiftUI
import AVKit

struct CleanFeedView: View {
    @ObservedObject private var appState = AppState.shared
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            ZStack {
                // Non-interactive Video Player
                CleanVideoPlayerView(player: appState.player.player)
                    .ignoresSafeArea()
                
                // Non-interactive active drawing overlay
                Image(uiImage: appState.activeDrawing.image(from: UIScreen.main.bounds, scale: UIScreen.main.scale))
                    .resizable()
                    .scaledToFit()
                    .opacity(appState.canvasOpacity)
                    .ignoresSafeArea()
                
                // Non-interactive shapes overlay
                ShapeCanvasView(
                    displayShapes: appState.activeShapes,
                    activeTool: nil, // Inert tool
                    color: .clear,
                    onBeganInput: {},
                    onCommit: { _ in }
                )
                .opacity(appState.shapeOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}

// A highly simplified version of VideoPlayerView designed exclusively for
// external displays (no pan/zoom, no interaction, just aspect-fit).
struct CleanVideoPlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}
