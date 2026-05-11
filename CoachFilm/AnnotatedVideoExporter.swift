import AVFoundation
import UIKit
import PencilKit

enum AnnotatedExportError: Error {
    case noVideoTrack
    case exportFailed(Error?)
    case exportCancelled
    case unsupportedAsset

    var localizedDescription: String {
        switch self {
        case .noVideoTrack:      return "Video has no video track."
        case .exportFailed(let e): return "Export failed: \(e?.localizedDescription ?? "unknown")"
        case .exportCancelled:    return "Export cancelled."
        case .unsupportedAsset:   return "This video format isn't supported for annotated export."
        }
    }
}

/// Re-encodes a video with annotation overlays burned into each frame at
/// their stored timestamps. Audio is passed through. Output is H.264 MP4
/// at the source's native resolution.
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
        progress: Progress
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

        // Render size — apply the preferred transform to natural size so a
        // portrait-recorded video renders right-side up.
        let renderSize = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredXform)
            .standardized
            .size

        // Composition with video + (optional) audio.
        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw AnnotatedExportError.unsupportedAsset }

        try compVideoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: durationCM),
            of: videoTrack, at: .zero
        )
        compVideoTrack.preferredTransform = preferredXform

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

        // Build the parent CALayer hierarchy used by AVVideoCompositionCoreAnimationTool.
        let parentLayer = CALayer()
        let videoLayer  = CALayer()
        parentLayer.frame = CGRect(origin: .zero, size: renderSize)
        videoLayer.frame  = CGRect(origin: .zero, size: renderSize)
        parentLayer.addSublayer(videoLayer)
        parentLayer.isGeometryFlipped = true   // origin top-left, matches canvas coords

        let videoDisplayRect = Self.aspectFitRect(
            innerSize: renderSize,        // video natural size after transform
            outerSize: canvasSize          // canvas (screen) size
        )

        for annotation in annotations {
            guard let image = Self.renderAnnotationImage(
                annotation,
                canvasSize: canvasSize,
                videoSize: renderSize,
                videoDisplayRect: videoDisplayRect
            ) else { continue }

            let total = max(totalDuration, 0.001)
            let rawStart = max(0, annotation.startTime)
            let rawEnd   = min(totalDuration, annotation.endTime)
            guard rawEnd > rawStart else { continue }

            let layer = CALayer()
            layer.contents = image.cgImage
            layer.contentsGravity = .resizeAspect
            layer.frame = CGRect(origin: .zero, size: renderSize)
            layer.opacity = 0

            // Build values/keyTimes variable-length so adjacent keyTimes
            // can never collapse (the previous 6-keyTime version did
            // when annotation.startTime == 0, and Core Animation
            // silently dropped the whole animation).
            //
            // For .discrete calculationMode, keyTimes.count must equal
            // values.count + 1 — the extra keyTime caps the last value's
            // range. Same-count arrays silently lose the trailing value,
            // which is why annotations were visible-forever in the
            // previous build.
            var values: [Any] = []
            var keyTimes: [NSNumber] = []

            if rawStart > 0 {
                values.append(0.0)
                keyTimes.append(NSNumber(value: 0.0))
            }
            values.append(1.0)
            keyTimes.append(NSNumber(value: rawStart / total))

            if rawEnd < total {
                values.append(0.0)
                keyTimes.append(NSNumber(value: rawEnd / total))
            }

            // Cap the last value with a trailing keyTime at 1.0.
            keyTimes.append(NSNumber(value: 1.0))

            let anim = CAKeyframeAnimation(keyPath: "opacity")
            anim.values = values
            anim.keyTimes = keyTimes
            anim.duration = total
            anim.beginTime = AVCoreAnimationBeginTimeAtZero
            anim.fillMode = .both
            anim.isRemovedOnCompletion = false
            anim.calculationMode = .discrete
            layer.add(anim, forKey: "visibility")

            parentLayer.addSublayer(layer)
        }

        // Video composition.
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(
            value: 1,
            timescale: CMTimeScale(max(frameRate, 24))
        )
        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer, in: parentLayer
        )

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: durationCM)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
        layerInstruction.setTransform(preferredXform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        videoComposition.instructions = [instruction]

        // Output to a fresh temp file.
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoachFilm-Annotated-\(UUID().uuidString.prefix(8)).mp4")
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

        // Poll progress on the main actor while export runs.
        pollTask = Task { [weak self, weak session, weak progress] in
            while let session, let progress, !Task.isCancelled {
                let p = Double(session.progress)
                progress.fraction = p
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

    /// Aspect-fit `innerSize` inside `outerSize`; returns the inner rect in outer coords.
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

            // Map canvas-display-rect → full video size.
            let scaleX = videoSize.width  / videoDisplayRect.width
            let scaleY = videoSize.height / videoDisplayRect.height
            ctx.scaleBy(x: scaleX, y: scaleY)
            ctx.translateBy(x: -videoDisplayRect.minX, y: -videoDisplayRect.minY)

            // PKDrawing renders into the canvas rect.
            let canvasRect = CGRect(origin: .zero, size: canvasSize)
            let drawingImage = annotation.drawing.image(from: canvasRect, scale: 1)
            drawingImage.draw(in: canvasRect)

            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for shape in annotation.shapes {
                Self.drawShape(shape, in: ctx)
            }
        }
    }

    static func drawShape(_ shape: ShapeAnnotation, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(shape.color.cgColor)
        ctx.setLineWidth(shape.lineWidth)
        switch shape.kind {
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
