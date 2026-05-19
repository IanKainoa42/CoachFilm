import Foundation

enum CoachMark: String, CaseIterable, Identifiable {
    case tray
    case drawToggle
    case customize
    case pencilGestures
    case export

    var id: String { rawValue }

    var anchorID: String? {
        switch self {
        case .tray:            return "anchor.tray"
        case .drawToggle:      return "anchor.drawToggle"
        case .export:          return "anchor.export"
        case .customize:       return nil // shown as a centered card; text is self-explanatory
        case .pencilGestures:  return nil // gestural — no UI element to point at
        }
    }

    var title: String {
        switch self {
        case .tray:            return "Load a video"
        case .drawToggle:      return "Pick a tool"
        case .customize:       return "Make it yours"
        case .pencilGestures:  return "Pencil shortcuts"
        case .export:          return "Save the markup"
        }
    }

    var body: String {
        switch self {
        case .tray:
            return "Tap here to pick from Photos, Files, or use the sample clip."
        case .drawToggle:
            return "Tap a tool to start drawing. Switch tools any time as you mark up."
        case .customize:
            return "Long-press a tool to drag it. Tap the gear icon to hide tools you don't use."
        case .pencilGestures:
            return "Double-tap your Pencil to swap tools. Squeeze for the quick palette."
        case .export:
            return "Use the share button to burn your annotations into a video clip."
        }
    }
}
