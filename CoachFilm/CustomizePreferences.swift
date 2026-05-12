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
    @Published var hiddenTools: Set<String> = [] {
        didSet {
            let array = Array(hiddenTools)
            UserDefaults.standard.set(array, forKey: "cf.hiddenTools")
        }
    }

    @Published var lefty: Bool = false {
        didSet {
            UserDefaults.standard.set(lefty, forKey: "cf.lefty")
        }
    }

    @Published var railSize: RailSize = .normal {
        didSet {
            UserDefaults.standard.set(railSize.rawValue, forKey: "cf.railSize")
        }
    }

    @Published var dimRails: Bool = false {
        didSet {
            UserDefaults.standard.set(dimRails, forKey: "cf.dimRails")
        }
    }

    @Published var strokeSize: CGFloat = 6 {
        didSet {
            UserDefaults.standard.set(Double(strokeSize), forKey: "cf.strokeSize")
        }
    }

    init() {
        // Load hiddenTools
        if let saved = UserDefaults.standard.array(forKey: "cf.hiddenTools") as? [String] {
            self.hiddenTools = Set(saved)
        } else {
            self.hiddenTools = []
        }

        // Load lefty
        self.lefty = UserDefaults.standard.bool(forKey: "cf.lefty")

        // Load railSize
        if let saved = UserDefaults.standard.string(forKey: "cf.railSize"),
           let size = RailSize(rawValue: saved) {
            self.railSize = size
        } else {
            self.railSize = .normal
        }

        // Load dimRails
        self.dimRails = UserDefaults.standard.bool(forKey: "cf.dimRails")

        // Load strokeSize
        let saved = UserDefaults.standard.double(forKey: "cf.strokeSize")
        self.strokeSize = saved > 0 ? CGFloat(saved) : 6.0
    }
}
