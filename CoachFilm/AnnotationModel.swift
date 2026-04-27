import Foundation
import PencilKit
import SwiftUI

struct Annotation: Identifiable, Equatable {
    let id: UUID
    var startTime: Double
    var endTime: Double
    var drawing: PKDrawing
    var shapes: [ShapeAnnotation]

    var duration: Double { endTime - startTime }

    func contains(_ time: Double) -> Bool {
        time >= startTime && time <= endTime
    }

    var isEmpty: Bool {
        drawing.strokes.isEmpty && shapes.isEmpty
    }

    static func == (lhs: Annotation, rhs: Annotation) -> Bool {
        lhs.id == rhs.id
            && lhs.startTime == rhs.startTime
            && lhs.endTime == rhs.endTime
            && lhs.shapes == rhs.shapes
            && lhs.drawing.dataRepresentation() == rhs.drawing.dataRepresentation()
    }
}

@MainActor
final class AnnotationStore: ObservableObject {
    @Published var annotations: [Annotation] = []

    /// Default on-screen duration for newly created annotations.
    var defaultDuration: Double = 3.0

    /// Most recently created annotation that contains `time`. Reverse iteration
    /// so a new annotation drawn inside an older one's window wins.
    func annotation(at time: Double) -> Annotation? {
        annotations.reversed().first { $0.contains(time) }
    }

    func annotation(id: UUID) -> Annotation? {
        annotations.first { $0.id == id }
    }

    func annotationID(at time: Double) -> UUID? {
        annotation(at: time)?.id
    }

    @discardableResult
    func create(at startTime: Double, maxTime: Double) -> UUID {
        let id = UUID()
        let proposedEnd = startTime + defaultDuration
        let end = max(startTime + 0.1, min(proposedEnd, max(maxTime, startTime + 0.1)))
        annotations.append(
            Annotation(id: id,
                       startTime: max(0, startTime),
                       endTime: end,
                       drawing: PKDrawing(),
                       shapes: [])
        )
        return id
    }

    func updateDrawing(for id: UUID, drawing: PKDrawing) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[idx].drawing = drawing
    }

    func appendShape(for id: UUID, shape: ShapeAnnotation) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[idx].shapes.append(shape)
    }

    func setShapes(for id: UUID, shapes: [ShapeAnnotation]) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[idx].shapes = shapes
    }

    func setRange(for id: UUID, start: Double, end: Double, maxTime: Double) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        let clampedStart = max(0, start)
        let clampedEnd = min(maxTime, end)
        annotations[idx].startTime = clampedStart
        annotations[idx].endTime = max(clampedEnd, clampedStart + 0.1)
    }

    func delete(id: UUID) {
        annotations.removeAll { $0.id == id }
    }

    func deleteIfEmpty(id: UUID) {
        guard let a = annotation(id: id), a.isEmpty else { return }
        delete(id: id)
    }

    func clearAll() {
        annotations = []
    }
}
