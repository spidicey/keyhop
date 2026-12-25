import AppKit
import KeyhopCore

struct Hint {
    let label: String
    let box: CGRect // global points, top-left origin
}

/// Draws the labels. Never takes focus or mouse clicks.
final class OverlayView: NSView {
    var hints: [Hint] = [] { didSet { needsDisplay = true } }
    var typed = "" { didSet { needsDisplay = true } }
    var tool = Tool.left { didSet { needsDisplay = true } }
    var showTools = true
    var status = "" { didSet { needsDisplay = true } }
    var picks: [CGRect] = [] { didSet { needsDisplay = true } }
    var fraction = OverlayView.centre { didSet { needsDisplay = true } }
    var origin = CGPoint.zero
    static let centre = CGPoint(x: 0.5, y: 0.5)

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.monospacedSystemFont(ofSize: Settings.labelSize, weight: .bold)
        for pick in picks {
            NSColor.systemGreen.withAlphaComponent(0.4).setFill()
            pick.offsetBy(dx: -origin.x, dy: -origin.y).fill(using: .sourceOver)
        }
        for hint in hints where hint.label.hasPrefix(typed) {
            let box = hint.box.offsetBy(dx: -origin.x, dy: -origin.y)
            NSColor.systemOrange.withAlphaComponent(0.6).setStroke()
            NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()

            if fraction != Self.centre {
                let point = targetPoint(in: box, at: fraction)
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)).fill()
            }

            let text = NSMutableAttributedString(string: hint.label.uppercased(),
                                                 attributes: [.font: font, .foregroundColor: NSColor.black])
            text.addAttribute(.foregroundColor, value: NSColor.black.withAlphaComponent(0.35),
                              range: NSRange(location: 0, length: typed.count))
            drawTag(text, at: CGPoint(x: box.minX - 6, y: box.midY - (text.size().height + 3) / 2), padding: 3,
                    fill: NSColor(red: 1, green: 0.84, blue: 0.25, alpha: 0.95))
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
            hints.filter { $0.box.offsetBy(dx: -origin.x, dy: -origin.y).intersects(frame) }.count
        }
        drawTag(text, at: (hidden(top) < hidden(bottom) ? top : bottom).origin, padding: 10,
                fill: NSColor.black.withAlphaComponent(0.88))
    }

    /// Every tool with its number, the chosen one highlighted, above the status line.
    private func toolBar() -> NSAttributedString {
        let yellow = NSColor(red: 1, green: 0.84, blue: 0.25, alpha: 1)
        let text = NSMutableAttributedString()
        func add(_ string: String, _ colour: NSColor, _ weight: NSFont.Weight, on background: NSColor = .clear) {
            text.append(NSAttributedString(string: string, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: colour, .backgroundColor: background,
            ]))
        }
        for item in Tool.allCases where showTools {
            if item == tool {
                add(" \(item.rawValue) \(item.name) ", .black, .bold, on: yellow)
            } else {
                add(" \(item.rawValue)", yellow, .bold)
                add(" \(item.name) ", .white, .regular)
            }
            add("  ", .white, .regular)
        }
        add((showTools ? "\n" : "") + status, .white, .medium)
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

func makeOverlayWindow(view: OverlayView) -> NSPanel {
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
