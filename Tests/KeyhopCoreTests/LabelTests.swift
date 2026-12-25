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

    func testPunctuationJoinsItsWordButWordsStayApart() {
        // main() in code: brackets are a little taller than the text at both ends.
        let main = word(0, 1, width: 33, height: 12), open = word(34, 0, width: 5, height: 14), close = word(41, 0, width: 6, height: 14)
        XCTAssertEqual(joinPunctuation([main, open, close]), [CGRect(x: 0, y: 0, width: 47, height: 14)])
        // print( has a letter with a tail; "total" can come out as two overlapping pieces.
        XCTAssertEqual(joinPunctuation([word(0, 1, width: 40, height: 14), word(41, 0, width: 5, height: 14)]).count, 1)
        XCTAssertEqual(joinPunctuation([word(0, height: 12), word(29, width: 9, height: 12)]).count, 1)
        // A quote mark sits high, a comma sits low.
        XCTAssertEqual(joinPunctuation([word(0, 0, width: 6, height: 5), word(7, 0, height: 12)]).count, 1)
        XCTAssertEqual(joinPunctuation([word(0, 0, height: 12), word(31, 9, width: 5, height: 5)]).count, 1)
        let comma = [word(0, 0, height: 12), word(30, 9, width: 5, height: 5), word(37, 0, height: 12)]
        XCTAssertEqual(joinPunctuation(comma).count, 2, "the word after a comma")
        // "I am a dog": tightly spaced words, some a single letter.
        let sentence = [word(0, 0, width: 5, height: 11), word(7, 3, width: 18, height: 8), word(27, 3, width: 7, height: 8),
                        word(36, 0, width: 20, height: 14)]
        XCTAssertEqual(joinPunctuation(sentence), sentence)
        XCTAssertEqual(joinPunctuation([word(0, 1, height: 12), word(40, 0, width: 5, height: 14)]).count, 2, "far apart")
        XCTAssertEqual(joinPunctuation([word(0, 1, height: 12), word(31, 20, width: 5, height: 14)]).count, 2, "next line")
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

    func testLayersNeverHideTheirOwnItemsOrLabels() {
        // Three tight lines of two-letter words.
        let boxes = (0..<3).flatMap { line in (0..<12).map { word(40 + CGFloat($0) * 17, 40 + CGFloat(line) * 16, width: 14, height: 11) } }
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 200)
        let layers = labelLayers(for: boxes, sizes: boxes.map { _ in CGSize(width: 22, height: 15) }, in: bounds)
        XCTAssertEqual(layers.count, boxes.count)
        let count = layers.map(\.layer).max()! + 1
        XCTAssertGreaterThan(count, 1)
        XCTAssertLessThan(count, 9)
        for (i, a) in layers.enumerated() {
            XCTAssertTrue(bounds.contains(a.frame))
            for (j, b) in layers.enumerated() where a.layer == b.layer {
                XCTAssertFalse(a.frame.intersects(boxes[j]), "label \(i) hides item \(j)")
                if i != j { XCTAssertFalse(a.frame.intersects(b.frame), "labels \(i) and \(j) overlap") }
            }
        }
        let roomy = [word(50, 20), word(200, 20), word(50, 80)]
        XCTAssertEqual(labelLayers(for: roomy, sizes: roomy.map { _ in CGSize(width: 22, height: 15) }, in: bounds).map(\.layer), [0, 0, 0])
    }

    func testCrowdedLabelsStillGetASpotOnScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 30, height: 10)
        let frames = labelFrames(for: [word(0)], sizes: [CGSize(width: 18, height: 10)], in: bounds)
        XCTAssertTrue(bounds.contains(frames[0]))
    }
}
