import CoreGraphics

/// Home row first, then the keys that are easiest to reach.
public let defaultLetters = "fjdkslaghrueiwoqptyvbncmxz"

/// Keeps each a-z letter once, in order. Falls back to the default if too few are left for short labels.
public func cleanLetters(_ text: String) -> String {
    var letters = ""
    for letter in text.lowercased() where defaultLetters.contains(letter) && !letters.contains(letter) { letters.append(letter) }
    return letters.count < 8 ? defaultLetters : letters
}

/// Unique labels, as short as possible, where no label is a prefix of another.
public func makeLabels(_ count: Int, letters: String = defaultLetters) -> [String] {
    var labels = [""]
    var next = 0
    // Replace the oldest label with one longer label per letter until there are enough.
    while labels.count - next < count || labels.count == 1 {
        let prefix = labels[next]
        next += 1
        labels += letters.map { prefix + String($0) }
    }
    return Array(labels[next...].prefix(count))
}

/// Drops boxes that would click the same thing, keeping the smallest, in reading order.
public func mergeBoxes(_ boxes: [CGRect]) -> [CGRect] {
    var kept: [CGRect] = []
    for box in boxes.sorted(by: { $0.width * $0.height < $1.width * $1.height }) {
        let duplicate = kept.contains {
            $0.intersects(box) && abs($0.midX - box.midX) < 10 && abs($0.midY - box.midY) < 8
        }
        if !duplicate { kept.append(box) }
    }
    return kept.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
}

/// Evenly spaced cells that fill `area`.
public func gridBoxes(in area: CGRect, spacing: CGFloat) -> [CGRect] {
    let columns = max(1, Int(area.width / spacing)), rows = max(1, Int(area.height / spacing))
    let width = area.width / CGFloat(columns), height = area.height / CGFloat(rows)
    return (0..<rows).flatMap { row in
        (0..<columns).map { column in
            CGRect(x: area.minX + CGFloat(column) * width, y: area.minY + CGFloat(row) * height,
                   width: width, height: height)
        }
    }
}

/// Joins words that sit close together on a line, so a sentence gets one label instead of many.
public func groupWords(_ boxes: [CGRect]) -> [CGRect] {
    var groups: [CGRect] = [], others: [CGRect] = []
    for box in boxes.sorted(by: { $0.minX < $1.minX }) {
        // Tall boxes are pictures; boxes around other boxes are buttons and panels.
        if box.height > 32 || boxes.contains(where: { $0 != box && box.contains($0) }) {
            others.append(box)
        } else if let i = groups.firstIndex(where: { group in
            let shared = min(group.maxY, box.maxY) - max(group.minY, box.minY)
            let gap = box.minX - group.maxX
            return shared >= min(group.height, box.height) / 2 && gap <= min(6, max(group.height, box.height) / 2)
        }) {
            groups[i] = groups[i].union(box)
        } else {
            groups.append(box)
        }
    }
    return groups + others
}

/// Joins brackets, quotes and commas to the word they touch, so `main()` is one item.
/// Goes by shape, because the gap inside `main()` can be as wide as the gap between two words.
public func joinPunctuation(_ boxes: [CGRect]) -> [CGRect] {
    func isMark(_ mark: CGRect, beside text: CGRect) -> Bool {
        // Rises above the text and reaches its bottom. The height check keeps out a capital "I" beside small letters.
        let bracket = mark.width <= mark.height * 0.7 && mark.minY < text.minY && mark.maxY > text.maxY - 2
            && text.height >= mark.height * 0.8
        return bracket || mark.maxY < text.midY || mark.minY > text.midY
    }
    // `text` is the item's latest piece that is not a mark; `last` is its latest piece of any kind.
    var items: [(whole: CGRect, text: CGRect, last: CGRect)] = [], others: [CGRect] = []
    for box in boxes.sorted(by: { $0.minX < $1.minX }) {
        if box.height > 32 || boxes.contains(where: { $0 != box && box.contains($0) }) {
            others.append(box)
            continue
        }
        var joined = false
        for i in items.indices where !joined {
            let item = items[i], gap = box.minX - item.last.maxX
            guard gap >= -3, gap <= 2, item.whole.minY - 2 <= box.maxY, box.minY <= item.whole.maxY + 2 else { continue }
            if gap < 0 || isMark(box, beside: item.text) { // overlapping pieces are always one word
                items[i] = (item.whole.union(box), item.text, box)
                joined = true
            } else if gap <= 1, isMark(item.last, beside: box) { // stricter: a space often follows a comma
                items[i] = (item.whole.union(box), box, box)
                joined = true
            }
        }
        if !joined { items.append((box, box, box)) }
    }
    return items.map(\.whole) + others
}
