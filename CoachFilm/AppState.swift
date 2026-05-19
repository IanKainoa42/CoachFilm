import Foundation
import SwiftUI
import PencilKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let player = PlayerViewModel()
    let settings = GestureSettings()
    let annotations = AnnotationStore()
    let prefs = CustomizePreferences()
    let onboarding = OnboardingController()

    @Published var isLiveMode: Bool = false
    @Published var isDrawingEnabled: Bool = true
    @Published var selectedTool: DrawingTool = .yellowPen

    @Published var activeDrawing: PKDrawing = PKDrawing()
    @Published var activeShapes: [ShapeAnnotation] = []

    @Published var canvasOpacity: Double = 1.0
    @Published var shapeOpacity: Double = 1.0

    @Published var isCustomizing: Bool = false

    private init() {}
}
