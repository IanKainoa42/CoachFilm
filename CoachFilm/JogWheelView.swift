import SwiftUI

struct JogWheelView: View {
    @ObservedObject var viewModel: PlayerViewModel
    
    @State private var dragOffset: CGFloat = 0
    @State private var lastReportedOffset: CGFloat = 0
    
    private let sensitivity: CGFloat = 10 // Pixels per frame
    
    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Background ticks
                HStack(spacing: 8) {
                    ForEach(0..<20) { i in
                        Rectangle()
                            .fill(.white.opacity(0.3))
                            .frame(width: 1, height: i % 5 == 0 ? 20 : 10)
                    }
                }
                .offset(x: dragOffset.truncatingRemainder(dividingBy: 8 * 20))
                
                // Center marker
                Rectangle()
                    .fill(.orange)
                    .frame(width: 2, height: 30)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragOffset == 0 {
                            viewModel.beginScrubbing()
                        }
                        
                        let delta = value.translation.width - lastReportedOffset
                        dragOffset = value.translation.width
                        
                        if abs(delta) >= sensitivity {
                            let steps = Int(delta / sensitivity)
                            if steps > 0 {
                                for _ in 0..<steps { viewModel.stepForward() }
                            } else {
                                for _ in 0..<abs(steps) { viewModel.stepBackward() }
                            }
                            lastReportedOffset += CGFloat(steps) * sensitivity
                        }
                    }
                    .onEnded { _ in
                        viewModel.endScrubbing()
                        withAnimation(.spring()) {
                            dragOffset = 0
                        }
                        lastReportedOffset = 0
                    }
            )
        }
        .frame(height: 50)
    }
}
