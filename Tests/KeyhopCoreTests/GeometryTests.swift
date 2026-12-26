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

    func testFreeSpotAvoidsEverythingAndStaysNearAndOnScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600), near = CGPoint(x: 400, y: 540)
        let size = CGSize(width: 200, height: 40)
        let open = freeSpot(for: size, avoiding: [], in: bounds, near: near)
        XCTAssertTrue(open.isFree)
        XCTAssertEqual(open.frame.midX, near.x, accuracy: 8)
        XCTAssertEqual(open.frame.midY, near.y, accuracy: 8)

        // The bottom half is full, so the nearest place is just above it.
        let full = (0..<10).map { CGRect(x: CGFloat($0) * 80, y: 300, width: 70, height: 300) }
        let above = freeSpot(for: size, avoiding: full, in: bounds, near: near)
        XCTAssertTrue(above.isFree)
        XCTAssertFalse(full.contains { $0.intersects(above.frame) })
        XCTAssertTrue(bounds.contains(above.frame))
        XCTAssertGreaterThan(above.frame.maxY, 270)
        XCTAssertEqual(above.frame.size, size)

        // Everything is taken except a gap that is too small: take the least bad place and say so.
        let taken = [CGRect(x: 0, y: 0, width: 800, height: 290), CGRect(x: 0, y: 310, width: 800, height: 290)]
        let worst = freeSpot(for: size, avoiding: taken, in: bounds, near: near)
        XCTAssertFalse(worst.isFree)
        XCTAssertTrue(worst.frame.intersects(CGRect(x: 0, y: 290, width: 800, height: 20)), "uses the gap")
        XCTAssertFalse(freeSpot(for: CGSize(width: 900, height: 40), avoiding: [], in: bounds, near: near).isFree, "too big")
    }

    // A sidebar beside a paragraph:   Inbox    The quick brown fox
    //                                 Sent     jumps over
    //                                          (blank line)
    //                                 Drafts   the lazy dog
    private func w(_ x: CGFloat, _ line: CGFloat, _ width: CGFloat = 40) -> CGRect { CGRect(x: x, y: 20 + line * 18, width: width, height: 11) }
    private var sidebar: [CGRect] { [w(10, 0), w(10, 1), w(10, 3)] }
    private var text: [CGRect] { [w(200, 0), w(245, 0), w(290, 0), w(335, 0), w(200, 1), w(245, 1), w(200, 3), w(245, 3), w(290, 3)] }

    func testNextAndPreviousWordFollowTheTextAndStayInItsColumn() {
        let all = (sidebar + text).reversed() as [CGRect]
        for (a, b) in zip(text, text.dropFirst()) {
            XCTAssertEqual(wordAfter(a, in: all), b)
            XCTAssertEqual(wordBefore(b, in: all), a)
        }
        XCTAssertNil(wordAfter(text.last!, in: all))
        XCTAssertNil(wordBefore(text[0], in: all))
        XCTAssertEqual(wordAfter(sidebar[0], in: all), sidebar[1])
        XCTAssertEqual(wordBelow(text[3], in: all), text[5], "the closest word when the next line is shorter")
        XCTAssertEqual(wordBelow(text[5], in: all), text[7])
        XCTAssertEqual(wordAbove(text[8], in: all), text[5])
        XCTAssertNil(wordAbove(text[1], in: all))
        XCTAssertNil(wordAfter(w(900, 9), in: all), "nothing nearby")
    }

    func testHighlightIsOneBoxPerLineInEitherDirection() {
        let all = sidebar + text
        let lines = [CGRect(x: 245, y: 20, width: 130, height: 11), CGRect(x: 200, y: 38, width: 85, height: 11), CGRect(x: 200, y: 74, width: 85, height: 11)]
        XCTAssertEqual(highlight(from: text[1], to: text[7], in: all), lines)
        XCTAssertEqual(highlight(from: text[7], to: text[1], in: all), lines)
        XCTAssertEqual(highlight(from: text[2], to: text[2], in: all), [text[2]])
        XCTAssertEqual(highlight(from: sidebar[0], to: text[8], in: all), [sidebar[0], text[8]], "different columns")
    }

    func testItemAtAPointIsTheSmallestAroundItOrElseTheNearest() {
        let button = CGRect(x: 0, y: 0, width: 100, height: 40), word = CGRect(x: 30, y: 10, width: 40, height: 20)
        let left = CGRect(x: 200, y: 0, width: 20, height: 30), right = CGRect(x: 226, y: 0, width: 20, height: 30)
        let boxes = [button, word, left, right]
        XCTAssertEqual(item(at: CGPoint(x: 50, y: 20), in: boxes), word)
        XCTAssertEqual(item(at: CGPoint(x: 5, y: 20), in: boxes), button)
        XCTAssertEqual(item(at: CGPoint(x: 224, y: 15), in: boxes), right) // in the gap between two big letters
        XCTAssertNil(item(at: CGPoint(x: 150, y: 20), in: boxes))
    }

    func testTheNewestHeldKeyWinsAndLettingGoOfOneLeavesTheOther() {
        var held = HeldKeys(), down: Set<Int> = [1, 2]
        func next() -> Int? { held.next { down.contains($0) } }
        XCTAssertNil(next())
        held.press(1)
        XCTAssertEqual(next(), 1)
        held.press(2)
        XCTAssertEqual(next(), 2)
        XCTAssertEqual(next(), 2)
        down = [1] // the second key goes up
        XCTAssertEqual(next(), 1)
        held.press(2)
        down = [2] // the first key goes up
        XCTAssertEqual(next(), 2)
        XCTAssertEqual(next(), 2)
        down = []
        XCTAssertNil(next())
        down = [1] // pressed again somewhere else, so not ours
        XCTAssertNil(next())
    }

    func testAQuickTapDuringAHoldGetsOneTurn() {
        var held = HeldKeys()
        held.press(1)
        held.press(2) // already up again when asked
        XCTAssertEqual(held.next { $0 == 1 }, 2)
        XCTAssertEqual(held.next { $0 == 1 }, 1)
    }
}
