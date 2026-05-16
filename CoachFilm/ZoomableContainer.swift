import SwiftUI
import UIKit

class ZoomProxy: ObservableObject {
    weak var scrollView: UIScrollView?

    func zoomIn() {
        guard let sv = scrollView else { return }
        sv.setZoomScale(min(sv.zoomScale * 1.5, sv.maximumZoomScale), animated: true)
    }

    func zoomOut() {
        guard let sv = scrollView else { return }
        sv.setZoomScale(max(sv.zoomScale / 1.5, sv.minimumZoomScale), animated: true)
    }
}

/// A container that enables pinch-to-zoom and panning for its content
/// using a underlying UIScrollView for smooth, native-feeling interaction.
struct ZoomableContainer<Content: View>: UIViewRepresentable {
    let content: Content
    var onTwoFingerSwipeUp: () -> Void = {}
    var disablePinchZoom: Bool = false
    var proxy: ZoomProxy?

    init(
        onTwoFingerSwipeUp: @escaping () -> Void = {},
        disablePinchZoom: Bool = false,
        proxy: ZoomProxy? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.onTwoFingerSwipeUp = onTwoFingerSwipeUp
        self.disablePinchZoom = disablePinchZoom
        self.proxy = proxy
        self.content = content()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = disablePinchZoom ? 1.0 : 5.0
        scrollView.minimumZoomScale = 1.0
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.backgroundColor = .clear

        let hostedView = context.coordinator.hostingController.view!
        hostedView.backgroundColor = .clear
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hostedView)

        NSLayoutConstraint.activate([
            hostedView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hostedView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            hostedView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            hostedView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        let swipeUp = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerSwipeUp))
        swipeUp.numberOfTouchesRequired = 3
        swipeUp.direction = .up
        swipeUp.requiresExclusiveTouchType = false
        scrollView.panGestureRecognizer.require(toFail: swipeUp)
        scrollView.addGestureRecognizer(swipeUp)

        proxy?.scrollView = scrollView
        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
        context.coordinator.onTwoFingerSwipeUp = onTwoFingerSwipeUp
        proxy?.scrollView = uiView
        uiView.maximumZoomScale = disablePinchZoom ? 1.0 : 5.0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hostingController: UIHostingController(rootView: content), onTwoFingerSwipeUp: onTwoFingerSwipeUp)
    }

    class Coordinator: NSObject, UIScrollViewDelegate {
        var hostingController: UIHostingController<Content>
        var onTwoFingerSwipeUp: () -> Void

        init(hostingController: UIHostingController<Content>, onTwoFingerSwipeUp: @escaping () -> Void) {
            self.hostingController = hostingController
            self.onTwoFingerSwipeUp = onTwoFingerSwipeUp
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            return hostingController.view
        }

        @objc func handleTwoFingerSwipeUp() {
            onTwoFingerSwipeUp()
        }
    }
}
