import SwiftUI
import UIKit

struct ShapeCanvasView: UIViewRepresentable {
    var displayShapes: [ShapeAnnotation]
    var activeTool: ShapeTool?
    var color: UIColor
    var onBeganInput: () -> Void = {}
    var onCommit: (ShapeAnnotation) -> Void = { _ in }
    var onCancelInput: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ShapeCanvas {
        let view = ShapeCanvas()
        view.delegate = context.coordinator
        view.color = color
        view.activeTool = activeTool
        view.shapes = displayShapes
        return view
    }

    func updateUIView(_ view: ShapeCanvas, context: Context) {
        context.coordinator.parent = self
        let toolChanged = view.activeTool != activeTool
        // Redraw only when something the canvas draws has changed; this runs on
        // every parent update, including each playback tick.
        let needsRedraw = toolChanged || view.shapes != displayShapes || view.color != color
        view.color = color
        view.activeTool = activeTool
        view.shapes = displayShapes
        if toolChanged { view.discardPending() }
        if needsRedraw { view.setNeedsDisplay() }
    }

    final class Coordinator: ShapeCanvasDelegate {
        var parent: ShapeCanvasView
        init(_ parent: ShapeCanvasView) { self.parent = parent }

        func didBeginInput() {
            parent.onBeganInput()
        }

        func didCommit(_ shape: ShapeAnnotation) {
            parent.onCommit(shape)
        }

        func didCancel() {
            parent.onCancelInput()
        }
    }
}

protocol ShapeCanvasDelegate: AnyObject {
    func didBeginInput()
    func didCommit(_ shape: ShapeAnnotation)
    func didCancel()
}

final class ShapeCanvas: UIView {
    var activeTool: ShapeTool?
    var color: UIColor = .systemYellow
    var shapes: [ShapeAnnotation] = []
    weak var delegate: ShapeCanvasDelegate?

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var pendingAngleLeg: (start: CGPoint, end: CGPoint)?

    private let lineWidth: CGFloat = 4
    private let angleSnapDistance: CGFloat = 44

