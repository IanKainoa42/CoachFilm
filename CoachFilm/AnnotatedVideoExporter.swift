import AVFoundation
import CoreImage
import UIKit
import PencilKit

enum AnnotatedExportError: Error {
    case noVideoTrack
    case exportFailed(Error?)
    case exportCancelled
    case resourceLimitExceeded(String)
    case unsupportedAsset

    var localizedDescription: String {
        switch self {
        case .noVideoTrack:      return "Video has no video track."
        case .exportFailed(let e): return "Export failed: \(e?.localizedDescription ?? "unknown")"
        case .exportCancelled:    return "Export cancelled."
        case .resourceLimitExceeded(let reason): return reason
        case .unsupportedAsset:   return "This video format isn't supported for annotated export."
        }
    }
}

struct AnnotatedExportLimits {
    static let production = AnnotatedExportLimits()

    var maxRenderPixels: CGFloat = 3840 * 2160
    var maxDurationSeconds: Double = 30 * 60
    var maxAnnotationCount: Int = 500
    var maxFrameRate: Int32 = 60
}

enum AnnotatedExportBudget {
    static func validate(
        renderSize: CGSize,
        durationSeconds: Double,
        annotationCount: Int,
        limits: AnnotatedExportLimits
    ) throws {
        guard renderSize.width.isFinite, renderSize.height.isFinite,
              renderSize.width > 0, renderSize.height > 0 else {
            throw AnnotatedExportError.unsupportedAsset
        }

        let pixels = renderSize.width * renderSize.height
        if pixels > limits.maxRenderPixels {
            throw AnnotatedExportError.resourceLimitExceeded(
                "This video is too large to export with annotations. Export supports up to 4K video."
            )
        }

        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw AnnotatedExportError.unsupportedAsset
        }

        if durationSeconds > limits.maxDurationSeconds {
            throw AnnotatedExportError.resourceLimitExceeded(
                "This clip is too long to export with annotations. Export supports clips up to 30 minutes."
            )
        }

        if annotationCount > limits.maxAnnotationCount {
            throw AnnotatedExportError.resourceLimitExceeded(
                "This clip has too many annotations to export at once."
            )
        }
    }

    static func outputFrameRate(
        from nominalFrameRate: Float,
        limits: AnnotatedExportLimits
    ) -> Int32 {
        let raw = nominalFrameRate.isFinite && nominalFrameRate > 0
            ? Double(nominalFrameRate)
            : 30
        let bounded = min(max(raw, 24), Double(limits.maxFrameRate))
        return Int32(bounded.rounded())
    }
}

/// Re-encodes a video with annotation overlays burned into each frame at
/// their stored timestamps. Audio is passed through. Output is H.264 MP4
/// at the source's native (post-transform) resolution.
///
/// Uses a custom `AVVideoCompositing` to draw annotations per frame via
/// Core Image. The previous implementation used
/// `AVVideoCompositionCoreAnimationTool`, which on the iOS 26.4 simulator
/// crashed inside `IOSurfaceCreate` / `_xpc_api_misuse` during the offline
/// composite. Bisect (2026-05-11) confirmed the animation tool was the
/// trigger — composition + layerInstruction alone exported fine.
@MainActor
final class AnnotatedVideoExporter {

    /// Tracks export progress on the main actor.
    final class Progress: ObservableObject {
        @Published var fraction: Double = 0
        @Published var stage: String = "Preparing…"
    }

    private var exportSession: AVAssetExportSession?
    private var pollTask: Task<Void, Never>?

    func cancel() {
        exportSession?.cancelExport()
        pollTask?.cancel()
    }

    /// - Parameters:
    ///   - sourceURL: original video URL.
    ///   - annotations: time-ranged annotation list.
    ///   - canvasSize: the on-screen canvas size at draw time (used to map
    ///     coords from canvas space to video pixel space).
    /// - Returns: a temporary file URL containing the encoded MP4.
    func export(
        sourceURL: URL,
        annotations: [Annotation],
        canvasSize: CGSize,
        progress: Progress,
        limits: AnnotatedExportLimits = .production
    ) async throws -> URL {
        progress.stage = "Loading video…"
        progress.fraction = 0

        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw AnnotatedExportError.noVideoTrack
        }

        let naturalSize    = try await videoTrack.load(.naturalSize)
        let preferredXform = try await videoTrack.load(.preferredTransform)
        let durationCM     = try await asset.load(.duration)
        let frameRate      = try await videoTrack.load(.nominalFrameRate)
        let totalDuration  = CMTimeGetSeconds(durationCM)

