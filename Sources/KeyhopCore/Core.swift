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
            abs($0.midX - box.midX) < 10 && abs($0.midY - box.midY) < 8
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
