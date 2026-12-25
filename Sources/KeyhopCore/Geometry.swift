import CoreGraphics

/// Where to click in `box`; `fraction` runs from 0 (left, top) to 1 (right, bottom).
/// Edges are pulled in by 3 points, because detected boxes are slightly larger than the item.
public func targetPoint(in box: CGRect, at fraction: CGPoint) -> CGPoint {
    CGPoint(x: min(max(box.minX + box.width * fraction.x, box.minX + 3), box.maxX - 3),
            y: min(max(box.minY + box.height * fraction.y, box.minY + 3), box.maxY - 3))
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
