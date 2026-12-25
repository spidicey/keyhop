import XCTest
@testable import KeyhopCore

final class DetectTests: XCTestCase {
    func testFindsItemsAtTheirTopLeftPositionAndScale() throws {
        // A 2x image: two dark squares on white, at (20, 10) and (100, 60) points.
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 40, y: 200 - 20 - 32, width: 32, height: 32))
        context.fill(CGRect(x: 200, y: 200 - 120 - 32, width: 32, height: 32))
        let boxes = detectBoxes(in: try XCTUnwrap(context.makeImage()), size: CGSize(width: 200, height: 100))
        XCTAssertEqual(boxes.count, 2)
        for (box, centre) in zip(boxes, [CGPoint(x: 28, y: 18), CGPoint(x: 108, y: 68)]) {
            XCTAssertEqual(box.midX, centre.x, accuracy: 1.5)
            XCTAssertEqual(box.midY, centre.y, accuracy: 1.5)
        }
    }

    func testFindsIconsMadeOfSeparateSmallPartsButNotDividersOrLoneDots() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        context.setFillColor(gray: 0, alpha: 1)
        for y in [70, 75, 80] { context.fill(CGRect(x: 20, y: y, width: 16, height: 2)) } // menu icon
        for x in [100, 106, 112] { context.fill(CGRect(x: x, y: 75, width: 3, height: 3)) } // "more" icon
        context.fill(CGRect(x: 0, y: 40, width: 180, height: 1)) // divider
        context.fill(CGRect(x: 150, y: 20, width: 2, height: 2)) // full stop
        let boxes = detectBoxes(in: try XCTUnwrap(context.makeImage()), size: CGSize(width: 200, height: 100))
        XCTAssertEqual(boxes.count, 2)
        XCTAssertTrue(boxes.contains { abs($0.midX - 28) < 2 })
        XCTAssertTrue(boxes.contains { abs($0.midX - 107.5) < 2 })
    }

    func testIgnoresTheTextCursorButKeepsBracketsAndDotMenus() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 20, y: 60, width: 2, height: 16)) // text cursor on its own
        for y in [60, 66, 72] { context.fill(CGRect(x: 60, y: y, width: 3, height: 3)) } // vertical "more" icon
        context.fill(CGRect(x: 100, y: 61, width: 30, height: 10)) // a word...
        context.fill(CGRect(x: 133, y: 58, width: 3, height: 15)) // ...and its bracket
        let boxes = detectBoxes(in: try XCTUnwrap(context.makeImage()), size: CGSize(width: 200, height: 100))
        XCTAssertFalse(boxes.contains { $0.midX < 40 }, "cursor")
        XCTAssertTrue(boxes.contains { abs($0.midX - 61.5) < 2 }, "dots")
        XCTAssertTrue(boxes.contains { $0.minX > 130 }, "bracket")
    }
}
