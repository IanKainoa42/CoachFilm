import SwiftUI

struct ExportProgressSheet: View {
    @ObservedObject var progress: AnnotatedVideoExporter.Progress
    var onCancel: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "film")
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(Theme.Palette.accent)

            VStack(spacing: 6) {
                Text("Exporting annotated video")
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.txt)
                Text(progress.stage)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Palette.txtDim)
            }

            ProgressView(value: progress.fraction)
                .tint(Theme.Palette.accent)
                .frame(maxWidth: 360)

            Text("\(Int(progress.fraction * 100))%")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.Palette.txtDim)

            Button(role: .cancel) {
                onCancel()
            } label: {
                Text("Cancel")
                    .font(.body.weight(.medium))
                    .frame(minWidth: 100)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }
            .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Palette.screenBG)
        .interactiveDismissDisabled()
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]
    var onComplete: () -> Void = {}

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onComplete() }

        // iPad: UIActivityViewController crashes with "your application has
        // presented a UIActivityViewController... without providing location"
        // if its popover presentation controller isn't anchored. Configure a
        // fallback anchor that re-binds in updateUIViewController once the
        // host view is in a window.
        if let popover = vc.popoverPresentationController {
            popover.sourceView = vc.view
            popover.sourceRect = CGRect(
                x: vc.view.bounds.midX,
                y: vc.view.bounds.midY,
                width: 1, height: 1
            )
            popover.permittedArrowDirections = []
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        if let popover = uiViewController.popoverPresentationController,
           let host = uiViewController.view {
            popover.sourceView = host
            popover.sourceRect = CGRect(
                x: host.bounds.midX,
                y: host.bounds.midY,
                width: 1, height: 1
            )
            popover.permittedArrowDirections = []
        }
    }
}
