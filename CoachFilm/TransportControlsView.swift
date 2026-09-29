import SwiftUI

struct TransportControlsView: View {
    @ObservedObject var viewModel: PlayerViewModel
    @ObservedObject var annotations: AnnotationStore
    
    @State private var showVolumeSlider: Bool = false
    @State private var volumeTimer: Timer?

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                TimelineTrackLabel(title: "PLAYBACK")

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
                TimelineTrackLabel(title: "MARKS")
                Color.clear.frame(width: 56, height: 1)
                AnnotationTimelineView(
                    store: annotations,
                    duration: max(viewModel.duration, 0.1),
                    currentTime: viewModel.currentTime,
                    onScrubStart: { viewModel.beginScrubbing() },
                    onScrubUpdate: { t in viewModel.seekSmoothly(to: t, precise: false) },
                    onScrubEnd: { t in
                        viewModel.seekSmoothly(to: t, precise: true)
                        viewModel.endScrubbing()
                    }
                )
                Color.clear.frame(width: 56, height: 1)
            }

            HStack(spacing: 28) {
                volumeControl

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
                
                speedSelector
            }

            JogWheelView(viewModel: viewModel)
                .padding(.top, 8)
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

    private var speedSelector: some View {
        Menu {
            Picker("Playback Speed", selection: $viewModel.speed) {
                Text("0.25x").tag(Float(0.25))
                Text("0.5x").tag(Float(0.5))
                Text("1x").tag(Float(1.0))
                Text("2x").tag(Float(2.0))
            }
        } label: {
            Text("\(String(format: "%.1f", viewModel.speed))x")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(Color.white.opacity(0.1), in: Circle())
        }
    }

    private var volumeControl: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.isMuted.toggle()
                showVolumeSlider = true
                resetVolumeTimer()
            } label: {
                Image(systemName: viewModel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Color.white.opacity(0.1), in: Circle())
            }

            if showVolumeSlider {
                Slider(value: $viewModel.volume, in: 0...1)
                    .tint(.white)
                    .frame(width: 80)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .onChange(of: viewModel.volume) { _, _ in
                        resetVolumeTimer()
                    }
            }
        }
    }

    private func resetVolumeTimer() {
        volumeTimer?.invalidate()
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
            withAnimation {
                showVolumeSlider = false
            }
        }
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
