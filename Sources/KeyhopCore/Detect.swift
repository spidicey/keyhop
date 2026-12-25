import CoreGraphics

/// Finds text and icons in a screenshot: marks sharp brightness changes, then groups touching marks.
/// Returned boxes are in points, relative to the image's top-left corner, as are the frames of any windows in it, front to back.
public func detectBoxes(in image: CGImage, size: CGSize, windows: [CGRect] = []) -> [CGRect] {
    guard let gray = grayPixels(image, size) else { return [] }
    let w = Int(size.width), h = Int(size.height)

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
    let found = (withoutTextCursor(boxes) + iconsFromSpecks(specks)).filter { !isWindowCorner($0, of: windows) }
    return withoutPhotoBits(found, Texture(gray: gray, width: w, height: h), windows)
}

/// Brightness of the picture, one byte per point.
private func grayPixels(_ image: CGImage, _ size: CGSize) -> [UInt8]? {
    let w = Int(size.width), h = Int(size.height)
    guard w > 2, h > 2 else { return nil }
    var gray = [UInt8](repeating: 0, count: w * h)
    let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    return drawn ? gray : nil
}

/// The parts of each window that may scroll on their own, in reading order. Without windows, the whole picture is one.
/// Splits along straight edges that go all the way across, so panels with nothing visible between them stay together.
public func panels(in image: CGImage, size: CGSize, windows: [CGRect] = []) -> [CGRect] {
    guard let gray = grayPixels(image, size) else { return [] }
    let whole = CGRect(x: 0, y: 0, width: Int(size.width), height: Int(size.height))
    let windows = windows.isEmpty ? [whole] : windows.map { $0.integral.intersection(whole) }
    var found: [CGRect] = []
    for (i, window) in windows.enumerated() where !window.isEmpty {
        // What is left of a window behind others: the biggest piece beside each of them.
        let visible = windows[..<i].reduce(window) { left, front in
            guard left.intersects(front) else { return left }
            return [
                CGRect(x: left.minX, y: left.minY, width: max(front.minX - left.minX, 0), height: left.height),
                CGRect(x: front.maxX, y: left.minY, width: max(left.maxX - front.maxX, 0), height: left.height),
                CGRect(x: left.minX, y: left.minY, width: left.width, height: max(front.minY - left.minY, 0)),
                CGRect(x: left.minX, y: front.maxY, width: left.width, height: max(left.maxY - front.maxY, 0)),
            ].max { $0.width * $0.height < $1.width * $1.height }!
        }
        let isBigEnough = visible == window || visible.width >= 100 && visible.height >= 100
        if isBigEnough { found += splitPanel(visible, gray, Int(size.width)) }
    }
    return found.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
}

/// True if nearly nothing differs. A blinking text cursor still counts as the same.
public func looksSame(_ a: CGImage, _ b: CGImage) -> Bool {
    let size = CGSize(width: a.width, height: a.height)
    guard a.width == b.width, a.height == b.height, let a = grayPixels(a, size), let b = grayPixels(b, size) else { return false }
    let changed = zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 10 ? 1 : 0) }
    return changed * 1000 < a.count
}

private func splitPanel(_ area: CGRect, _ gray: [UInt8], _ stride: Int) -> [CGRect] {
    // Side to side first: those edges must be complete, so a panel below is not cut by a line that ends above it.
    for sideToSide in [true, false] {
        let start = Int(sideToSide ? area.minY : area.minX), end = Int(sideToSide ? area.maxY : area.maxX)
        let edges = [start] + straightEdges(in: area, sideToSide: sideToSide, gray, stride) + [end]
        var pieces: [(from: Int, to: Int)] = [], smallFrom: Int?
        // Toolbars and list rows are too small to be panels, but many rows together are a list.
        func endSmall(at position: Int) {
            if let from = smallFrom, position - from >= 200 { pieces.append((from, position)) }
            smallFrom = nil
        }
        for (from, to) in zip(edges, edges.dropFirst()) {
            if to - from >= 100 {
                endSmall(at: from)
                pieces.append((from, to))
            } else if smallFrom == nil { smallFrom = from }
        }
        endSmall(at: end)
        if pieces.isEmpty || pieces.count == 1 && pieces[0] == (start, end) { continue }
        return pieces.flatMap { piece in
            let length = CGFloat(piece.to - piece.from)
            return splitPanel(sideToSide ? CGRect(x: area.minX, y: CGFloat(piece.from), width: area.width, height: length)
                : CGRect(x: CGFloat(piece.from), y: area.minY, width: length, height: area.height), gray, stride)
        }
    }
    return [area]
}

/// Where the brightness steps the same way along the full length of a line. In a photo it goes up and down at random.
private func straightEdges(in area: CGRect, sideToSide: Bool, _ gray: [UInt8], _ stride: Int) -> [Int] {
    let x0 = Int(area.minX), x1 = Int(area.maxX), y0 = Int(area.minY), y1 = Int(area.maxY)
    let first = sideToSide ? y0 : x0, count = (sideToSide ? y1 : x1) - first - 1
    guard count > 0 else { return [] }
    var up = [Int](repeating: 0, count: count), down = up
    for y in y0..<(sideToSide ? y1 - 1 : y1) {
        for x in x0..<(sideToSide ? x1 : x1 - 1) {
            let i = y * stride + x, change = Int(gray[i + (sideToSide ? stride : 1)]) - Int(gray[i])
            if change >= 3 { up[(sideToSide ? y : x) - first] += 1 } else if change <= -3 { down[(sideToSide ? y : x) - first] += 1 }
        }
    }
    // A highlighted row stops short of the sides. A floating sidebar has round ends, so its edge is allowed to.
    let needed = sideToSide ? Double(x1 - x0) * 0.98 : Double(y1 - y0) * 0.8
    return (0..<count).filter { Double(max(up[$0], down[$0])) >= needed }.map { first + $0 + 1 }
}

