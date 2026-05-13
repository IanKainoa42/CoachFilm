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

        // Load rail order (migrate: append any IDs missing from the saved array).
        let left: [String]
        if let saved = UserDefaults.standard.array(forKey: "cf.leftRailOrder") as? [String] {
            let missing = Self.defaultLeftOrder.filter { !saved.contains($0) }
            left = saved + missing
        } else {
            left = Self.defaultLeftOrder
        }
        self.leftRailOrder = left

        let right: [String]
        if let saved = UserDefaults.standard.array(forKey: "cf.rightRailOrder") as? [String] {
            let missing = Self.defaultRightOrder.filter { !saved.contains($0) }
            right = saved + missing
        } else {
            right = Self.defaultRightOrder
        }
        self.rightRailOrder = right
    }
}
