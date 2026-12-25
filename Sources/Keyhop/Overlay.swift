import AppKit
import KeyhopCore

struct Hint {
    let label: String
    let box: CGRect // global points, top-left origin
}

/// Draws the labels. Never takes focus or mouse clicks.
final class OverlayView: NSView {
    var hints: [Hint] = [] { didSet { placeTags() } }
    /// Show only this layer of crowded labels, so nothing in it is hidden. Nil shows them all.
    var part: Int? { didSet { needsDisplay = true } }
    private(set) var partCount = 1
    /// Puts labels in the middle of their box, for the grid.
    var centred = false
    var typed = "" { didSet { needsDisplay = true } }
    var tool = Tool.left { didSet { needsDisplay = true } }
    var showTools = true
    /// Shown in place of the tools while picking several items: what can be done with them.
    var actions: [(key: String, name: String)] = []
    var status = "" { didSet { needsDisplay = true } }
    var picks: [CGRect] = [] { didSet { needsDisplay = true } }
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
            .font: NSFont.monospacedSystemFont(ofSize: Settings.labelSize, weight: .bold), .foregroundColor: colour,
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
        for tag in tags {
            let isChosen = chosen.contains(tag.hint.box)
            let isInLayer = tag.layer == part
            // A typed letter brings back matches from every layer.
            guard isChosen || tag.hint.label.hasPrefix(typed) && (part == nil || isInLayer || !typed.isEmpty) else { continue }
            let frame = isInLayer ? tag.layerFrame : tag.frame
            let box = local(tag.hint.box)
            if !typed.isEmpty || isInLayer, !isChosen {
                tag.colour.setStroke()
                let outline = NSBezierPath(roundedRect: box.insetBy(dx: -1.5, dy: -1.5), xRadius: 3, yRadius: 3)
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
        guard !status.isEmpty else { return }
        let text = toolBar()
        let size = text.size()
        let bottom = CGRect(x: (bounds.width - size.width) / 2 - 10, y: bounds.height - 50 - size.height,
                            width: size.width + 20, height: size.height + 10)
        var top = bottom
        top.origin.y = 40
        // Go wherever fewer labels would be hidden.
        func hidden(_ frame: CGRect) -> Int {
            tags.filter { $0.frame.intersects(frame) }.count
        }
        drawTag(text, at: (hidden(top) < hidden(bottom) ? top : bottom).origin, padding: 10,
                fill: NSColor.black.withAlphaComponent(0.88))
    }

    /// Every tool with its number, the chosen one highlighted, above the status line.
    private func toolBar() -> NSAttributedString {
        let pink = NSColor(srgbRed: 1, green: 0.55, blue: 0.82, alpha: 1)
        let text = NSMutableAttributedString()
        func add(_ string: String, _ colour: NSColor, _ weight: NSFont.Weight, on background: NSColor = .clear) {
            text.append(NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: colour, .backgroundColor: background,
            ]))
        }
        for action in actions {
            add(" \(action.key)", pink, .bold)
            add(" \(action.name)    ", .white, .regular)
        }
        for item in Tool.allCases where showTools && actions.isEmpty {
            if item == tool {
                add(" \(item.rawValue) \(item.name) ", .white, .bold, on: Self.accent)
            } else {
                add(" \(item.rawValue)", pink, .bold)
                add(" \(item.name) ", .white, .regular)
            }
            add("  ", .white, .regular)
        }
        add((showTools || !actions.isEmpty ? "\n" : "") + status, .white, .medium)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private func drawTag(_ text: NSAttributedString, at point: CGPoint, padding: CGFloat, fill: NSColor) {
        let size = text.size()
        var frame = CGRect(x: point.x, y: point.y, width: size.width + padding * 2, height: size.height + padding)
        frame.origin.x = min(max(0, frame.minX), max(0, bounds.width - frame.width))
        frame.origin.y = min(max(0, frame.minY), max(0, bounds.height - frame.height))
        fill.setFill()
        NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: frame.minX + padding, y: frame.minY + padding / 2))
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