/// The curve of a window's rounded corner, or a bigger shape made of what is on both sides of it.
private func isWindowCorner(_ box: CGRect, of windows: [CGRect]) -> Bool {
    let isSmall = box.width <= 40 && box.height <= 40, inner = box.insetBy(dx: 0.5, dy: 0.5)
    for (i, window) in windows.enumerated() {
        for (x, boxX) in [(window.minX, box.minX), (window.maxX, box.maxX)] {
            for (y, boxY) in [(window.minY, box.minY), (window.maxY, box.maxY)] {
                let corner = CGPoint(x: x, y: y)
                guard isSmall && abs(boxX - x) <= 3 && abs(boxY - y) <= 3 || inner.contains(corner) else { continue }
                if !windows[..<i].contains(where: { $0.contains(corner) }) { return true } // else a window in front covers it
            }
        }
    }
    return false
}

/// How much of any area is flat, softly shaded or a crisp edge. Uses running totals, so asking is quick for any size.
private struct Texture {
    let width: Int, height: Int
    private var flat: [Int32], soft: [Int32], crisp: [Int32]

    init(gray: [UInt8], width: Int, height: Int) {
        self.width = width
        self.height = height
        let stride = width + 1
        flat = [Int32](repeating: 0, count: stride * (height + 1))
        soft = flat
        crisp = flat
        for y in 0..<height {
            var flats: Int32 = 0, softs: Int32 = 0, crisps: Int32 = 0 // in this row so far
            for x in 0..<width {
                let i = y * width + x, value = Int(gray[i])
                let across = x + 1 < width ? abs(value - Int(gray[i + 1])) : 0, down = y + 1 < height ? abs(value - Int(gray[i + width])) : 0
                let change = max(across, down)
                if change <= 1 { flats += 1 } else if change <= 24 { softs += 1 } else if change > 70 { crisps += 1 }
                let at = (y + 1) * stride + x + 1
                flat[at] = flat[at - stride] + flats
                soft[at] = soft[at - stride] + softs
                crisp[at] = crisp[at - stride] + crisps
            }
        }
    }

    /// Shares of the area's pixels, from 0 to 1.
    func shares(in box: CGRect) -> (flat: Double, soft: Double, crisp: Double, pixels: Double) {
        let x0 = max(0, Int(box.minX)), x1 = min(width, Int(box.maxX)), y0 = max(0, Int(box.minY)), y1 = min(height, Int(box.maxY))
        guard x1 > x0, y1 > y0 else { return (1, 0, 0, 0) }
        func sum(_ total: [Int32]) -> Double {
            Double(total[y1 * (width + 1) + x1] - total[y0 * (width + 1) + x1] - total[y1 * (width + 1) + x0] + total[y0 * (width + 1) + x0])
        }
        let pixels = Double((x1 - x0) * (y1 - y0))
        return (sum(flat) / pixels, sum(soft) / pixels, sum(crisp) / pixels, pixels)
    }
}

/// Text and icons have crisp edges on an even background. Bits of a photo or wallpaper are full of soft shading, so they are
/// dropped, and a photo gets one label as a whole. The limits come from measuring 1,700 real items and 1,100 photo bits.
private func withoutPhotoBits(_ boxes: [CGRect], _ texture: Texture, _ windows: [CGRect]) -> [CGRect] {
    let kept = boxes.filter { box in
        let inside = texture.shares(in: box)
        guard inside.soft > 0.36, inside.crisp < 0.10 else { return true }
        // An app icon or a small photo is shaded too, but stands on an even background.
        let around = texture.shares(in: box.insetBy(dx: -4, dy: -4))
        return (around.flat * around.pixels - inside.flat * inside.pixels) / max(around.pixels - inside.pixels, 1) > 0.5
    }
    return kept + photos(texture).filter { photo in
        // Outside every window it is a piece of the wallpaper.
        (windows.isEmpty || windows.contains { $0.insetBy(dx: -3, dy: -3).contains(photo) }) && !kept.contains { box in
            let shared = box.intersection(photo)
            return !shared.isNull && shared.width * shared.height > photo.width * photo.height / 2
        }
    }
}

/// Areas that are shaded nearly everywhere, except ones as big as a wallpaper.
private func photos(_ texture: Texture) -> [CGRect] {
    let cell = 8, columns = texture.width / cell, rows = texture.height / cell
    var shaded = (0..<rows * columns).map { i in
        texture.shares(in: CGRect(x: i % columns * cell, y: i / columns * cell, width: cell, height: cell)).flat < 0.35
    }
    var found: [CGRect] = [], stack: [Int] = []
    for start in shaded.indices where shaded[start] {
        shaded[start] = false
        stack.append(start)
        var minX = columns, maxX = 0, minY = rows, maxY = 0, cells = 0
        while let i = stack.popLast() {
            let x = i % columns, y = i / columns
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
            cells += 1
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
            where nx >= 0 && nx < columns && ny >= 0 && ny < rows && shaded[ny * columns + nx] {
                shaded[ny * columns + nx] = false
                stack.append(ny * columns + nx)
            }
        }
        let wide = maxX - minX + 1, high = maxY - minY + 1
        if wide >= 3, high >= 3, cells * 2 > wide * high, wide * high < columns * rows / 4 {
            found.append(CGRect(x: minX * cell, y: minY * cell, width: wide * cell, height: high * cell))
        }
    }
    return found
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
