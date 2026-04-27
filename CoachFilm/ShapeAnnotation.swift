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
