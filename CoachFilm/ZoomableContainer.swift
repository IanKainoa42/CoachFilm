import SwiftUI
import UIKit

/// A container that enables pinch-to-zoom and panning for its content
/// using a underlying UIScrollView for smooth, native-feeling interaction.
struct ZoomableContainer<Content: View>: UIViewRepresentable {
    let content: Content
    var onTwoFingerSwipeUp: () -> Void = {}

    init(onTwoFingerSwipeUp: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.onTwoFingerSwipeUp = onTwoFingerSwipeUp
        self.content = content()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = 5.0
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

        // Two-finger swipe up lives on the scroll view so it wins over the pan gesture.
        // requiresExclusiveTouchType = false lets it fire even when Pencil is on screen.
        let swipeUp = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerSwipeUp))
        swipeUp.numberOfTouchesRequired = 3
        swipeUp.direction = .up
        swipeUp.requiresExclusiveTouchType = false
        scrollView.panGestureRecognizer.require(toFail: swipeUp)
        scrollView.addGestureRecognizer(swipeUp)

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.hostingController.rootView = content
        context.coordinator.onTwoFingerSwipeUp = onTwoFingerSwipeUp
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
