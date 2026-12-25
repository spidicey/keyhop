import AppKit
import KeyhopCore

struct Hint {
    let label: String
    let box: CGRect // global points, top-left origin
}

/// Draws the labels. Never takes focus or mouse clicks.
final class OverlayView: NSView {
    var hints: [Hint] = [] { didSet { placeTags(); placeBar() } }
    /// Show only this layer of crowded labels, so nothing in it is hidden. Nil shows them all.
    var part: Int? { didSet { needsDisplay = true } }
    private(set) var partCount = 1
    /// Puts labels in the middle of their box, for the grid.
    var centred = false
    /// Big letters and an outline, for choosing between panels.
    var big = false
    /// The panel being scrolled. Outline only, so it stays readable.
    var outline: CGRect? { didSet { placeBar() } }
    var typed = "" { didSet { needsDisplay = true } }
    /// Nil hides it.
    var bar: Bar? {
        didSet {
            if oldValue?.mustBeFull == true { placedBar = nil } // go back to the usual place, not where the big list was
            placeBar()
        }
    }
    private var placedBar: (layout: BarLayout, frame: CGRect)?
    var picks: [CGRect] = [] { didSet { placeBar() } }
    /// Path mode: also mark everything between the picks.
    var marksPath = false { didSet { needsDisplay = true } }
    var fraction = OverlayView.centre { didSet { needsDisplay = true } }
    var origin = CGPoint.zero
    static let centre = CGPoint(x: 0.5, y: 0.5)
    static let accent = NSColor(srgbRed: 0.80, green: 0.15, blue: 0.55, alpha: 1)
    private static let padding: CGFloat = 4

    private struct Tag {
        let hint: Hint
        let frame: CGRect
        let layer: Int
        let layerFrame: CGRect
        let colour: NSColor
    }
    private var tags: [Tag] = []

    override var isFlipped: Bool { true }

    private func local(_ box: CGRect) -> CGRect { box.offsetBy(dx: -origin.x, dy: -origin.y) }

    /// Purple at the top through pink and red to orange at the bottom, each dark enough for white text.
    private static func colour(at height: CGFloat) -> NSColor {
        let stops: [(CGFloat, CGFloat, CGFloat)] = [(0.58, 0.20, 0.80), (0.80, 0.15, 0.55), (0.82, 0.16, 0.20), (0.75, 0.32, 0.02)]
        let position = min(max(height, 0), 1) * CGFloat(stops.count - 1)
        let i = min(Int(position), stops.count - 2), t = position - CGFloat(i)
        let (from, to) = (stops[i], stops[i + 1])
        return NSColor(srgbRed: from.0 + (to.0 - from.0) * t, green: from.1 + (to.1 - from.1) * t,
                       blue: from.2 + (to.2 - from.2) * t, alpha: 1)
    }

