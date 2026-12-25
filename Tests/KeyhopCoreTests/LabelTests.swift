import XCTest
@testable import KeyhopCore

final class LabelTests: XCTestCase {
    private func word(_ x: CGFloat, _ y: CGFloat = 0, width: CGFloat = 30, height: CGFloat = 10) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    func testSentenceBecomesOneGroup() {
        // Words without tall letters are shorter and sit lower.
        let words = [word(0), word(34, 3, height: 7), word(68), word(102, 3, height: 7)]
        XCTAssertEqual(groupWords(words), [CGRect(x: 0, y: 0, width: 132, height: 10)])
    }

    func testSeparateThingsStaySeparate() {
        XCTAssertEqual(groupWords([word(0), word(0, 14)]).count, 2, "lines")
        XCTAssertEqual(groupWords([word(0), word(42)]).count, 2, "menu items")
        XCTAssertEqual(groupWords([word(0, width: 16, height: 16), word(24, width: 16, height: 16)]).count, 2, "icons")
        XCTAssertEqual(groupWords([word(0, height: 40), word(33, height: 40)]).count, 2, "pictures")
        let outline = CGRect(x: -10, y: -8, width: 90, height: 26)
        XCTAssertEqual(Set(groupWords([outline, word(0), word(34)]).map(\.width)), [90, 64], "button")
    }

    func testLabelsAvoidItemsAndEachOther() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let boxes = [word(50, 50), word(90, 50), word(130, 50), word(0, 0), word(370, 290), word(50, 100)]
        let frames = labelFrames(for: boxes, sizes: boxes.map { _ in CGSize(width: 18, height: 14) }, in: bounds)
        XCTAssertEqual(frames.count, boxes.count)
        for (i, frame) in frames.enumerated() {
            XCTAssertTrue(bounds.contains(frame))
            XCTAssertFalse(boxes.contains { $0.intersects(frame) }, "label \(i) covers an item")
            XCTAssertFalse(frames.enumerated().contains { $0.offset != i && $0.element.intersects(frame) }, "label \(i) overlaps")
        }
    }

    func testLabelStaysBesideItsRowEvenIfItTouchesTheTextSlightly() {
        let rows = [word(18, 20), word(18, 48)]
        let frames = labelFrames(for: rows, sizes: rows.map { _ in CGSize(width: 18, height: 14) },
                                 in: CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(frames.map(\.midY), rows.map(\.midY))
        let tight = labelFrames(for: [word(16, 20)], sizes: [CGSize(width: 18, height: 14)], in: CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(tight[0].midY, 25)
    }

    func testSteppingThroughWordsOfAPhrase() {
        let words = [word(0), word(34), word(68)], elsewhere = word(34, 40)
        let phrase = CGRect(x: 0, y: 0, width: 98, height: 10), all = [phrase, elsewhere] + words
        XCTAssertEqual(nextWord(from: phrase, forward: true, in: phrase, words: all), words[0])
        XCTAssertEqual(nextWord(from: phrase, forward: false, in: phrase, words: all), words[2])
        XCTAssertEqual(nextWord(from: words[0], forward: true, in: phrase, words: all), words[1])
        XCTAssertEqual(nextWord(from: words[2], forward: true, in: phrase, words: all), words[2])
        XCTAssertEqual(nextWord(from: words[0], forward: false, in: phrase, words: all), words[0])
        XCTAssertEqual(nextWord(from: phrase, forward: true, in: phrase, words: [phrase]), phrase)
    }

    func testCrowdedLabelsStillGetASpotOnScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 30, height: 10)
        let frames = labelFrames(for: [word(0)], sizes: [CGSize(width: 18, height: 10)], in: bounds)
        XCTAssertTrue(bounds.contains(frames[0]))
    }
}
