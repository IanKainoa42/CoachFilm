import PencilKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Reports the first Pencil-typed UITouch it sees, then stops firing. Set
/// `cancelsTouchesInView = false` on the call site so PencilKit still gets
/// the touch. Action fires when `state` transitions to `.recognized`.
final class PencilDetectGestureRecognizer: UIGestureRecognizer {
    private var hasFired = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if !hasFired, touches.contains(where: { $0.type == .pencil }) {
            hasFired = true
            state = .recognized
        } else {
            state = .failed
        }
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

enum DrawingTool: Equatable, Hashable {
    case pen(UIColor)
    case highlighter(UIColor)
    case eraser
    case shape(ShapeTool)

    static var yellowPen: DrawingTool { .pen(.systemYellow) }
    static var cyanHighlighter: DrawingTool { .highlighter(UIColor.cyan.withAlphaComponent(0.7)) }
    static var redPen: DrawingTool { .pen(.systemRed) }

    var isShape: Bool {
        if case .shape = self { return true }
        return false
    }

    var shapeTool: ShapeTool? {
        if case .shape(let s) = self { return s }
        return nil
    }

    var inkColor: UIColor? {
        switch self {
        case .pen(let color): return color
        case .highlighter(let color): return color
        case .eraser, .shape: return nil
        }
    }

    // Preserved for external callers; PencilCanvasView uses pkTool(size:) internally.
    var pkTool: PKTool {
        switch self {
        case .pen(let color):
            return PKInkingTool(.pen, color: color, width: 6)
        case .highlighter(let color):
            // PKInkingTool automatically handles transparency for .marker if the color has alpha
            return PKInkingTool(.marker, color: color.withAlphaComponent(0.5), width: 22)
        case .eraser:
            // Bitmap = per-pixel scrub, not "delete whole stroke".
            return PKEraserTool(.bitmap)
        case .shape:
            return PKInkingTool(.pen, color: .clear, width: 1)
        }
    }

    func pkTool(size: CGFloat) -> PKTool {
        switch self {
        case .pen(let color):
            return PKInkingTool(.pen, color: color, width: size)
        case .highlighter(let color):
            return PKInkingTool(.marker, color: color.withAlphaComponent(0.5), width: size * (22.0 / 6.0))
        case .eraser:
            return PKEraserTool(.bitmap)
        case .shape:
            return PKInkingTool(.pen, color: .clear, width: 1)
        }
    }
}

struct PencilCanvasView: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    var tool: DrawingTool
    var isDrawingEnabled: Bool
    var strokeSize: CGFloat = 6

    var onPencilDoubleTap: () -> Void = {}
    var onPencilSqueeze: () -> Void = {}
    var onTwoFingerTap: () -> Void = {}
    var onTwoFingerSwipeUp: () -> Void = {}

    var onUserBeganDrawing: () -> Void = {}
    var onUserLiftedTool: () -> Void = {}
    var onUserEndedDrawing: (PKDrawing) -> Void = { _ in }

    var onDrawingDidChange: ((PKDrawing) -> Void)?

    /// Fired once when an Apple Pencil touch is first observed. Used by the
    /// onboarding system to surface Pencil-specific tips only on devices that
    /// actually have a Pencil. Non-Pencil sessions never trigger this.
    var onFirstPencilTouch: () -> Void = {}

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = context.coordinator
        canvas.tool = tool.pkTool(size: strokeSize)
        // Pin to .light so PencilKit doesn't auto-invert white↔black strokes
        // against the app's dark UI mode.
        canvas.overrideUserInterfaceStyle = .light
        
        // Disable internal zooming to let the parent ZoomableContainer handle it
        canvas.minimumZoomScale = 1.0
        canvas.maximumZoomScale = 1.0
        
        // Add gesture recognizers for shortcuts
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap))
        doubleTap.numberOfTouchesRequired = 2
        canvas.addGestureRecognizer(doubleTap)

        // Apple Pencil gestures (double-tap + squeeze)
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = context.coordinator
        canvas.addInteraction(pencilInteraction)

        // Passive pencil-touch detector — fails immediately, never claims
        // the touch, but reports the first time a Pencil is used so the
        // Pencil-specific coach mark only appears on Pencil-capable sessions.
        let pencilDetect = PencilDetectGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePencilDetected))
        pencilDetect.cancelsTouchesInView = false
        pencilDetect.delaysTouchesBegan = false
        pencilDetect.delaysTouchesEnded = false
        canvas.addGestureRecognizer(pencilDetect)

        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = tool.pkTool(size: strokeSize)
        uiView.isUserInteractionEnabled = isDrawingEnabled
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        var parent: PencilCanvasView
        private var pendingCommit = false

        init(_ parent: PencilCanvasView) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            parent.onDrawingDidChange?(canvasView.drawing)
            if pendingCommit {
                pendingCommit = false
                parent.onUserEndedDrawing(canvasView.drawing)
            }
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            parent.onUserLiftedTool()   // fires unconditionally on pencil lift
            // PencilKit fires this BEFORE the new stroke is committed to
            // canvas.drawing. Don't read here — set a flag and let the next
            // drawingDidChange (which fires AFTER commit) deliver the drawing.
            pendingCommit = true
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            parent.onUserBeganDrawing()
        }

        @objc func handleTwoFingerTap() {
            parent.onTwoFingerTap()
        }

        @objc func handlePencilDetected() {
            parent.onFirstPencilTouch()
        }

        // MARK: - UIPencilInteractionDelegate

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            parent.onPencilDoubleTap()
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended {
                parent.onPencilSqueeze()
            }
        }
    }
}
