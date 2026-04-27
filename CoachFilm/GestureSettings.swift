import Foundation
import SwiftUI

enum PencilActionType: String, CaseIterable, Identifiable {
    case off
    case toggleEraser
    case lastTool
    case undo
    case clear
    case playPause
    case stepForward
    case stepBackward
    case toggleDrawMode
    case showSettings

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off:             return "Off"
        case .toggleEraser:    return "Toggle Eraser"
        case .lastTool:        return "Switch to Previous Tool"
        case .undo:            return "Undo Last Stroke"
        case .clear:           return "Clear Canvas"
        case .playPause:       return "Play / Pause"
        case .stepForward:     return "Frame Forward"
        case .stepBackward:    return "Frame Backward"
        case .toggleDrawMode:  return "Toggle Drawing Mode"
        case .showSettings:    return "Open Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .off:             return "circle.slash"
        case .toggleEraser:    return "eraser"
        case .lastTool:        return "arrow.uturn.backward"
        case .undo:            return "arrow.counterclockwise"
        case .clear:           return "trash"
        case .playPause:       return "playpause"
        case .stepForward:     return "forward.frame"
        case .stepBackward:    return "backward.frame"
        case .toggleDrawMode:  return "scribble"
        case .showSettings:    return "gear"
        }
    }
}

@MainActor
final class GestureSettings: ObservableObject {
    @Published var doubleTapAction: PencilActionType {
        didSet { UserDefaults.standard.set(doubleTapAction.rawValue, forKey: Keys.doubleTap) }
    }

    @Published var squeezeAction: PencilActionType {
        didSet { UserDefaults.standard.set(squeezeAction.rawValue, forKey: Keys.squeeze) }
    }

    private enum Keys {
        static let doubleTap = "pencil.doubleTap.action"
        static let squeeze   = "pencil.squeeze.action"
    }

    init() {
        let d = UserDefaults.standard
        doubleTapAction = (d.string(forKey: Keys.doubleTap).flatMap(PencilActionType.init(rawValue:))) ?? .toggleEraser
        squeezeAction   = (d.string(forKey: Keys.squeeze).flatMap(PencilActionType.init(rawValue:)))   ?? .toggleDrawMode
    }
}
