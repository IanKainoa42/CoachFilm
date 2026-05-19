import SwiftUI

/// Coordinate-space name shared by every anchored view + the overlay's
/// reader. Frames written into `CoachMarkAnchorsKey` are resolved in this
/// space, so the overlay can position bubbles correctly regardless of where
/// the anchor sits in the view hierarchy.
enum CoachMarkSpace {
    static let coordinateSpace: String = "filmRoom"
}

struct CoachMarkAnchorsKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks this view as an anchor for a coach mark. Reports its frame
    /// (in the named `filmRoom` coordinate space) up the view tree via a
    /// `PreferenceKey`. The overlay reads the dictionary and looks up by id.
    func coachMarkAnchor(_ id: String) -> some View {
        self.background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: CoachMarkAnchorsKey.self,
                    value: [id: geo.frame(in: .named(CoachMarkSpace.coordinateSpace))]
                )
            }
        )
    }
}
