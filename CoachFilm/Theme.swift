import SwiftUI

/// Design tokens from the videNoTE handoff spec.
enum Theme {
    enum Palette {
        static let paper       = Color(red: 0.957, green: 0.941, blue: 0.890)
        static let screenBG    = Color(red: 0.047, green: 0.047, blue: 0.055)
        static let screenEdge  = Color(red: 0.102, green: 0.102, blue: 0.110)
        static let accent      = Color(red: 0.984, green: 0.749, blue: 0.141)
        static let accent2     = Color(red: 0.937, green: 0.420, blue: 0.369)
        static let railBG      = Color.black.opacity(0.55)
        static let railBorder  = Color.white.opacity(0.08)
        static let txt         = Color(red: 0.953, green: 0.937, blue: 0.886)
        static let txtDim      = Color.white.opacity(0.55)

        /// Ink color palette (8 swatches).
        static let ink: [UIColor] = [
            UIColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1),
            UIColor(red: 0.937, green: 0.420, blue: 0.369, alpha: 1),
            UIColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 1),
            UIColor(red: 0.376, green: 0.647, blue: 0.980, alpha: 1),
            UIColor(red: 0.655, green: 0.545, blue: 0.980, alpha: 1),
            UIColor(red: 0.957, green: 0.447, blue: 0.714, alpha: 1),
            UIColor(red: 0.953, green: 0.937, blue: 0.886, alpha: 1),
            UIColor(red: 0.102, green: 0.102, blue: 0.102, alpha: 1)
        ]
    }

    enum Metrics {
        static let railWidth: CGFloat       = 64
        static let tileSize: CGFloat        = 44
        static let tileRadius: CGFloat      = 11
        static let videoRadius: CGFloat     = 14
        static let pillRadius: CGFloat      = 14
        static let standardPad: CGFloat     = 16
        static let tightGap: CGFloat        = 6
        static let standardGap: CGFloat     = 8
        static let transportGap: CGFloat    = 12
    }
}

extension View {
    /// Glass surface used by rails, pills, and flyouts.
    func glassSurface(cornerRadius: CGFloat) -> some View {
        background(Theme.Palette.railBG, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Theme.Palette.railBorder, lineWidth: 1)
            )
    }
}
