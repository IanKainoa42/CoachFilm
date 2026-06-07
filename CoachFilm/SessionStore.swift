import Combine
import Foundation
import PencilKit

/// Persists the working session (current video + time-locked annotations +
/// playback state) across cold starts. Warm resume already "works" because the
/// process stays alive; this makes an involuntary process kill (memory
/// pressure during a phone call) restore the same way. QA 2026-06-06, Ian's
/// call: "It should be a warm restart."
@MainActor
final class SessionStore {
    static let shared = SessionStore()

    private static let sampleRef = "sample"
    private var currentVideoRef: String?
    private var autosave: AnyCancellable?

    private init() {}

    // MARK: - Locations

    private var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Session", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private var sessionFile: URL { dir.appendingPathComponent("session.json") }

    // MARK: - Video adoption

    /// Move a freshly imported video (sitting in tmp) into the session dir so
    /// it survives tmp purges and cold starts. Replaces any prior session video.
    func adopt(videoAt source: URL) -> URL {
        let name = "video-\(UUID().uuidString).\(source.pathExtension.isEmpty ? "mov" : source.pathExtension)"
        let dest = dir.appendingPathComponent(name)
        removeStoredVideos()
        do {
            try FileManager.default.moveItem(at: source, to: dest)
        } catch {
            // Move can fail across volumes; fall back to copy.
            try? FileManager.default.copyItem(at: source, to: dest)
        }
        currentVideoRef = name
        return FileManager.default.fileExists(atPath: dest.path) ? dest : source
    }

    /// The user switched to the bundled sample clip.
    func setSampleVideo() {
        currentVideoRef = Self.sampleRef
        removeStoredVideos()
    }

    private func removeStoredVideos() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent.hasPrefix("video-") {
            try? fm.removeItem(at: f)
        }
    }

    // MARK: - Save

    /// Debounced autosave whenever committed annotations change. Call once.
    func startAutosave() {
        guard autosave == nil else { return }
        autosave = AppState.shared.annotations.$annotations
            .dropFirst()
            .debounce(for: .seconds(1.0), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.save() }
    }

    func save() {
        let state = AppState.shared
        let ref = currentVideoRef ?? Self.sampleRef

        // Pristine default state (sample clip, nothing drawn): no session to keep.
        if ref == Self.sampleRef && state.annotations.annotations.isEmpty {
            try? FileManager.default.removeItem(at: sessionFile)
            return
        }

        let payload = SessionPayload(
            videoRef: ref,
            currentTime: state.player.currentTime,
            isMuted: state.player.isMuted,
            speed: state.player.speed,
            annotations: state.annotations.annotations.map(AnnotationDTO.init)
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: sessionFile, options: .atomic)
    }

    // MARK: - Restore

    /// Returns true if a session was restored (video loaded, store populated).
    func restore() -> Bool {
        guard let data = try? Data(contentsOf: sessionFile),
              let payload = try? JSONDecoder().decode(SessionPayload.self, from: data)
        else { return false }

        let videoURL: URL
        if payload.videoRef == Self.sampleRef {
            guard let sample = Bundle.main.url(forResource: "sample", withExtension: "mp4") else { return false }
            videoURL = sample
        } else {
            let stored = dir.appendingPathComponent(payload.videoRef)
            guard FileManager.default.fileExists(atPath: stored.path) else { return false }
            videoURL = stored
        }

        let state = AppState.shared
        currentVideoRef = payload.videoRef
        state.annotations.annotations = payload.annotations.compactMap { $0.annotation }
        state.player.isMuted = payload.isMuted
        state.player.speed = payload.speed
        state.player.loadVideo(url: videoURL, restoringTo: payload.currentTime)
        return true
    }
}

// MARK: - Codable payload

private struct SessionPayload: Codable {
    var videoRef: String
    var currentTime: Double
    var isMuted: Bool
    var speed: Float
    var annotations: [AnnotationDTO]
}

private struct AnnotationDTO: Codable {
    var id: UUID
    var startTime: Double
    var endTime: Double
    var drawingData: Data
    var shapes: [ShapeDTO]

    init(_ a: Annotation) {
        id = a.id
        startTime = a.startTime
        endTime = a.endTime
        drawingData = a.drawing.dataRepresentation()
        shapes = a.shapes.map(ShapeDTO.init)
    }

    var annotation: Annotation? {
        guard let drawing = try? PKDrawing(data: drawingData) else { return nil }
        return Annotation(id: id,
                          startTime: startTime,
                          endTime: endTime,
                          drawing: drawing,
                          shapes: shapes.compactMap { $0.shape })
    }
}

private struct ShapeDTO: Codable {
    var id: UUID
    var type: String
    var points: [Double]   // flattened coordinates, meaning depends on type
    var colorHex: String
    var lineWidth: Double

    init(_ s: ShapeAnnotation) {
        id = s.id
        colorHex = s.colorHex
        lineWidth = Double(s.lineWidth)
        switch s.kind {
        case .line(let a, let b):
            type = "line";      points = [a.x, a.y, b.x, b.y].map { Double($0) }
        case .rectangle(let r):
            type = "rectangle"; points = [r.minX, r.minY, r.width, r.height].map { Double($0) }
        case .ellipse(let r):
            type = "ellipse";   points = [r.minX, r.minY, r.width, r.height].map { Double($0) }
        case .angle(let a, let v, let b):
            type = "angle";     points = [a.x, a.y, v.x, v.y, b.x, b.y].map { Double($0) }
        }
    }

    var shape: ShapeAnnotation? {
        let p = points.map { CGFloat($0) }
        let kind: ShapeKind
        switch type {
        case "line" where p.count == 4:
            kind = .line(start: CGPoint(x: p[0], y: p[1]), end: CGPoint(x: p[2], y: p[3]))
        case "rectangle" where p.count == 4:
            kind = .rectangle(rect: CGRect(x: p[0], y: p[1], width: p[2], height: p[3]))
        case "ellipse" where p.count == 4:
            kind = .ellipse(rect: CGRect(x: p[0], y: p[1], width: p[2], height: p[3]))
        case "angle" where p.count == 6:
            kind = .angle(rayA: CGPoint(x: p[0], y: p[1]),
                          vertex: CGPoint(x: p[2], y: p[3]),
                          rayB: CGPoint(x: p[4], y: p[5]))
        default:
            return nil
        }
        guard let color = UIColor(coachHex: colorHex) else { return nil }
        return ShapeAnnotation(id: id, kind: kind, color: color, lineWidth: CGFloat(lineWidth))
    }
}
