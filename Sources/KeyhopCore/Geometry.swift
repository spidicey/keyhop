import CoreGraphics

/// Where to click in `box`; `fraction` runs from 0 (left, top) to 1 (right, bottom).
/// Edges are pulled in by 3 points, because detected boxes are slightly larger than the item.
public func targetPoint(in box: CGRect, at fraction: CGPoint) -> CGPoint {
    CGPoint(x: min(max(box.minX + box.width * fraction.x, box.minX + 3), box.maxX - 3),
            y: min(max(box.minY + box.height * fraction.y, box.minY + 3), box.maxY - 3))
}

/// Splits a scroll into small moves that start and end gently and add up to exactly `total`.
public func scrollSteps(total: Int, count: Int) -> [Int] {
    let positions = (0...count).map { step -> Int in
        let t = Double(step) / Double(count)
        return Int((Double(total) * t * t * (3 - 2 * t)).rounded())
    }
    return zip(positions.dropFirst(), positions).map { $0 - $1 }
}

/// The picked boxes plus every box crossed by the lines that join them, in path order.
public func boxesAlong(_ picks: [CGRect], in boxes: [CGRect]) -> [CGRect] {
    let items = boxes.filter { box in !boxes.contains { $0 != box && box.contains($0) } } // no panels
    var found = Array(picks.prefix(1))
    for (from, to) in zip(picks, picks.dropFirst()) {
        let dx = to.midX - from.midX, dy = to.midY - from.midY
        let steps = max(1, Int(max(abs(dx), abs(dy)) / 2))
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: from.midX + dx * t, y: from.midY + dy * t)
            found += items.filter { $0.contains(point) && !found.contains($0) }
        }
        if !found.contains(to) { found.append(to) }
    }
    return found
}

/// Drag ends that select all the text from one box to the other, whichever comes first.
public func textSelection(from: CGRect, to: CGRect) -> (start: CGPoint, end: CGPoint) {
    let sameLine = abs(to.midY - from.midY) < min(from.height, to.height) / 2
    let forward = sameLine ? to.minX >= from.minX : to.midY > from.midY
    return (CGPoint(x: forward ? from.minX : from.maxX, y: from.midY),
            CGPoint(x: forward ? to.maxX : to.minX, y: to.midY))
}

/// Index of the closest window in a direction, preferring ones straight ahead.
public func nextWindow(from current: CGRect, toward direction: CGVector, in windows: [CGRect]) -> Int? {
    func distance(_ window: CGRect) -> CGFloat? {
        let dx = window.midX - current.midX, dy = window.midY - current.midY
        let ahead = dx * direction.dx + dy * direction.dy
        let aside = abs(dx * direction.dy) + abs(dy * direction.dx)
        return ahead > 20 && ahead >= aside / 2 ? ahead + 2 * aside : nil
    }
    return windows.indices.filter { distance(windows[$0]) != nil }.min { distance(windows[$0])! < distance(windows[$1])! }
}

/// Where to draw each label: left of its item, else above, else below, avoiding items and other labels.
/// When everything is taken, the spot that covers the least.
public func labelFrames(for boxes: [CGRect], sizes: [CGSize], in bounds: CGRect) -> [CGRect] {
    let items = boxes.filter { box in !boxes.contains { $0 != box && box.contains($0) } } // no panels
    var placed: [CGRect] = []
    for (box, size) in zip(boxes, sizes) {
        let origins = [
            CGPoint(x: box.minX - size.width - 2, y: box.midY - size.height / 2),
            CGPoint(x: box.minX, y: box.minY - size.height - 1),
            CGPoint(x: box.minX, y: box.maxY + 1),
            CGPoint(x: box.minX - size.width / 2, y: box.midY - size.height / 2),
        ]
        var best = CGRect.zero, leastCovered = CGFloat.infinity
        for origin in origins {
            let frame = CGRect(x: max(bounds.minX, min(origin.x, bounds.maxX - size.width)),
                               y: max(bounds.minY, min(origin.y, bounds.maxY - size.height)),
                               width: size.width, height: size.height)
            var covered: CGFloat = 0
            for other in items where other.intersects(frame) { covered += other.intersection(frame).area }
            // Two labels on top of each other are worse than a label on an item.
            for other in placed where other.intersects(frame) { covered += 3 * other.intersection(frame).area }
            if covered < leastCovered { (best, leastCovered) = (frame, covered) }
            // Touching the text a little is clearer than sitting between two rows.
            if covered <= size.width * size.height * 0.15 { break }
        }
        placed.append(best)
    }
    return placed
}

