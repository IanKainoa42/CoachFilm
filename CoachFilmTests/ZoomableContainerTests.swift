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

final class FilmRoomSafetyPolicyTests: XCTestCase {
    func testExistingMarksRequireConfirmationBeforeDiscard() {
        XCTAssertTrue(FilmRoomSafetyPolicy.requiresDiscardConfirmation(annotationCount: 1))
        XCTAssertTrue(FilmRoomSafetyPolicy.requiresDiscardConfirmation(annotationCount: 12))
    }

    func testEmptySessionCanBeReplacedWithoutConfirmation() {
        XCTAssertFalse(FilmRoomSafetyPolicy.requiresDiscardConfirmation(annotationCount: 0))
    }
}

final class PortraitToolDockLayoutPolicyTests: XCTestCase {
    func testPhoneDockUsesTwoRowsAndMaintainsMinimumTapWidth() {
        XCTAssertEqual(PortraitToolDockLayoutPolicy.columnCount(isPhone: true), 5)
        XCTAssertEqual(PortraitToolDockLayoutPolicy.rowCount(itemCount: 9, isPhone: true), 2)
        XCTAssertGreaterThanOrEqual(
            PortraitToolDockLayoutPolicy.tileWidth(
                containerWidth: 320,
                outerHorizontalPadding: 16,
                isPhone: true
            ),
            44
        )
    }

    func testTabletDockRemainsOneRow() {
        XCTAssertEqual(PortraitToolDockLayoutPolicy.columnCount(isPhone: false), 9)
        XCTAssertEqual(PortraitToolDockLayoutPolicy.rowCount(itemCount: 9, isPhone: false), 1)
    }
}

final class VideoImportSecurityTests: XCTestCase {
    func testCopyToTempRejectsFilesOverPolicyLimit() throws {
        let source = try makeTemporaryVideo(bytes: Data(repeating: 0, count: 16))
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }

        XCTAssertThrowsError(
            try VideoImport.copyToTemp(
                source,
                policy: VideoImportPolicy(maxFileBytes: 8, removesPriorImports: false)
            )
        ) { error in
            guard case VideoImportError.fileTooLarge(let actual, let max) = error else {
                return XCTFail("Expected fileTooLarge, got \(error)")
            }
            XCTAssertEqual(actual, 16)
            XCTAssertEqual(max, 8)
        }
    }

    func testCopyToTempCopiesAllowedFileAndPurgesOlderImports() throws {
        let oldImport = VideoImport.tempURL(extension: "mov")
        try Data([1, 2, 3]).write(to: oldImport)
        let source = try makeTemporaryVideo(bytes: Data([4, 5, 6]))
        defer {
            try? FileManager.default.removeItem(at: oldImport)
            try? FileManager.default.removeItem(at: source.deletingLastPathComponent())
        }

        let copied = try VideoImport.copyToTemp(
            source,
            policy: VideoImportPolicy(maxFileBytes: 1024, removesPriorImports: true)
        )
        defer { try? FileManager.default.removeItem(at: copied) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: copied.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldImport.path))
        XCTAssertEqual(try Data(contentsOf: copied), Data([4, 5, 6]))
    }

    private func makeTemporaryVideo(bytes: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VideoImportSecurityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let url = directory.appendingPathComponent("source.mov")
        try bytes.write(to: url)
        return url
    }
}

final class AnnotatedExportBudgetTests: XCTestCase {
    func testRejectsOversizedRenderArea() {
        let limits = AnnotatedExportLimits(
            maxRenderPixels: 100,
            maxDurationSeconds: 60,
            maxAnnotationCount: 3,
            maxFrameRate: 60
        )

        XCTAssertThrowsError(
            try AnnotatedExportBudget.validate(
                renderSize: CGSize(width: 11, height: 10),
                durationSeconds: 10,
                annotationCount: 1,
                limits: limits
            )
        ) { error in
            guard case AnnotatedExportError.resourceLimitExceeded = error else {
                return XCTFail("Expected resourceLimitExceeded, got \(error)")
            }
        }
    }

    func testAllowsVideoWithinExportBudget() throws {
        let limits = AnnotatedExportLimits(
            maxRenderPixels: 100,
            maxDurationSeconds: 60,
            maxAnnotationCount: 3,
            maxFrameRate: 60
        )

        try AnnotatedExportBudget.validate(
            renderSize: CGSize(width: 10, height: 10),
            durationSeconds: 60,
            annotationCount: 3,
            limits: limits
        )
    }

    func testOutputFrameRateIsClamped() {
        let limits = AnnotatedExportLimits(
            maxRenderPixels: 100,
            maxDurationSeconds: 60,
            maxAnnotationCount: 3,
            maxFrameRate: 60
        )

        XCTAssertEqual(
            AnnotatedExportBudget.outputFrameRate(from: 240, limits: limits),
            60
        )
        XCTAssertEqual(
            AnnotatedExportBudget.outputFrameRate(from: 0, limits: limits),
            30
        )
    }
}
