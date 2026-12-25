import XCTest
@testable import KeyhopCore

final class GeometryTests: XCTestCase {
    private func box(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 40, height: 12) }

    func testPathPicksEverythingBetweenThePicks() {
        let boxes = [box(0, 0), box(0, 20), box(0, 40), box(100, 20), box(0, 60)]
        XCTAssertEqual(boxesAlong([boxes[0], boxes[2]], in: boxes), [boxes[0], boxes[1], boxes[2]])
        XCTAssertEqual(boxesAlong([boxes[0]], in: boxes), [boxes[0]])
        XCTAssertEqual(boxesAlong([], in: boxes), [])
        // A panel around the items is not itself an item on the path.
        let panel = CGRect(x: -5, y: -5, width: 60, height: 90)
        XCTAssertFalse(boxesAlong([boxes[0], boxes[2]], in: boxes + [panel]).contains(panel))
    }

    func testTextSelectionCoversBothWordsInEitherDirection() {
        let first = box(0, 0), sameLine = box(100, 1), nextLine = box(-50, 20)
        for (from, to, start, end) in [(first, sameLine, first.minX, sameLine.maxX), (sameLine, first, sameLine.maxX, first.minX),
                                       (first, nextLine, first.minX, nextLine.maxX), (nextLine, first, nextLine.maxX, first.minX)] {
            let ends = textSelection(from: from, to: to)
            XCTAssertEqual(ends.start, CGPoint(x: start, y: from.midY))
            XCTAssertEqual(ends.end, CGPoint(x: end, y: to.midY))
        }
    }

    func testNextWindowFollowsDirection() {
        let current = CGRect(x: 500, y: 500, width: 200, height: 200)
        let left = current.offsetBy(dx: -400, dy: 30), farLeft = current.offsetBy(dx: -450, dy: 0)
        let below = current.offsetBy(dx: 20, dy: 300)
        let windows = [current, farLeft, left, below]
        XCTAssertEqual(nextWindow(from: current, toward: CGVector(dx: -1, dy: 0), in: windows), 1)
        XCTAssertEqual(nextWindow(from: current, toward: CGVector(dx: 0, dy: 1), in: windows), 3)
        XCTAssertNil(nextWindow(from: current, toward: CGVector(dx: 0, dy: -1), in: windows))
    }

    func testScrollStepsAddUpAndEaseInAndOut() {
        for total in [263, -263, 5, 0] {
            let steps = scrollSteps(total: total, count: 40)
            XCTAssertEqual(steps.count, 40)
            XCTAssertEqual(steps.reduce(0, +), total)
            XCTAssertTrue(steps.allSatisfy { $0 * total >= 0 }, "never goes backwards")
        }
        let steps = scrollSteps(total: 600, count: 40)
        XCTAssertGreaterThan(steps[20], steps[1] * 3)
        XCTAssertGreaterThan(steps[20], steps[38] * 3)
    }

    func testTargetPointStaysInsideTheBox() {
        let b = CGRect(x: 10, y: 10, width: 100, height: 20)
        XCTAssertEqual(targetPoint(in: b, at: CGPoint(x: 0.5, y: 0.5)), CGPoint(x: 60, y: 20))
        XCTAssertEqual(targetPoint(in: b, at: CGPoint(x: 0.3, y: 0.5)), CGPoint(x: 40, y: 20))
        // Detected boxes are up to 2 points wider than the item, so edges must land further in than that.
        XCTAssertEqual(targetPoint(in: b, at: CGPoint(x: 1, y: 0)), CGPoint(x: 107, y: 13))
        for x in [0.0, 1.0] { XCTAssertTrue(b.contains(targetPoint(in: b, at: CGPoint(x: x, y: x)))) }
    }
}
