import SwiftUI

struct CoachMarkOverlay: View {
    let mark: CoachMark
    let anchors: [String: CGRect]
    let containerSize: CGSize
    let onDismiss: () -> Void

    private let spotlightPadding: CGFloat = 10
    private let spotlightCornerRadius: CGFloat = 14
    private let bubbleMaxWidth: CGFloat = 320
    private let bubbleGap: CGFloat = 14

    var body: some View {
        ZStack {
            dimLayer
                .ignoresSafeArea()

            bubble
        }
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .transition(.opacity)
    }

    // MARK: - Dim + spotlight

    private var dimLayer: some View {
        Canvas { context, size in
            let full = CGRect(origin: .zero, size: size)
            context.fill(Path(full), with: .color(.black.opacity(0.72)))

            if let cutout = spotlightRect {
                let path = Path(roundedRect: cutout, cornerRadius: spotlightCornerRadius)
                context.blendMode = .destinationOut
                context.fill(path, with: .color(.black))
            }
        }
        .compositingGroup()
        .allowsHitTesting(false)
        .overlay {
            // A subtle ring around the spotlight makes it pop even when the
            // underlying UI is already dark.
            if let cutout = spotlightRect {
                GeometryReader { _ in
                    RoundedRectangle(cornerRadius: spotlightCornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.65), lineWidth: 2)
                        .frame(width: cutout.width, height: cutout.height)
                        .position(x: cutout.midX, y: cutout.midY)
                }
                .allowsHitTesting(false)
            }
        }
    }

    /// Frame of the anchor element, padded out a little for breathing room.
    /// Nil if the mark has no anchor or its frame hasn't been measured yet.
    private var spotlightRect: CGRect? {
        guard let anchorID = mark.anchorID,
              let frame = anchors[anchorID],
              frame != .zero
        else { return nil }
        return frame.insetBy(dx: -spotlightPadding, dy: -spotlightPadding)
    }

    // MARK: - Bubble

    private var bubble: some View {
        let placement = bubblePlacement()

        return VStack(alignment: .leading, spacing: 6) {
            Text(mark.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Text(mark.body)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.85))
            HStack {
                Spacer()
                Text("Tap to dismiss")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: bubbleMaxWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .overlay(alignment: placement.arrowAlignment) {
            arrow(direction: placement.arrowDirection)
                .offset(placement.arrowOffset)
        }
        .shadow(color: .black.opacity(0.45), radius: 18, y: 6)
        .position(placement.center)
    }

    /// Where the bubble lands, and where its arrow points.
    private func bubblePlacement() -> BubblePlacement {
        let estimatedSize = CGSize(width: min(bubbleMaxWidth, containerSize.width - 32), height: 96)
        let safeInset: CGFloat = 24

        guard let anchorFrame = spotlightRect else {
            // No anchor: center the bubble.
            return BubblePlacement(
                center: CGPoint(x: containerSize.width / 2, y: containerSize.height / 2),
                arrowDirection: .none,
                arrowAlignment: .center,
                arrowOffset: .zero
            )
        }

        let belowY = anchorFrame.maxY + bubbleGap + estimatedSize.height / 2
        let aboveY = anchorFrame.minY - bubbleGap - estimatedSize.height / 2
        let rightX = anchorFrame.maxX + bubbleGap + estimatedSize.width / 2
        let leftX = anchorFrame.minX - bubbleGap - estimatedSize.width / 2

        // Prefer right side first (most marks live on left of screen),
        // then below, then above, then left.
        if rightX + estimatedSize.width / 2 < containerSize.width - safeInset {
            let y = clamp(anchorFrame.midY, min: estimatedSize.height / 2 + safeInset, max: containerSize.height - estimatedSize.height / 2 - safeInset)
            return BubblePlacement(
                center: CGPoint(x: rightX, y: y),
                arrowDirection: .left,
                arrowAlignment: .leading,
                arrowOffset: CGSize(width: -7, height: 0)
            )
        }
        if leftX - estimatedSize.width / 2 > safeInset {
            let y = clamp(anchorFrame.midY, min: estimatedSize.height / 2 + safeInset, max: containerSize.height - estimatedSize.height / 2 - safeInset)
            return BubblePlacement(
                center: CGPoint(x: leftX, y: y),
                arrowDirection: .right,
                arrowAlignment: .trailing,
                arrowOffset: CGSize(width: 7, height: 0)
            )
        }
        if belowY + estimatedSize.height / 2 < containerSize.height - safeInset {
            let x = clamp(anchorFrame.midX, min: estimatedSize.width / 2 + safeInset, max: containerSize.width - estimatedSize.width / 2 - safeInset)
            return BubblePlacement(
                center: CGPoint(x: x, y: belowY),
                arrowDirection: .up,
                arrowAlignment: .top,
                arrowOffset: CGSize(width: 0, height: -7)
            )
        }
        let x = clamp(anchorFrame.midX, min: estimatedSize.width / 2 + safeInset, max: containerSize.width - estimatedSize.width / 2 - safeInset)
        return BubblePlacement(
            center: CGPoint(x: x, y: aboveY),
            arrowDirection: .down,
            arrowAlignment: .bottom,
            arrowOffset: CGSize(width: 0, height: 7)
        )
    }

    private func clamp(_ v: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
        Swift.max(lo, Swift.min(hi, v))
    }

    @ViewBuilder
    private func arrow(direction: ArrowDirection) -> some View {
        switch direction {
        case .none: EmptyView()
        case .up, .down, .left, .right:
            Triangle(direction: direction)
                .fill(Color.black.opacity(0.92))
                .overlay(
                    Triangle(direction: direction)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                )
                .frame(width: 14, height: 14)
        }
    }
}

private struct BubblePlacement {
    let center: CGPoint
    let arrowDirection: ArrowDirection
    let arrowAlignment: Alignment
    let arrowOffset: CGSize
}

enum ArrowDirection { case up, down, left, right, none }

private struct Triangle: Shape {
    let direction: ArrowDirection
    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch direction {
        case .up:
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        case .down:
            p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        case .left:
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        case .right:
            p.move(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        case .none:
            break
        }
        p.closeSubpath()
        return p
    }
}
