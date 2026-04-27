import PencilKit
import SwiftUI
import UIKit

enum DrawingTool: Equatable, Hashable {
    case yellowPen
    case cyanHighlighter
    case redPen
    case eraser
    case shape(ShapeTool)

    var isShape: Bool {
        if case .shape = self { return true }
        return false
    }

    var shapeTool: ShapeTool? {
        if case .shape(let s) = self { return s }
        return nil
    }

    /// Color used for shape annotations when this tool is the "current pen".
    /// Eraser & shape variants don't have an ink color of their own — callers
    /// should remember the last pen color separately.
    var inkColor: UIColor? {
        switch self {
        case .yellowPen:        return .systemYellow
        case .cyanHighlighter:  return UIColor.cyan.withAlphaComponent(0.7)
        case .redPen:           return .systemRed
        case .eraser, .shape:   return nil
        }
    }

    var pkTool: PKTool {
        switch self {
        case .yellowPen:
            return PKInkingTool(.pen, color: .systemYellow, width: 6)
        case .cyanHighlighter:
            return PKInkingTool(.marker, color: UIColor.cyan.withAlphaComponent(0.5), width: 22)
        case .redPen:
            return PKInkingTool(.pen, color: .systemRed, width: 6)
        case .eraser:
            return PKEraserTool(.vector)
        case .shape:
            // Inert PKTool — PencilKit input is disabled while a shape tool is active.
            return PKInkingTool(.pen, color: .clear, width: 1)
        }
    }
}

struct PencilCanvasView: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    var tool: DrawingTool
    var isDrawingEnabled: Bool

    var onPencilDoubleTap: () -> Void = {}
    var onPencilSqueeze: () -> Void = {}
    var onTwoFingerTap: () -> Void = {}
    var onTwoFingerSwipeUp: () -> Void = {}
    var onUserBeganDrawing: () -> Void = {}
    var onUserEndedDrawing: (PKDrawing) -> Void = { _ in }
    var onDrawingChanged: (PKDrawing) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = tool.pkTool
        canvas.isUserInteractionEnabled = isDrawingEnabled
        canvas.isMultipleTouchEnabled = true
        canvas.isScrollEnabled = false

        canvas.delegate = context.coordinator

        // Apple Pencil: double-tap (Pencil 2+) and squeeze (Pencil Pro, iPadOS 17.5+).
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = context.coordinator
        canvas.addInteraction(pencilInteraction)

        // Two-finger tap → play/pause. cancelsTouchesInView=false so a 1-finger
        // stroke isn't aborted while this recognizer is just watching.
        let twoFingerTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTwoFingerTap)
        )
        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerTap.numberOfTapsRequired = 1
        twoFingerTap.cancelsTouchesInView = false
        canvas.addGestureRecognizer(twoFingerTap)

        // Two-finger swipe up → clear canvas.
        let twoFingerSwipeUp = UISwipeGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTwoFingerSwipeUp)
        )
        twoFingerSwipeUp.direction = .up
        twoFingerSwipeUp.numberOfTouchesRequired = 2
        twoFingerSwipeUp.cancelsTouchesInView = false
        canvas.addGestureRecognizer(twoFingerSwipeUp)

        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        uiView.tool = tool.pkTool
        uiView.isUserInteractionEnabled = isDrawingEnabled
        uiView.backgroundColor = .clear
        uiView.isOpaque = false
    }

    final class Coordinator: NSObject, UIPencilInteractionDelegate, PKCanvasViewDelegate {
        var parent: PencilCanvasView
        private var pendingCommit = false

        init(_ parent: PencilCanvasView) {
            self.parent = parent
        }

        // MARK: - PKCanvasViewDelegate

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            parent.onUserBeganDrawing()
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            // PencilKit fires this BEFORE the new stroke is committed to
            // canvas.drawing. Don't read here — set a flag and let the next
            // drawingDidChange (which fires AFTER commit) deliver the drawing.
            pendingCommit = true
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            parent.onDrawingChanged(canvasView.drawing)
            if pendingCommit {
                pendingCommit = false
                parent.onUserEndedDrawing(canvasView.drawing)
            }
        }

        // Pencil 2: double-tap.
        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            parent.onPencilDoubleTap()
        }

        // Pencil Pro: tap with extra info (iPadOS 17.5+). Replaces the legacy
        // method when implemented.
        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            parent.onPencilDoubleTap()
        }

        // Pencil Pro: squeeze (iPadOS 17.5+).
        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended {
                parent.onPencilSqueeze()
            }
        }

        @objc func handleTwoFingerTap() {
            parent.onTwoFingerTap()
        }

        @objc func handleTwoFingerSwipeUp() {
            parent.onTwoFingerSwipeUp()
        }
    }
}
