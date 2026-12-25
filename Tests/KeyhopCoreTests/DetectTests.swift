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

    /// A grey picture from a function of the position, measured from the top left.
    private func picture(_ w: Int, _ h: Int, _ grey: (Int, Int) -> Int) throws -> CGImage {
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { pixels[y * w + x] = UInt8(min(max(grey(x, y), 0), 255)) } }
        let context = try XCTUnwrap(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        return try XCTUnwrap(context.makeImage())
    }

    /// Something like a photo: soft shading everywhere, with some rougher spots.
    private func photo(_ x: Int, _ y: Int) -> Int {
        let noise = (x &* 7919 &+ y &* 104_729 &+ x &* y &* 31) % 23
        return 120 + Int(50 * sin(Double(x) / 9) * cos(Double(y) / 7)) + noise
    }

    /// Five black strokes, like a short word.
    private func isWord(_ x: Int, _ y: Int, atX left: Int, y top: Int) -> Bool {
        x >= left && x < left + 25 && y >= top && y < top + 10 && ((x - left) % 5 < 2 || y == top)
    }

    func testAPhotoGetsOneLabelAndTextBesideItIsStillFound() throws {
        let image = try picture(400, 300) { x, y in
            if x >= 40, x < 180, y >= 60, y < 200 { return self.photo(x, y) }
            return self.isWord(x, y, atX: 60, y: 220) || self.isWord(x, y, atX: 250, y: 100) ? 20 : 250
        }
        let boxes = mergeBoxes(detectBoxes(in: image, size: CGSize(width: 400, height: 300)))
        let inPhoto = boxes.filter { $0.intersects(CGRect(x: 45, y: 65, width: 130, height: 130)) }
        XCTAssertEqual(inPhoto.count, 1, "\(inPhoto)")
        XCTAssertGreaterThan(inPhoto[0].width, 100)
        XCTAssertEqual(boxes.count, 3, "\(boxes)")
    }

    func testWallpaperGetsNoLabelsButCrispTextOnItDoes() throws {
        let image = try picture(400, 300) { x, y in self.isWord(x, y, atX: 200, y: 150) ? 255 : self.photo(x, y) / 2 }
        let boxes = detectBoxes(in: image, size: CGSize(width: 400, height: 300))
        XCTAssertEqual(boxes.count, 1, "\(boxes)")
        XCTAssertTrue(boxes.allSatisfy { $0.intersects(CGRect(x: 200, y: 150, width: 25, height: 10)) })
    }

    func testRoundedWindowCornersGetNoLabel() throws {
        let window = CGRect(x: 0, y: 0, width: 300, height: 200), radius = 16.0
        let image = try picture(300, 200) { x, y in
            let dx = max(radius - Double(x), Double(x) - (299 - radius), 0), dy = max(radius - Double(y), Double(y) - (199 - radius), 0)
            if dx > 0, dy > 0, hypot(dx, dy) > radius { return 30 } // what is behind the window
            return self.isWord(x, y, atX: 24, y: 12) ? 20 : 250
        }
        XCTAssertGreaterThan(detectBoxes(in: image, size: window.size).count, 1, "the corners would be found")
        let boxes = detectBoxes(in: image, size: window.size, windows: [window])
        XCTAssertEqual(boxes.count, 1, "\(boxes)")
        XCTAssertEqual(boxes[0].midX, 36, accuracy: 4)
    }

    func testABigShapeAcrossAWindowCornerGetsNoLabelUnlessTheCornerIsCovered() throws {
        // A frame around the point where the back window's corner is.
        let image = try picture(500, 400) { x, y in
            let onFrame = (x >= 160 && x < 240 && y >= 120 && y < 180) && !(x >= 163 && x < 237 && y >= 123 && y < 177)
            return onFrame ? 20 : 250
        }
        let size = CGSize(width: 500, height: 400)
        let back = CGRect(x: 0, y: 0, width: 200, height: 150), front = CGRect(x: 100, y: 80, width: 300, height: 200)
        XCTAssertEqual(mergeBoxes(detectBoxes(in: image, size: size, windows: [back])).count, 0)
        XCTAssertEqual(mergeBoxes(detectBoxes(in: image, size: size, windows: [front, back])).count, 1)
    }

    func testAPhotoOutsideEveryWindowIsWallpaper() throws {
        // Soft enough to have no edges of its own, like sky or sand.
        let image = try picture(400, 300) { x, y in
            x >= 40 && x < 180 && y >= 60 && y < 200 ? 120 + (x &* 7919 &+ y &* 104_729 &+ x &* y &* 31) % 23 : 130
        }
        let size = CGSize(width: 400, height: 300)
        func big(_ windows: [CGRect]) -> Int { detectBoxes(in: image, size: size, windows: windows).filter { $0.width > 100 }.count }
        XCTAssertGreaterThan(big([CGRect(x: 0, y: 0, width: 300, height: 300)]), 0)
        XCTAssertEqual(big([CGRect(x: 220, y: 0, width: 150, height: 300)]), 0)
    }

    // MARK: Panels

    private func assertPanels(_ found: [CGRect], _ wanted: [CGRect], line: UInt = #line) {
        XCTAssertEqual(found.count, wanted.count, "\(found)", line: line)
        for (a, b) in zip(found, wanted) {
            for (x, y) in [(a.minX, b.minX), (a.minY, b.minY), (a.maxX, b.maxX), (a.maxY, b.maxY)] {
                XCTAssertEqual(x, y, accuracy: 3, "\(a) is not \(b)", line: line)
            }
        }
    }

    func testAPlainWindowIsOnePanel() throws {
        let size = CGSize(width: 600, height: 400)
        let image = try picture(600, 400) { x, y in
            y % 20 < 10 && (0..<20).contains { self.isWord(x, y, atX: 20 + $0 * 28, y: y / 20 * 20) } ? 20 : 250
        }
        assertPanels(panels(in: image, size: size), [CGRect(origin: .zero, size: size)])
    }

    func testSplitsASidebarFromTheContentAndLeavesOutTheToolbar() throws {
        let image = try picture(700, 500) { x, y in y < 50 ? 230 : x < 200 ? 245 : 255 } // only a slightly different shade
        assertPanels(panels(in: image, size: CGSize(width: 700, height: 500)),
                     [CGRect(x: 0, y: 50, width: 200, height: 450), CGRect(x: 200, y: 50, width: 500, height: 450)])
    }

    func testSplitsThreePanelsWithThinLinesBetweenThem() throws {
        // A sidebar beside an editor above a terminal, all on the same dark colour.
        let image = try picture(800, 600) { x, y in x == 220 || x > 220 && y == 400 ? 60 : self.isWord(x, y, atX: 300, y: 100) ? 230 : 30 }
        assertPanels(panels(in: image, size: CGSize(width: 800, height: 600)),
                     [CGRect(x: 0, y: 0, width: 220, height: 600), CGRect(x: 220, y: 0, width: 580, height: 400),
                      CGRect(x: 220, y: 400, width: 580, height: 200)])
    }

    func testLinesBetweenListRowsDoNotSplitTheList() throws {
        let size = CGSize(width: 500, height: 600)
        let image = try picture(500, 600) { _, y in y % 60 == 59 ? 220 : 255 }
        assertPanels(panels(in: image, size: size), [CGRect(origin: .zero, size: size)])
    }

    func testAPhotoIsNotSplit() throws {
        let size = CGSize(width: 400, height: 400)
        assertPanels(panels(in: try picture(400, 400, photo), size: size), [CGRect(origin: .zero, size: size)])
    }

    func testOnTheWholeScreenOnlyTheVisiblePartOfEachWindowIsSplit() throws {
        let front = CGRect(x: 300, y: 100, width: 400, height: 300), back = CGRect(x: 20, y: 50, width: 600, height: 400)
        let image = try picture(800, 600) { x, y in
            if front.contains(CGPoint(x: x, y: y)) { return 40 }
            return back.contains(CGPoint(x: x, y: y)) ? (x < 220 ? 230 : 255) : 120
        }
        assertPanels(panels(in: image, size: CGSize(width: 800, height: 600), windows: [front, back]),
                     [CGRect(x: 20, y: 50, width: 200, height: 400), front])
        // Its middle is covered, but the left part can still be scrolled.
        assertPanels(panels(in: try picture(800, 600) { _, _ in 200 }, size: CGSize(width: 800, height: 600), windows: [front, back]),
                     [CGRect(x: 20, y: 50, width: 280, height: 400), front])
        assertPanels(panels(in: image, size: CGSize(width: 800, height: 600), windows: [front, front.insetBy(dx: 10, dy: 10)]), [front])
    }

    func testLooksSameIgnoresTheTextCursorButNotScrolling() throws {
        func page(scrolled: Int, cursor: Bool) throws -> CGImage {
            try picture(300, 300) { x, y in
                if cursor, x == 200, y >= 50, y < 66 { return 0 }
                return (0..<8).contains { self.isWord(x, y + scrolled, atX: 30, y: 20 + $0 * $0 * 5) } ? 20 : 250
            }
        }
        let start = try page(scrolled: 0, cursor: false)
        XCTAssertTrue(looksSame(start, try page(scrolled: 0, cursor: true)))
        XCTAssertFalse(looksSame(start, try page(scrolled: 7, cursor: false)))
    }
}