    private func labelText(_ label: String, _ colour: NSColor) -> NSMutableAttributedString {
        NSMutableAttributedString(string: label, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: big ? 44 : Settings.labelSize, weight: .bold), .foregroundColor: colour,
        ])
    }

    private func placeTags() {
        needsDisplay = true
        let boxes = hints.map { local($0.box) }
        let sizes = hints.map { hint -> CGSize in
            let size = labelText(hint.label, .white).size()
            return CGSize(width: ceil(size.width) + Self.padding * 2, height: ceil(size.height) + 2)
        }
        let frames = centred
            ? zip(boxes, sizes).map { CGRect(x: $0.midX - $1.width / 2, y: $0.midY - $1.height / 2, width: $1.width, height: $1.height) }
            : labelFrames(for: boxes, sizes: sizes, in: bounds)
        part = nil
        let layers = centred ? frames.map { (layer: 0, frame: $0) } : labelLayers(for: boxes, sizes: sizes, in: bounds)
        partCount = (layers.map(\.layer).max() ?? 0) + 1
        let top = boxes.map(\.midY).min() ?? 0, bottom = boxes.map(\.midY).max() ?? 0
        tags = hints.indices.map { i in
            Tag(hint: hints[i], frame: frames[i], layer: layers[i].layer, layerFrame: layers[i].frame,
                colour: Self.colour(at: (boxes[i].midY - top) / max(bottom - top, 1)))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let chosen = marksPath ? boxesAlong(picks, in: hints.map(\.box)) : picks
        for box in chosen {
            let shape = NSBezierPath(roundedRect: local(box).insetBy(dx: -2, dy: -2), xRadius: 4, yRadius: 4)
            Self.accent.withAlphaComponent(0.22).setFill()
            shape.fill()
            Self.accent.setStroke()
            shape.lineWidth = 1.5
            shape.stroke()
        }
        if let outline {
            Self.accent.setStroke()
            let shape = NSBezierPath(roundedRect: local(outline).insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
            shape.lineWidth = 3
            shape.stroke()
        }
        for tag in tags {
            let isChosen = chosen.contains(tag.hint.box)
            let isInLayer = tag.layer == part
            // A typed letter brings back matches from every layer.
            guard isChosen || tag.hint.label.hasPrefix(typed) && (part == nil || isInLayer || !typed.isEmpty) else { continue }
            let frame = isInLayer ? tag.layerFrame : tag.frame
            let box = local(tag.hint.box)
            if !typed.isEmpty || isInLayer || big, !isChosen {
                tag.colour.setStroke()
                let outline = NSBezierPath(roundedRect: box.insetBy(dx: big ? 3 : -1.5, dy: big ? 3 : -1.5), xRadius: 3, yRadius: 3)
                outline.lineWidth = 2
                outline.stroke()
            }
            if fraction != Self.centre {
                let point = targetPoint(in: box, at: fraction)
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)).fill()
            }

            let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5)
            (isChosen ? NSColor.white : tag.colour).setFill()
            shape.fill()
            (isChosen ? tag.colour : NSColor.white.withAlphaComponent(0.75)).setStroke()
            shape.stroke()
            let text = labelText(tag.hint.label, isChosen ? tag.colour : .white)
            if !isChosen {
                text.addAttribute(.foregroundColor, value: NSColor.white.withAlphaComponent(0.5),
                                  range: NSRange(location: 0, length: typed.count))
            }
            text.draw(at: CGPoint(x: frame.minX + Self.padding, y: frame.minY + 1))
        }
        guard let bar, let placed = placedBar else { return }
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: placed.frame, xRadius: 6, yRadius: 6).fill()
        text(for: bar, as: placed.layout).draw(at: CGPoint(x: placed.frame.minX + 10, y: placed.frame.minY + 5))
    }

    // MARK: The bar

    /// The help shown with the labels. It takes the first layout that fits without covering anything.
    struct Bar {
        /// The tools, or while picking several items, what can be done with them.
        var tools: [(key: String, name: String, isOn: Bool)] = []
        var status = ""
        var tips = ""
        /// For the small layouts, when there is no room for the rest.
        var short = ""
        /// Show everything, even over labels: the full key list, and error messages.
        var mustBeFull = false
    }

    private enum BarLayout: CaseIterable { case wide, tall, pill }

    private func placeBar() {
        needsDisplay = true
        guard let bar else { return placedBar = nil }
        // Panels and pictures are too big to stay clear of; their label is enough.
        let items = centred ? [] : tags.map { local($0.hint.box) }.filter { $0.height <= 60 }
        let obstacles = tags.flatMap { [$0.frame, $0.layerFrame] } + items + (tags.isEmpty ? (picks + [outline].compactMap { $0 }).map(local) : [])
        let near = CGPoint(x: bounds.midX, y: bounds.maxY - 90)

        var layouts = bar.mustBeFull ? [.wide] : BarLayout.allCases
        // Between scans there is nothing to avoid yet, so stay put instead of jumping back and forth.
        if obstacles.isEmpty, let placedBar, layouts.contains(placedBar.layout) { layouts = [placedBar.layout] }
        for layout in layouts {
            let text = text(for: bar, as: layout).size()
            let size = CGSize(width: ceil(text.width) + 20, height: ceil(text.height) + 10)
            if let placedBar, placedBar.layout == layout {
                let same = CGRect(origin: placedBar.frame.origin, size: size)
                if bounds.contains(same), !obstacles.contains(where: { $0.intersects(same) }) { return self.placedBar = (layout, same) }
            }
            let spot = freeSpot(for: size, avoiding: obstacles, in: bounds.insetBy(dx: 8, dy: 8), near: near)
            if spot.isFree || layout == layouts.last { return placedBar = (layout, spot.frame) }
        }
    }

    private func text(for bar: Bar, as layout: BarLayout) -> NSAttributedString {
        let pink = NSColor(srgbRed: 1, green: 0.55, blue: 0.82, alpha: 1)
        let text = NSMutableAttributedString()
        func add(_ string: String, _ colour: NSColor, _ weight: NSFont.Weight, on background: NSColor = .clear) {
            text.append(NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: colour, .backgroundColor: background,
            ]))
        }
        for tool in bar.tools where layout != .pill || tool.isOn {
            if tool.isOn {
                add(" \(tool.key) \(tool.name) ", .white, .bold, on: Self.accent)
            } else {
                add(" \(tool.key)", pink, .bold)
                add(" \(tool.name) ", .white, .regular)
            }
            add(layout == .tall ? "\n" : "  ", .white, .regular)
        }
        switch layout {
        case .wide:
            add([bar.tools.isEmpty ? "" : "\n", bar.status, bar.tips.isEmpty ? "" : "\n" + bar.tips].joined(), .white, .medium)
        case .tall, .pill:
            add(bar.short, .white, .medium)
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }
}

func makeOverlayWindow(view: NSView) -> NSPanel {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    panel.contentView = view
    return panel
}
