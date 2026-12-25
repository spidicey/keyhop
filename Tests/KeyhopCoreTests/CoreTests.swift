import XCTest
@testable import KeyhopCore

final class CoreTests: XCTestCase {
    func testLabelsAreUniqueAndPrefixFree() {
        for count in [0, 1, 26, 27, 300, 676, 677, 2000] {
            let labels = makeLabels(count)
            XCTAssertEqual(labels.count, count)
            let all = Set(labels)
            XCTAssertEqual(all.count, count)
            for label in labels {
                for n in 1..<max(label.count, 1) {
                    XCTAssertFalse(all.contains(String(label.prefix(n))), "\(label) is shadowed")
                }
            }
        }
        XCTAssertEqual(makeLabels(3), ["f", "j", "d"])
        XCTAssertEqual(makeLabels(676).map(\.count).max(), 2)
    }

    func testCustomLettersAreUsedAndBadOnesFallBack() {
        XCTAssertEqual(cleanLetters("AS d-fa ghjk1é"), "asdfghjk")
        XCTAssertEqual(cleanLetters("abc"), defaultLetters)
        XCTAssertEqual(cleanLetters(""), defaultLetters)
        let labels = makeLabels(100, letters: "asdfghjk")
        XCTAssertEqual(Set(labels).count, 100)
        XCTAssertTrue(labels.joined().allSatisfy { "asdfghjk".contains($0) })
    }

    func testMergeDropsNearDuplicatesButKeepsNeighbours() {
        let button = CGRect(x: 0, y: 0, width: 80, height: 24)
        let textInButton = CGRect(x: 20, y: 6, width: 40, height: 12)
        let neighbour = CGRect(x: 100, y: 0, width: 80, height: 24)
        XCTAssertEqual(mergeBoxes([button, textInButton, neighbour]), [neighbour, textInButton])
    }

    func testMergeKeepsTinyWordsThatSitCloseTogether() {
        let i = CGRect(x: 0, y: 0, width: 5, height: 10), a = CGRect(x: 8, y: 3, width: 6, height: 7)
        XCTAssertEqual(mergeBoxes([i, a]).count, 2)
    }

    func testMergeKeepsItemsInsideABigPanel() {
        let panel = CGRect(x: 0, y: 0, width: 400, height: 300)
        let item = CGRect(x: 10, y: 10, width: 60, height: 14)
        XCTAssertEqual(mergeBoxes([panel, item]).count, 2)
    }

    func testMergeSortsTopToBottomThenLeftToRight() {
        let a = CGRect(x: 50, y: 0, width: 10, height: 10)
        let b = CGRect(x: 0, y: 0, width: 10, height: 10)
        let c = CGRect(x: 0, y: 40, width: 10, height: 10)
        XCTAssertEqual(mergeBoxes([c, a, b]), [b, a, c])
    }

    func testGridCoversAreaWithNonZeroOrigin() {
        let area = CGRect(x: -100, y: 50, width: 200, height: 100)
        let grid = gridBoxes(in: area, spacing: 50)
        XCTAssertEqual(grid.count, 8)
        XCTAssertTrue(grid.allSatisfy { area.contains($0) })
        XCTAssertEqual(gridBoxes(in: CGRect(x: 0, y: 0, width: 10, height: 10), spacing: 50).count, 1)
    }
}
