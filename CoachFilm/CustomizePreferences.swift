import Foundation
import SwiftUI

enum RailSize: String, CaseIterable, Sendable {
    case compact
    case normal
    case roomy

    var width: CGFloat {
        switch self {
        case .compact:
            return 54
        case .normal:
            return 64
        case .roomy:
            return 76
        }
    }
}

@MainActor
final class CustomizePreferences: ObservableObject {
    // MARK: — Visibility

    @Published var hiddenTools: Set<String> = [] {
        didSet {
            let array = Array(hiddenTools)
            UserDefaults.standard.set(array, forKey: "cf.hiddenTools")
        }
    }

    // MARK: — Rail ordering (all hideable IDs in user-defined order)

    static let defaultLeftOrder: [String]  = [
        "live", "color", "pen", "highlight", "eraser",
        "shape.line", "shape.rectangle", "shape.ellipse", "shape.angle",
        "clear"
    ]
    // Speed is pinned to bottom; only undo/redo are orderable.
    static let defaultRightOrder: [String] = ["undo", "redo"]

    @Published var leftRailOrder: [String] = defaultLeftOrder {
        didSet { UserDefaults.standard.set(leftRailOrder, forKey: "cf.leftRailOrder") }
    }

    @Published var rightRailOrder: [String] = defaultRightOrder {
        didSet { UserDefaults.standard.set(rightRailOrder, forKey: "cf.rightRailOrder") }
    }

    // MARK: — Appearance / behaviour

    @Published var lefty: Bool = false {
        didSet { UserDefaults.standard.set(lefty, forKey: "cf.lefty") }
    }

    @Published var railSize: RailSize = .normal {
        didSet { UserDefaults.standard.set(railSize.rawValue, forKey: "cf.railSize") }
    }

    @Published var dimRails: Bool = false {
        didSet { UserDefaults.standard.set(dimRails, forKey: "cf.dimRails") }
    }

    @Published var strokeSize: CGFloat = 6 {
        didSet { UserDefaults.standard.set(Double(strokeSize), forKey: "cf.strokeSize") }
    }

    // MARK: — Init

    init() {
        if let saved = UserDefaults.standard.array(forKey: "cf.hiddenTools") as? [String] {
            self.hiddenTools = Set(saved)
        }

        self.lefty = UserDefaults.standard.bool(forKey: "cf.lefty")

        if let raw = UserDefaults.standard.string(forKey: "cf.railSize"),
           let size = RailSize(rawValue: raw) {
            self.railSize = size
        }

        self.dimRails = UserDefaults.standard.bool(forKey: "cf.dimRails")

        let savedStroke = UserDefaults.standard.double(forKey: "cf.strokeSize")
        self.strokeSize = savedStroke > 0 ? CGFloat(savedStroke) : 6.0

        // Load rail order. Rules:
        // 1. Respect whatever the user persisted.
        // 2. No ID may appear in both rails — left rail wins on conflict.
        // 3. Any default ID absent from both rails gets appended to its default rail.
        let savedLeft  = UserDefaults.standard.array(forKey: "cf.leftRailOrder")  as? [String] ?? Self.defaultLeftOrder
        let savedRight = UserDefaults.standard.array(forKey: "cf.rightRailOrder") as? [String] ?? Self.defaultRightOrder

        // Deduplicate within each saved array, then strip right of anything left owns.
        var seen = Set<String>()
        let cleanLeft  = savedLeft.filter  { seen.insert($0).inserted }
        let cleanRight = savedRight.filter { !cleanLeft.contains($0) && seen.insert($0).inserted }

        // Append defaults not yet placed in either rail.
        let placed = Set(cleanLeft + cleanRight)
        let missingLeft  = Self.defaultLeftOrder.filter  { !placed.contains($0) }
        let missingRight = Self.defaultRightOrder.filter { !placed.contains($0) && !Set(cleanLeft + missingLeft).contains($0) }

        self.leftRailOrder  = cleanLeft  + missingLeft
        self.rightRailOrder = cleanRight + missingRight
    }
}
