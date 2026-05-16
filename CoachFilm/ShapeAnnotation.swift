import CoreGraphics
import UIKit

enum ShapeTool: String, CaseIterable, Identifiable, Equatable {
    case line
    case rectangle
    case ellipse
    case angle

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .line:      return "Line"
        case .rectangle: return "Rectangle"
        case .ellipse:   return "Ellipse"
        case .angle:     return "Angle"
        }
    }

    var systemImage: String {
        switch self {
        case .line:      return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse:   return "circle"
        case .angle:     return "angle"
        }
    }
}

enum ShapeKind: Equatable {
    case line(start: CGPoint, end: CGPoint)
    case rectangle(rect: CGRect)
    case ellipse(rect: CGRect)
    case angle(rayA: CGPoint, vertex: CGPoint, rayB: CGPoint)
}

struct ShapeAnnotation: Identifiable, Equatable {
    let id: UUID
    let kind: ShapeKind
    let colorHex: String
    let lineWidth: CGFloat

    init(id: UUID = UUID(), kind: ShapeKind, color: UIColor, lineWidth: CGFloat) {
        self.id = id
        self.kind = kind
        self.colorHex = color.coachHex
        self.lineWidth = lineWidth
    }

    var color: UIColor {
        UIColor(coachHex: colorHex) ?? .systemYellow
    }
}

extension ShapeAnnotation {
    /// Denormalize [0,1] coordinates back to pixel space for a given canvas size.
    static func denormalizeKind(_ kind: ShapeKind, in size: CGSize) -> ShapeKind {
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        func rc(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * size.width, y: r.minY * size.height,
                   width: r.width * size.width, height: r.height * size.height)
        }
        switch kind {
        case .line(let s, let e):          return .line(start: pt(s), end: pt(e))
        case .rectangle(let r):            return .rectangle(rect: rc(r))
        case .ellipse(let r):              return .ellipse(rect: rc(r))
        case .angle(let a, let v, let b):  return .angle(rayA: pt(a), vertex: pt(v), rayB: pt(b))
        }
    }
}

extension UIColor {
    var coachHex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X%02X",
                      Int(round(r * 255)), Int(round(g * 255)),
                      Int(round(b * 255)), Int(round(a * 255)))
    }

    convenience init?(coachHex: String) {
        var s = coachHex
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 8, let v = UInt32(s, radix: 16) else { return nil }
        self.init(
            red:   CGFloat((v >> 24) & 0xFF) / 255,
            green: CGFloat((v >> 16) & 0xFF) / 255,
            blue:  CGFloat((v >>  8) & 0xFF) / 255,
            alpha: CGFloat( v        & 0xFF) / 255
        )
    }
}