    private func normalize(_ p: CGPoint) -> CGPoint {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return p }
        return CGPoint(x: p.x / w, y: p.y / h)
    }

    private func normalizeRect(_ r: CGRect) -> CGRect {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return r }
        return CGRect(x: r.minX / w, y: r.minY / h, width: r.width / w, height: r.height / h)
    }

    private func denorm(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * bounds.width, y: p.y * bounds.height)
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Only intercept touches when a shape tool is active. Otherwise pass
        // through so PencilKit / scrubber receive them.
        return activeTool != nil
    }

    func discardPending() {
        dragStart = nil
        dragCurrent = nil
        pendingAngleLeg = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTool != nil, let t = touches.first else { return }
        let p = t.location(in: self)
        dragStart = p
        dragCurrent = p
        delegate?.didBeginInput()
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTool != nil, let t = touches.first else { return }
        dragCurrent = t.location(in: self)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        defer {
            dragStart = nil
            dragCurrent = nil
            setNeedsDisplay()
        }
        guard let tool = activeTool, let start = dragStart else { return }
        let end = touches.first?.location(in: self) ?? dragCurrent ?? start
        guard hypot(end.x - start.x, end.y - start.y) > 4 else { return }

        switch tool {
        case .line:
            commit(.line(start: normalize(start), end: normalize(end)))
        case .rectangle:
            commit(.rectangle(rect: normalizeRect(rectBetween(start, end))))
        case .ellipse:
            commit(.ellipse(rect: normalizeRect(rectBetween(start, end))))
        case .angle:
            commitAngleLeg(start: start, end: end)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        dragStart = nil
        dragCurrent = nil
        setNeedsDisplay()
        delegate?.didCancel()
    }

    private func commit(_ kind: ShapeKind) {
        let shape = ShapeAnnotation(kind: kind, color: color, lineWidth: lineWidth)
        delegate?.didCommit(shape)
    }

    private func rectBetween(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
               width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    /// Two-leg angle measurement.
    /// Leg 1 is held as a pending dashed line. Leg 2 must start (or end)
    /// near one of leg 1's endpoints — that endpoint becomes the vertex.
    /// Otherwise leg 2 replaces leg 1 as the new pending leg.
    private func commitAngleLeg(start: CGPoint, end: CGPoint) {
        if let pending = pendingAngleLeg {
            let candidates: [(vertex: CGPoint, rayA: CGPoint, rayB: CGPoint, dist: CGFloat)] = [
                (pending.start, pending.end, end, distance(pending.start, start)),
                (pending.end,   pending.start, end, distance(pending.end,   start)),
                (pending.start, pending.end, start, distance(pending.start, end)),
                (pending.end,   pending.start, start, distance(pending.end,   end)),
            ]
            if let best = candidates.min(by: { $0.dist < $1.dist }), best.dist < angleSnapDistance {
                commit(.angle(rayA: normalize(best.rayA), vertex: normalize(best.vertex), rayB: normalize(best.rayB)))
                pendingAngleLeg = nil
                return
            }
        }
        pendingAngleLeg = (start, end)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    // MARK: - Rendering

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for shape in shapes {
            let denormed = ShapeAnnotation(id: shape.id,
                                           kind: ShapeAnnotation.denormalizeKind(shape.kind, in: bounds.size),
                                           color: shape.color,
                                           lineWidth: shape.lineWidth)
            drawShape(denormed, in: ctx)
        }

        if let pending = pendingAngleLeg {
            ctx.saveGState()
            ctx.setStrokeColor(color.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineDash(phase: 0, lengths: [10, 8])
            ctx.move(to: pending.start)
            ctx.addLine(to: pending.end)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.restoreGState()
        }

        if let start = dragStart, let current = dragCurrent, let tool = activeTool {
            ctx.saveGState()
            ctx.setStrokeColor(color.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(lineWidth)
            switch tool {
            case .line, .angle:
                ctx.move(to: start); ctx.addLine(to: current); ctx.strokePath()
            case .rectangle:
                ctx.stroke(rectBetween(start, current))
            case .ellipse:
                ctx.strokeEllipse(in: rectBetween(start, current))
            }
            ctx.restoreGState()
        }
    }

    private func drawShape(_ shape: ShapeAnnotation, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(shape.color.cgColor)
        ctx.setLineWidth(shape.lineWidth)
        switch shape.kind {
        case .line(let s, let e):
            ctx.move(to: s); ctx.addLine(to: e); ctx.strokePath()
        case .rectangle(let r):
            ctx.stroke(r)
        case .ellipse(let r):
            ctx.strokeEllipse(in: r)
        case .angle(let rayA, let vertex, let rayB):
            ctx.move(to: rayA); ctx.addLine(to: vertex); ctx.addLine(to: rayB); ctx.strokePath()
            drawAngleAnnotation(rayA: rayA, vertex: vertex, rayB: rayB,
                                color: shape.color, in: ctx)
        }
        ctx.restoreGState()
    }

    private func drawAngleAnnotation(rayA: CGPoint, vertex: CGPoint, rayB: CGPoint,
                                     color: UIColor, in ctx: CGContext) {
        let aA = atan2(rayA.y - vertex.y, rayA.x - vertex.x)
        let aB = atan2(rayB.y - vertex.y, rayB.x - vertex.x)
        var diff = aB - aA
        while diff >  .pi { diff -= 2 * .pi }
        while diff < -.pi { diff += 2 * .pi }
        let absoluteDeg = abs(diff) * 180 / .pi
        let degrees = absoluteDeg > 180 ? 360 - absoluteDeg : absoluteDeg

        // Arc — from the smaller angle to the larger, taking the short way around.
        let radius: CGFloat = 30
        let startAngle = diff >= 0 ? aA : aA + diff
        let endAngle   = startAngle + abs(diff)
        ctx.saveGState()
        ctx.setStrokeColor(color.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(2)
        ctx.addArc(center: vertex, radius: radius,
                   startAngle: startAngle, endAngle: endAngle, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()

        // Label at the bisector.
        let mid = aA + diff / 2
        let labelOffset: CGFloat = radius + 22
        let labelCenter = CGPoint(x: vertex.x + cos(mid) * labelOffset,
                                  y: vertex.y + sin(mid) * labelOffset)
        let text = String(format: "%.1f°", degrees)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: UIColor.white,
        ]
        let attr = NSAttributedString(string: text, attributes: attrs)
        let size = attr.size()
        let bg = CGRect(x: labelCenter.x - size.width/2 - 6,
                        y: labelCenter.y - size.height/2 - 3,
                        width: size.width + 12, height: size.height + 6)
        ctx.saveGState()
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.65).cgColor)
        let path = UIBezierPath(roundedRect: bg, cornerRadius: 6)
        ctx.addPath(path.cgPath); ctx.fillPath()
        ctx.restoreGState()
        attr.draw(at: CGPoint(x: labelCenter.x - size.width/2,
                              y: labelCenter.y - size.height/2))
    }
}
