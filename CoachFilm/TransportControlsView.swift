import SwiftUI

struct TransportControlsView: View {
    @ObservedObject var viewModel: PlayerViewModel
    @ObservedObject var annotations: AnnotationStore

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text(timeString(viewModel.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 56, alignment: .leading)

                ScrubberView(viewModel: viewModel)

                Text(timeString(viewModel.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 56, alignment: .trailing)
            }

            HStack(spacing: 12) {
                Color.clear.frame(width: 56, height: 1)
                AnnotationTimelineView(
                    store: annotations,
                    duration: max(viewModel.duration, 0.1),
                    currentTime: viewModel.currentTime
                )
                Color.clear.frame(width: 56, height: 1)
            }

            HStack(spacing: 28) {
                transportButton(systemName: "backward.frame.fill", label: "Step back") {
                    viewModel.stepBackward()
                }

                Button {
                    viewModel.togglePlayPause()
                } label: {
                    Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 72, height: 56)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel(viewModel.isPlaying ? "Pause" : "Play")

                transportButton(systemName: "forward.frame.fill", label: "Step forward") {
                    viewModel.stepForward()
                }
            }

            JogWheelView(viewModel: viewModel)
                .padding(.top, 4)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.1), lineWidth: 1))
    }

    private func transportButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 56)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel(label)
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
