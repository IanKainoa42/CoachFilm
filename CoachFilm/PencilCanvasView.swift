import PencilKit
import SwiftUI

enum DrawingTool {
    case yellowPen
    case cyanHighlighter
    case redPen
    case eraser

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
        }
    }
}

struct PencilCanvasView: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    var tool: DrawingTool
    var isDrawingEnabled: Bool

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = tool.pkTool
        canvas.isUserInteractionEnabled = isDrawingEnabled
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = tool.pkTool
        uiView.isUserInteractionEnabled = isDrawingEnabled
        uiView.backgroundColor = .clear
        uiView.isOpaque = false
    }
}
