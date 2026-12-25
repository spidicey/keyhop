import AppKit

/// A ring that expands and fades at a point, to show where a pick or click landed.
enum Ring {
    private static let size: CGFloat = 90, duration = 0.35

    /// `point` is in global points with a top-left origin.
    static func show(at point: CGPoint) {
        guard let mainScreen = NSScreen.screens.first else { return }
        let view = NSView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        let window = makeOverlayWindow(view: view)
        window.setFrame(CGRect(x: point.x - size / 2, y: mainScreen.frame.height - point.y - size / 2, width: size, height: size),
                        display: false)

        let ring = CAShapeLayer()
        ring.frame = view.bounds
        ring.path = CGPath(ellipseIn: view.bounds.insetBy(dx: 4, dy: 4), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = OverlayView.accent.cgColor
        ring.lineWidth = 3
        ring.opacity = 0
        view.layer?.addSublayer(ring)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        ring.add(fade, forKey: nil)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.2
            grow.toValue = 1
            grow.duration = duration
            grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.add(grow, forKey: nil)
        }
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { window.orderOut(nil) }
    }
}
