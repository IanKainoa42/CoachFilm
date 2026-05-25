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

final class RailLayoutPolicyTests: XCTestCase {
    func testPhoneLandscapeRailCapacityCapsOverflowTools() {
        let tools = ["live", "color", "pen", "highlight", "eraser", "line", "rectangle"]
        let limit = RailLayoutPolicy.toolSlotLimit(containerHeight: 440, reservesBottomItem: false)

        XCTAssertEqual(limit, 6)
        XCTAssertEqual(RailLayoutPolicy.cappedTools(tools, limit: limit), ["live", "color", "pen", "highlight", "eraser", "line"])
        XCTAssertEqual(RailLayoutPolicy.overflowTools(tools, limit: limit), ["rectangle"])
    }

    func testOverflowPromotionSwapsToolIntoLastVisibleSlot() {
        let order = ["live", "color", "pen", "highlight", "eraser", "line", "rectangle"]

        let promoted = RailLayoutPolicy.moveIntoLastVisibleSlot(
            "rectangle",
            in: order,
            hiddenTools: [],
            limit: 6
        )

        XCTAssertEqual(promoted, ["live", "color", "pen", "highlight", "eraser", "rectangle", "line"])
    }
}