/// Splits crowded labels into layers to show one at a time. In a layer every label sits left of its item (or above it
/// at the screen's edge) and hides no other label or item of that layer.
public func labelLayers(for boxes: [CGRect], sizes: [CGSize], in bounds: CGRect) -> [(layer: Int, frame: CGRect)] {
    let isPanel = boxes.map { box in boxes.contains { $0 != box && box.contains($0) } }
    var members: [[Int]] = [], result: [(layer: Int, frame: CGRect)] = []
    for i in boxes.indices {
        let box = boxes[i], size = sizes[i]
        var origin = CGPoint(x: box.minX - size.width - 2, y: box.midY - size.height / 2)
        if origin.x < bounds.minX { origin = CGPoint(x: box.minX, y: box.minY - size.height - 1) }
        if origin.y < bounds.minY { origin.y = min(box.maxY + 1, bounds.maxY - size.height) }
        let frame = CGRect(x: max(bounds.minX, min(origin.x, bounds.maxX - size.width)),
                           y: max(bounds.minY, min(origin.y, bounds.maxY - size.height)), width: size.width, height: size.height)
        let layer = members.firstIndex { layer in
            !layer.contains { j in
                frame.intersects(result[j].frame) || (!isPanel[j] && frame.intersects(boxes[j]))
                    || (!isPanel[i] && result[j].frame.intersects(box))
            }
        } ?? members.count
        if layer == members.count { members.append([]) }
        members[layer].append(i)
        result.append((layer, frame))
    }
    return result
}

/// The place for a box of `size` that covers none of `obstacles`, as close to `near` as possible.
/// If there is none, the place that covers the least, with `isFree` false.
public func freeSpot(for size: CGSize, avoiding obstacles: [CGRect], in bounds: CGRect,
                     near: CGPoint) -> (frame: CGRect, isFree: Bool) {
    // Count taken cells in a coarse grid with running totals, so each place is checked in one step.
    let cell: CGFloat = 8
    let columns = Int(bounds.width / cell), rows = Int(bounds.height / cell)
    let wide = Int((size.width / cell).rounded(.up)), high = Int((size.height / cell).rounded(.up))
    guard wide <= columns, high <= rows else {
        let origin = CGPoint(x: max(bounds.minX, bounds.midX - size.width / 2), y: max(bounds.minY, bounds.maxY - size.height))
        return (CGRect(origin: origin, size: size), false)
    }
    var taken = [Bool](repeating: false, count: columns * rows)
    for box in obstacles {
        let left = max(0, Int((box.minX - bounds.minX) / cell)), right = min(columns - 1, Int((box.maxX - bounds.minX) / cell))
        let top = max(0, Int((box.minY - bounds.minY) / cell)), bottom = min(rows - 1, Int((box.maxY - bounds.minY) / cell))
        guard left <= right, top <= bottom else { continue }
        for row in top...bottom { for column in left...right { taken[row * columns + column] = true } }
    }
    var total = [Int](repeating: 0, count: (columns + 1) * (rows + 1)) // taken cells above and left of each corner
    for row in 0..<rows {
        for column in 0..<columns {
            total[(row + 1) * (columns + 1) + column + 1] = (taken[row * columns + column] ? 1 : 0)
                + total[row * (columns + 1) + column + 1] + total[(row + 1) * (columns + 1) + column] - total[row * (columns + 1) + column]
        }
    }
    var best = CGRect.zero, leastCovered = Int.max, shortest = CGFloat.infinity
    for row in 0...(rows - high) {
        for column in 0...(columns - wide) {
            let covered = total[(row + high) * (columns + 1) + column + wide] - total[row * (columns + 1) + column + wide]
                - total[(row + high) * (columns + 1) + column] + total[row * (columns + 1) + column]
            guard covered <= leastCovered else { continue }
            let frame = CGRect(x: bounds.minX + CGFloat(column) * cell, y: bounds.minY + CGFloat(row) * cell,
                               width: size.width, height: size.height)
            let distance = hypot(frame.midX - near.x, frame.midY - near.y)
            if covered < leastCovered || distance < shortest { (best, leastCovered, shortest) = (frame, covered, distance) }
        }
    }
    return (best, leastCovered == 0)
}

/// The word after or before `current` in a phrase, stopping at its ends. Starting from the whole phrase gives its first or last word.
public func nextWord(from current: CGRect, forward: Bool, in phrase: CGRect, words: [CGRect]) -> CGRect {
    let inside = words.filter { $0 != phrase && phrase.contains($0) }.sorted { $0.minX < $1.minX }
    guard let first = inside.first, let last = inside.last else { return phrase }
    guard let i = inside.firstIndex(of: current) else { return forward ? first : last }
    return inside[min(max(i + (forward ? 1 : -1), 0), inside.count - 1)]
}

