import SwiftUI
import UIKit
import XCTest
@testable import Vid_e_Note

final class ZoomableContainerTests: XCTestCase {
    func testShapeDrawingModeKeepsZoomEnabledAndReservesSingleFingerDragForDrawing() {
        let scrollView = UIScrollView()

        ZoomableContainer<EmptyView>.configureZoomBehavior(scrollView, requiresTwoFingerPan: true)

        XCTAssertEqual(scrollView.minimumZoomScale, 1.0)
        XCTAssertEqual(scrollView.maximumZoomScale, 5.0)
        XCTAssertEqual(scrollView.panGestureRecognizer.minimumNumberOfTouches, 2)
    }

    func testRegularModeAllowsOneFingerPanAndZoom() {
        let scrollView = UIScrollView()

        ZoomableContainer<EmptyView>.configureZoomBehavior(scrollView, requiresTwoFingerPan: false)

        XCTAssertEqual(scrollView.minimumZoomScale, 1.0)
        XCTAssertEqual(scrollView.maximumZoomScale, 5.0)
        XCTAssertEqual(scrollView.panGestureRecognizer.minimumNumberOfTouches, 1)
    }
}