        let renderSize = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredXform)
            .standardized
            .size
        try AnnotatedExportBudget.validate(
            renderSize: renderSize,
            durationSeconds: totalDuration,
            annotationCount: annotations.count,
            limits: limits
        )

        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw AnnotatedExportError.unsupportedAsset }

        try compVideoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: durationCM),
            of: videoTrack, at: .zero
        )
        // Intentionally NOT setting compVideoTrack.preferredTransform — the
        // custom compositor applies `instruction.preferredTransform` to the
        // source CIImage itself. Setting it here causes a double-apply
        // (90° + 90° = 180° rotation) on portrait-shot clips.

        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compAudioTrack = composition.addMutableTrack(
               withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compAudioTrack.insertTimeRange(
                CMTimeRange(start: .zero, duration: durationCM),
                of: audioTrack, at: .zero
            )
        }

        progress.stage = "Rendering annotations…"

        let videoDisplayRect = Self.aspectFitRect(
            innerSize: renderSize,
            outerSize: canvasSize
        )

        var entries: [AnnotationCompositionInstruction.Entry] = []
        for annotation in annotations {
            guard let image = Self.renderAnnotationImage(
                annotation,
                canvasSize: canvasSize,
                videoSize: renderSize,
                videoDisplayRect: videoDisplayRect
            ) else { continue }

            let rawStart = max(0, annotation.startTime)
            let rawEnd   = min(totalDuration, annotation.endTime)
            guard rawEnd > rawStart else { continue }

            guard let ci = CIImage(image: image) else { continue }
            entries.append(.init(start: rawStart, end: rawEnd, image: ci))
        }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(
            value: 1,
            timescale: CMTimeScale(
                AnnotatedExportBudget.outputFrameRate(
                    from: frameRate,
                    limits: limits
                )
            )
        )
        videoComposition.customVideoCompositorClass = AnnotationCompositor.self

        let instruction = AnnotationCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: durationCM)
        instruction.setSourceTrackIDs([NSNumber(value: compVideoTrack.trackID)])
        instruction.entries = entries
        instruction.preferredTransform = preferredXform
        instruction.renderSize = renderSize
        videoComposition.instructions = [instruction]

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Vid-E-Note-Annotated-\(UUID().uuidString.prefix(8)).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let session = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else { throw AnnotatedExportError.unsupportedAsset }

        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true

        self.exportSession = session

        progress.stage = "Encoding…"

        pollTask = Task { [weak self, weak session, weak progress] in
            while let session, let progress, !Task.isCancelled {
                progress.fraction = Double(session.progress)
                if session.status == .completed || session.status == .failed || session.status == .cancelled {
                    break
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
            _ = self
        }

        await session.export()
        pollTask?.cancel()

        switch session.status {
        case .completed:
            progress.fraction = 1.0
            progress.stage = "Done"
            return outputURL
        case .cancelled:
            throw AnnotatedExportError.exportCancelled
        case .failed:
            throw AnnotatedExportError.exportFailed(session.error)
        default:
            throw AnnotatedExportError.exportFailed(session.error)
        }
    }

    // MARK: - Rendering helpers

    static func aspectFitRect(innerSize: CGSize, outerSize: CGSize) -> CGRect {
        guard innerSize.width > 0, innerSize.height > 0,
              outerSize.width > 0, outerSize.height > 0 else {
            return CGRect(origin: .zero, size: outerSize)
        }
        let innerAspect = innerSize.width / innerSize.height
        let outerAspect = outerSize.width / outerSize.height
        if innerAspect > outerAspect {
            let h = outerSize.width / innerAspect
            return CGRect(x: 0, y: (outerSize.height - h) / 2,
                          width: outerSize.width, height: h)
        } else {
            let w = outerSize.height * innerAspect
            return CGRect(x: (outerSize.width - w) / 2, y: 0,
                          width: w, height: outerSize.height)
        }
    }

    /// Rasterizes one annotation onto a canvas the size of the video,
    /// remapping its strokes/shapes from canvas-space into video-space.
    /// Top-left origin output (UIImage native) — the compositor uses
    /// `CIImage(image:)` which preserves orientation and composites
    /// correctly over the video CIImage.
    static func renderAnnotationImage(
        _ annotation: Annotation,
        canvasSize: CGSize,
        videoSize: CGSize,
        videoDisplayRect: CGRect
    ) -> UIImage? {
        guard videoDisplayRect.width > 0, videoDisplayRect.height > 0 else { return nil }

        let renderer = UIGraphicsImageRenderer(
            size: videoSize,
            format: {
                let f = UIGraphicsImageRendererFormat()
                f.scale = 1
                f.opaque = false
                return f
            }()
        )

        return renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext

            let scaleX = videoSize.width  / videoDisplayRect.width
            let scaleY = videoSize.height / videoDisplayRect.height
            ctx.scaleBy(x: scaleX, y: scaleY)
            ctx.translateBy(x: -videoDisplayRect.minX, y: -videoDisplayRect.minY)

            let canvasRect = CGRect(origin: .zero, size: canvasSize)
            let drawingImage = annotation.drawing.image(from: canvasRect, scale: 1)
            drawingImage.draw(in: canvasRect)

            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for shape in annotation.shapes {
                Self.drawShape(shape, canvasSize: canvasSize, in: ctx)
            }
        }
    }

    static func drawShape(_ shape: ShapeAnnotation, canvasSize: CGSize, in ctx: CGContext) {
        let kind = ShapeAnnotation.denormalizeKind(shape.kind, in: canvasSize)
        ctx.saveGState()
        ctx.setStrokeColor(shape.color.cgColor)
        ctx.setLineWidth(shape.lineWidth)
        switch kind {
        case .line(let s, let e):
            ctx.move(to: s); ctx.addLine(to: e); ctx.strokePath()
        case .rectangle(let r):
            ctx.stroke(r)
        case .ellipse(let r):
            ctx.strokeEllipse(in: r)
        case .angle(let rayA, let vertex, let rayB):
            ctx.move(to: rayA); ctx.addLine(to: vertex); ctx.addLine(to: rayB); ctx.strokePath()
        }
        ctx.restoreGState()
    }
}

