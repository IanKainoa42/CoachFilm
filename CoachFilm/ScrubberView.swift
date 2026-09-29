import SwiftUI

/// Custom scrubber with iOS-Music-style hold-to-zoom precision.
/// Drag horizontally to scrub. Drag vertically away from the slider to slow
/// the scrub rate, getting frame-level control without a tiny touch target.
struct ScrubberView: View {
    @ObservedObject var viewModel: PlayerViewModel

    @State private var dragOriginTime: Double? = nil
    @State private var verticalOffset: CGFloat = 0
    @State private var lastScrubTime: Double = 0

    private let trackHeight: CGFloat = 5
    private let thumbSize: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let progress = clampedProgress()
            let thumbX = max(0, min(width, CGFloat(progress) * width))
            let speed = ScrubSpeed.from(verticalOffset: verticalOffset)
            let scrubbing = dragOriginTime != nil

            ZStack(alignment: .leading) {
                // Track
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: trackHeight)
                // Progress fill
                Capsule()
                    .fill(Color.white.opacity(scrubbing ? 1.0 : 0.85))
                    .frame(width: thumbX, height: trackHeight)
                // Thumb
                Circle()
                    .fill(Color.white)
                    .frame(width: scrubbing ? thumbSize + 4 : thumbSize,
                           height: scrubbing ? thumbSize + 4 : thumbSize)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(x: thumbX - (scrubbing ? (thumbSize + 4) / 2 : thumbSize / 2))
                    .animation(.easeOut(duration: 0.12), value: scrubbing)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
            .gesture(scrubGesture(width: width))
            .overlay(alignment: .top) {
                if scrubbing && speed != .normal {
                    SpeedIndicator(speed: speed)
                        .offset(y: -verticalOffset - 14)
                        .transition(.opacity)
                        .animation(.easeOut(duration: 0.12), value: speed)
                }
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue(
            TimelineInteractionPolicy.playbackAccessibilityValue(
                currentTime: viewModel.currentTime,
                duration: viewModel.duration
            )
        )
        .accessibilityHint("Swipe up or down to seek.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                adjustPlayback(.increment)
            case .decrement:
                adjustPlayback(.decrement)
            @unknown default:
                break
            }
        }
    }

    private func adjustPlayback(_ direction: TimelineAdjustment) {
        let time = TimelineInteractionPolicy.adjustedPlaybackTime(
            currentTime: viewModel.currentTime,
            duration: viewModel.duration,
            direction: direction
        )
        viewModel.seekSmoothly(to: time, precise: true)
    }

    private func clampedProgress() -> Double {
        guard viewModel.duration > 0 else { return 0 }
        return max(0, min(1, viewModel.currentTime / viewModel.duration))
    }

    private func scrubGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragOriginTime == nil {
                    // First frame: jump thumb to tap location and anchor.
                    let x = max(0, min(width, value.startLocation.x))
                    let initialTime = (Double(x) / Double(width)) * max(viewModel.duration, 0.001)
                    dragOriginTime = initialTime
                    viewModel.beginScrubbing()
                    viewModel.seekSmoothly(to: initialTime, precise: false)
                    lastScrubTime = initialTime
                }

                let dy = value.location.y - value.startLocation.y
                verticalOffset = abs(dy)

                let speed = ScrubSpeed.from(verticalOffset: verticalOffset)
                let dx = Double(value.location.x - value.startLocation.x)
                let secondsPerPoint = (max(viewModel.duration, 0.001) / Double(width)) * speed.factor
                let newTime = max(0, min(viewModel.duration,
                                         (dragOriginTime ?? 0) + dx * secondsPerPoint))
                lastScrubTime = newTime
                viewModel.seekSmoothly(to: newTime, precise: false)
            }
            .onEnded { _ in
                let final = lastScrubTime
                viewModel.seekSmoothly(to: final, precise: true)
                viewModel.endScrubbing()
                dragOriginTime = nil
                verticalOffset = 0
            }
    }
}

private enum ScrubSpeed: Equatable {
    case normal
    case half
    case quarter
    case fine

    var factor: Double {
        switch self {
        case .normal: return 1.0
        case .half: return 0.5
        case .quarter: return 0.25
        case .fine: return 0.08
        }
    }

    var label: String {
        switch self {
        case .normal: return "Hi-Speed Scrubbing"
        case .half: return "Half-Speed Scrubbing"
        case .quarter: return "Quarter-Speed Scrubbing"
        case .fine: return "Fine Scrubbing"
        }
    }

    static func from(verticalOffset: CGFloat) -> ScrubSpeed {
        switch verticalOffset {
        case ..<50: return .normal
        case 50..<110: return .half
        case 110..<180: return .quarter
        default: return .fine
        }
    }
}

private struct SpeedIndicator: View {
    let speed: ScrubSpeed

    var body: some View {
        Text(speed.label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.black.opacity(0.7), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
    }
}
