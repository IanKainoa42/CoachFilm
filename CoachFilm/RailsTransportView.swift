import SwiftUI

/// Transport bar used in the landscape edge-rails layout.
/// Single horizontal row: [speaker] [back-frame] [play] [fwd-frame] [time] [scrubber + ribbons] [duration]
struct RailsTransportView: View {
    @ObservedObject var viewModel: PlayerViewModel
    @ObservedObject var annotations: AnnotationStore

    @State private var showVolumeSlider: Bool = false
    @State private var volumeTimer: Timer?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                TimelineTrackLabel(title: "MARKS")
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
            }
            .padding(.horizontal, 4)

            HStack(spacing: 12) {
                volumeControl

                outlineButton(systemName: "backward.frame.fill", label: "Step back") {
                    viewModel.stepBackward()
                }

                playButton

                outlineButton(systemName: "forward.frame.fill", label: "Step forward") {
                    viewModel.stepForward()
                }

                TimelineTrackLabel(title: "PLAYBACK")

                Text(timeString(viewModel.currentTime))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .frame(width: 44, alignment: .leading)

                ScrubberView(viewModel: viewModel)
                    .frame(maxWidth: .infinity)

                Text(timeString(viewModel.duration))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.Palette.txtDim)
                    .frame(width: 44, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassSurface(cornerRadius: 18)
    }

    private var playButton: some View {
        Button {
            viewModel.togglePlayPause()
        } label: {
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 38, height: 38)
                .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 11))
                .shadow(color: Theme.Palette.accent.opacity(0.35), radius: 9, y: 6)
        }
        .accessibilityLabel(viewModel.isPlaying ? "Pause" : "Play")
    }

    private func outlineButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.Palette.txt)
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Theme.Palette.railBorder, lineWidth: 1)
                )
        }
        .accessibilityLabel(label)
    }

    private var volumeControl: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.isMuted.toggle()
                showVolumeSlider = true
                resetVolumeTimer()
            } label: {
                Image(systemName: viewModel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.txt)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(Theme.Palette.railBorder, lineWidth: 1)
                    )
            }

            if showVolumeSlider {
                Slider(value: $viewModel.volume, in: 0...1)
                    .tint(Theme.Palette.accent)
                    .frame(width: 80)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .onChange(of: viewModel.volume) { _, _ in
                        resetVolumeTimer()
                    }
            }
        }
    }

    private func resetVolumeTimer() {
        volumeTimer?.invalidate()
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
            withAnimation { showVolumeSlider = false }
        }
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