// MARK: - Custom compositor

/// Carries pre-rasterized annotation entries from the exporter to the
/// custom compositor. Replaces the CALayer/CAKeyframeAnimation hierarchy
/// used by `AVVideoCompositionCoreAnimationTool`.
final class AnnotationCompositionInstruction: AVMutableVideoCompositionInstruction {
    struct Entry {
        let start: TimeInterval
        let end: TimeInterval
        let image: CIImage
        func contains(_ t: TimeInterval) -> Bool { t >= start && t <= end }
    }
    var entries: [Entry] = []
    var preferredTransform: CGAffineTransform = .identity
    var renderSize: CGSize = .zero

    private var _requiredSourceTrackIDs: [NSValue] = []
    private var _passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    override var requiredSourceTrackIDs: [NSValue] { _requiredSourceTrackIDs }
    override var passthroughTrackID: CMPersistentTrackID { _passthroughTrackID }

    func setSourceTrackIDs(_ ids: [NSNumber]) {
        _requiredSourceTrackIDs = ids
    }
}

/// Custom video compositor: for each frame, applies the preferred transform
/// to the source pixel buffer, composites any annotations active at that
/// time on top via Core Image, and writes the result to the destination
/// render pixel buffer.
final class AnnotationCompositor: NSObject, AVVideoCompositing {

    private static let ciContext: CIContext = {
        CIContext(options: [
            .cacheIntermediates: false,
            .useSoftwareRenderer: false
        ])
    }()

    var sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]

    private let renderQueue = DispatchQueue(label: "com.ianrichardson.coachfilm.annotation-compositor")
    private var renderContext: AVVideoCompositionRenderContext?

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {
        renderQueue.sync { renderContext = newRenderContext }
    }

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        renderQueue.async { [weak self] in
            autoreleasepool {
                guard let self else { return }
                do {
                    let buffer = try self.composite(request: request)
                    request.finish(withComposedVideoFrame: buffer)
                } catch {
                    request.finish(with: error)
                }
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {}

    private func composite(
        request: AVAsynchronousVideoCompositionRequest
    ) throws -> CVPixelBuffer {
        guard let instruction = request.videoCompositionInstruction as? AnnotationCompositionInstruction else {
            throw CompositorError.instructionMissing
        }
        guard let trackID = request.sourceTrackIDs.first?.int32Value,
              let sourceBuf = request.sourceFrame(byTrackID: trackID) else {
            throw CompositorError.noSourceFrame
        }
        guard let destBuf = renderContext?.newPixelBuffer() else {
            throw CompositorError.noDestinationBuffer
        }

        let timeSec = CMTimeGetSeconds(request.compositionTime)

        // Source frame, oriented for display.
        // preferredTransform is authored in y-down (UIKit/AVFoundation) space;
        // applying it directly to a CIImage (y-up) leaves the result 180° off
        // from what AVPlayer shows. Convert to the matching EXIF orientation
        // and let Core Image handle the coordinate-space flip correctly.
        var source = CIImage(cvPixelBuffer: sourceBuf)
        let orientation = Self.imageOrientation(from: instruction.preferredTransform)
        if orientation != .up {
            source = source.oriented(orientation)
        }
        let extent = source.extent
        if extent.origin.x != 0 || extent.origin.y != 0 {
            source = source.transformed(
                by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y)
            )
        }

        var output = source
        for entry in instruction.entries where entry.contains(timeSec) {
            output = entry.image.composited(over: output)
        }

        let renderRect = CGRect(origin: .zero, size: instruction.renderSize)
        Self.ciContext.render(
            output,
            to: destBuf,
            bounds: renderRect,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return destBuf
    }

    enum CompositorError: Error {
        case instructionMissing
        case noSourceFrame
        case noDestinationBuffer
    }

    /// AVFoundation `preferredTransform` is authored in y-down display space.
    /// Map the four canonical phone-camera rotations to their EXIF/CGImage
    /// orientations so `CIImage.oriented(_:)` produces the same result
    /// AVPlayer shows. Falls back to `.up` for unrecognized matrices.
    static func imageOrientation(from t: CGAffineTransform) -> CGImagePropertyOrientation {
        let (a, b, c, d) = (t.a, t.b, t.c, t.d)
        if a ==  0, b ==  1, c == -1, d ==  0 { return .right } // portrait (home button bottom)
        if a ==  0, b == -1, c ==  1, d ==  0 { return .left }  // portrait upside-down
        if a == -1, b ==  0, c ==  0, d == -1 { return .down }  // landscape, rotated 180°
        return .up                                              // identity / landscape natural
    }
}
