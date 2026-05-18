import SwiftUI

struct AnnotationTimelineView: View {
    @ObservedObject var store: AnnotationStore
    let duration: Double
    let currentTime: Double
    var onScrubStart: () -> Void = {}
    var onScrubUpdate: (Double) -> Void = { _ in }
    var onScrubEnd: (Double) -> Void = { _ in }

    private let height: CGFloat = 22
    private let edgeGrabZone: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                // Track background
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.06))
                    .frame(height: height)

                // Ribbons
                ForEach(store.annotations) { ann in
                    AnnotationRibbon(
                        annotation: ann,
                        totalDuration: duration,
                        trackWidth: width,
                        height: height,
                        edgeGrabZone: edgeGrabZone,
                        currentTime: currentTime,
                        onResize: { newStart, newEnd in
                            store.setRange(for: ann.id,
                                           start: newStart,
                                           end: newEnd,
                                           maxTime: max(duration, 0.1))
                        },
                        onDelete: { store.delete(id: ann.id) },
                        onScrubStart: onScrubStart,
                        onScrubUpdate: onScrubUpdate,
                        onScrubEnd: onScrubEnd
                    )
                }

                // Playhead tick
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 1.5, height: height + 6)
                    .offset(x: max(0, min(width, CGFloat(progress()) * width)) - 0.75,
                            y: -3)
            }
            .frame(height: height + 6)
        }
        .frame(height: height + 6)
    }

    private func progress() -> Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, currentTime / duration))
    }
}

private struct AnnotationRibbon: View {
    let annotation: Annotation
    let totalDuration: Double
    let trackWidth: CGFloat
    let height: CGFloat
    let edgeGrabZone: CGFloat
    let currentTime: Double
    let onResize: (Double, Double) -> Void
    let onDelete: () -> Void
    let onScrubStart: () -> Void
    let onScrubUpdate: (Double) -> Void
    let onScrubEnd: (Double) -> Void

    @State private var dragMode: DragMode? = nil
    @State private var initialStart: Double = 0
    @State private var initialEnd: Double = 0
    @State private var lastEdgeTime: Double = 0

    private enum DragMode { case left, right, body }

    private var startX: CGFloat {
        guard totalDuration > 0 else { return 0 }
        return CGFloat(annotation.startTime / totalDuration) * trackWidth
    }

    private var widthPx: CGFloat {
        guard totalDuration > 0 else { return 0 }
        return max(8, CGFloat(annotation.duration / totalDuration) * trackWidth)
    }

    private var isActive: Bool {
        annotation.contains(currentTime)
    }

    var body: some View {
        let bodyFill = Color.yellow.opacity(isActive ? 0.55 : 0.28)
        let borderColor = Color.yellow.opacity(isActive ? 0.95 : 0.55)

        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(bodyFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(borderColor, lineWidth: isActive ? 2 : 1)
                )
                .frame(width: widthPx, height: height)

            // Edge grippers (visual hints)
            HStack {
                Capsule()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 3, height: height - 6)
                    .padding(.leading, 3)
                Spacer()
                Capsule()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: 3, height: height - 6)
                    .padding(.trailing, 3)
            }
            .frame(width: widthPx, height: height)
        }
        .offset(x: startX)
        .contentShape(Rectangle().size(width: widthPx, height: height).offset(x: startX))
        .gesture(dragGesture)
        .contextMenu {
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete annotation", systemImage: "trash")
            }
            Text(timeRange())
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragMode == nil {
                    initialStart = annotation.startTime
                    initialEnd = annotation.endTime
                    let localX = value.startLocation.x - startX
                    if localX < edgeGrabZone {
                        dragMode = .left
                    } else if localX > widthPx - edgeGrabZone {
                        dragMode = .right
                    } else {
                        dragMode = .body
                    }
                    if dragMode == .left || dragMode == .right {
                        onScrubStart()
                    }
                }
                let dt = secondsPerPoint() * Double(value.translation.width)
                switch dragMode {
                case .left:
                    let newStart = initialStart + dt
                    let clampedStart = min(newStart, initialEnd - 0.1)
                    onResize(clampedStart, initialEnd)
                    lastEdgeTime = clampedStart
                    onScrubUpdate(clampedStart)
                case .right:
                    let newEnd = initialEnd + dt
                    let clampedEnd = max(newEnd, initialStart + 0.1)
                    onResize(initialStart, clampedEnd)
                    lastEdgeTime = clampedEnd
                    onScrubUpdate(clampedEnd)
                case .body:
                    let dur = initialEnd - initialStart
                    let newStart = max(0, min(totalDuration - dur, initialStart + dt))
                    onResize(newStart, newStart + dur)
                case .none:
                    break
                }
            }
            .onEnded { _ in
                if dragMode == .left || dragMode == .right {
                    onScrubEnd(lastEdgeTime)
                }
                dragMode = nil
            }
    }

    private func secondsPerPoint() -> Double {
        guard trackWidth > 0 else { return 0 }
        return totalDuration / Double(trackWidth)
    }

    private func timeRange() -> String {
        String(format: "%.1fs → %.1fs   (%.1fs on screen)",
               annotation.startTime, annotation.endTime, annotation.duration)
    }
}