// Reading order, worked out from where words are on screen.

private func onSameLine(_ a: CGRect, _ b: CGRect) -> Bool {
    min(a.maxY, b.maxY) - max(a.minY, b.minY) >= min(a.height, b.height) / 2
}

/// The words on this word's line, left to right, up to a gap wide enough to be another column.
private func line(of word: CGRect, in words: [CGRect]) -> [CGRect] {
    let row = words.filter { $0 != word && onSameLine($0, word) }.sorted { $0.minX < $1.minX }
    var line = [word]
    for next in row where next.minX > word.minX {
        guard next.minX - line.last!.maxX <= 60 else { break }
        line.append(next)
    }
    for previous in row.reversed() where previous.minX <= word.minX {
        guard line[0].minX - previous.maxX <= 60 else { break }
        line.insert(previous, at: 0)
    }
    return line
}

/// The next line down or up in the same column. A blank line or two may lie between.
private func nextLine(from word: CGRect, down: Bool, in words: [CGRect]) -> [CGRect] {
    let line = line(of: word, in: words), left = line[0].minX, right = line.map(\.maxX).max()!
    let near = words.filter {
        !onSameLine($0, word) && ($0.midY > word.midY) == down && $0.minX < right && $0.maxX > left
            && (down ? $0.minY - word.maxY : word.minY - $0.maxY) <= 4 * max(word.height, 10)
    }
    guard let closest = near.min(by: { abs($0.midY - word.midY) < abs($1.midY - word.midY) }) else { return [] }
    return KeyhopCore.line(of: closest, in: words)
}

public func wordAfter(_ word: CGRect, in words: [CGRect]) -> CGRect? {
    let line = line(of: word, in: words), i = line.firstIndex(of: word)!
    return i + 1 < line.count ? line[i + 1] : nextLine(from: word, down: true, in: words).first
}

public func wordBefore(_ word: CGRect, in words: [CGRect]) -> CGRect? {
    let line = line(of: word, in: words), i = line.firstIndex(of: word)!
    return i > 0 ? line[i - 1] : nextLine(from: word, down: false, in: words).last
}

public func wordBelow(_ word: CGRect, in words: [CGRect]) -> CGRect? {
    nextLine(from: word, down: true, in: words).min { abs($0.midX - word.midX) < abs($1.midX - word.midX) }
}

public func wordAbove(_ word: CGRect, in words: [CGRect]) -> CGRect? {
    nextLine(from: word, down: false, in: words).min { abs($0.midX - word.midX) < abs($1.midX - word.midX) }
}

/// One box per line for the text between two words, whichever comes first. Just the two words if they are not in one text.
public func highlight(from: CGRect, to: CGRect, in words: [CGRect]) -> [CGRect] {
    let isForward = onSameLine(from, to) ? to.minX >= from.minX : to.midY > from.midY
    let (start, end) = isForward ? (from, to) : (to, from)
    var lines = [start], word = start
    while word != end {
        guard let next = wordAfter(word, in: words), next.minY < end.maxY else { return [start, end] }
        if onSameLine(next, word), next.minX > word.minX { lines[lines.count - 1] = lines.last!.union(next) } else { lines.append(next) }
        word = next
    }
    return lines
}

/// The boxes that can be words: not pictures, and not panels around other things.
public func textWords(_ boxes: [CGRect]) -> [CGRect] {
    boxes.filter { box in box.height <= 32 && !boxes.contains { $0 != box && box.contains($0) } }
}

private extension CGRect {
    var area: CGFloat { width * height }
}

/// The smallest box around `point`, or the nearest one if it is just beside it.
public func item(at point: CGPoint, in boxes: [CGRect]) -> CGRect? {
    if let around = boxes.filter({ $0.contains(point) }).min(by: { $0.width * $0.height < $1.width * $1.height }) { return around }
    func distance(_ box: CGRect) -> CGFloat {
        hypot(max(box.minX - point.x, point.x - box.maxX, 0), max(box.minY - point.y, point.y - box.maxY, 0))
    }
    return boxes.filter { distance($0) <= 12 }.min { distance($0) < distance($1) }
}

/// Keys that repeat something for as long as they are down. The newest one wins.
public struct HeldKeys {
    private var keys: [Int] = [], isFresh = false

    public init() {}

    public mutating func press(_ key: Int) {
        keys.removeAll { $0 == key }
        keys.append(key)
        isFresh = true
    }

    /// The key whose turn it is. A new key gets one turn even if it is up again already.
    public mutating func next(isDown: (Int) -> Bool) -> Int? {
        if isFresh {
            isFresh = false
            return keys.last
        }
        keys.removeAll { !isDown($0) }
        return keys.last
    }
}
