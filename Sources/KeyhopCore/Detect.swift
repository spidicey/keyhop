import CoreGraphics

/// Finds text and icons in a screenshot: marks sharp brightness changes, then groups touching marks.
/// Returned boxes are in points, relative to the image's top-left corner.
public func detectBoxes(in image: CGImage, size: CGSize) -> [CGRect] {
    let w = Int(size.width), h = Int(size.height)
    guard w > 2, h > 2 else { return [] }
    var gray = [UInt8](repeating: 0, count: w * h)
    let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    guard drawn else { return [] }

    let contrast = 24
    var marked = [Bool](repeating: false, count: w * h)
    for y in 0..<h - 1 {
        for x in 0..<w - 1 {
            let i = y * w + x, value = Int(gray[i])
            if abs(value - Int(gray[i + 1])) > contrast || abs(value - Int(gray[i + w])) > contrast {
                // Widen a little so the letters of a word join up, but separate words do not.
                for j in x...min(w - 1, x + 1) { marked[y * w + j] = true }
            }
        }
    }

    var boxes: [CGRect] = []
    var specks: [CGRect] = []
    var stack: [Int] = []
    for start in 0..<w * h where marked[start] {
        marked[start] = false
        stack.append(start)
        var minX = w, maxX = 0, minY = h, maxY = 0
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
            for ny in max(0, y - 1)...min(h - 1, y + 1) {
                for nx in max(0, x - 1)...min(w - 1, x + 1) where marked[ny * w + nx] {
                    marked[ny * w + nx] = false
                    stack.append(ny * w + nx)
                }
            }
        }
        let box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        if box.width < 5 || box.height < 5 {
            if box.width <= 40, box.height <= 40 { specks.append(box) } // longer ones are divider lines
        } else if box.width * box.height < CGFloat(w * h) / 4 { // larger ones are whole panels
            boxes.append(box)
        }
    }
    return withoutTextCursor(boxes) + iconsFromSpecks(specks)
}

/// Taller than a capital "I" in ordinary text.
private func isUprightBar(_ box: CGRect) -> Bool { box.width <= 6 && box.height >= 13 && box.height >= box.width * 2.6 }

/// A thin upright bar standing alone is the blinking text cursor. One touching text is a bracket.
private func withoutTextCursor(_ boxes: [CGRect]) -> [CGRect] {
    boxes.filter { bar in
        guard isUprightBar(bar) else { return true }
        let nearby = bar.insetBy(dx: -3, dy: 0)
        return boxes.contains { $0 != bar && $0.intersects(nearby) && !$0.contains(bar) }
    }
}

/// Joins nearby small parts, such as the bars of a menu icon or the dots of a "more" icon.
private func iconsFromSpecks(_ specks: [CGRect]) -> [CGRect] {
    var groups: [CGRect] = []
    for speck in specks {
        let reach = speck.insetBy(dx: -5, dy: -5)
        if let i = groups.firstIndex(where: { $0.intersects(reach) }) {
            groups[i] = groups[i].union(speck)
        } else {
            groups.append(speck)
        }
    }
    // A bar that stayed on its own is the text cursor, not an icon.
    return groups.filter { !(isUprightBar($0) && specks.contains($0)) && max($0.width, $0.height) >= 10 && $0.width <= 40 && $0.height <= 40 }
}
