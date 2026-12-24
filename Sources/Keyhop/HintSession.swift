import AppKit
import Carbon.HIToolbox
import KeyhopCore

/// One round of hints: from the hotkey until a click or cancel. Runs on the main thread.
final class HintSession {
    private enum Mode: String { case vision = "Vision", accessibility = "Accessibility", grid = "Grid" }

    private let view = OverlayView()
    private lazy var window = makeOverlayWindow(view: view)
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var target: Target?
    private var mode = Mode.vision
    private var wholeScreen = false
    private var kind = ClickKind.left
    private var scan = 0 // bumped on every change, so late results are ignored

    func toggle() {
        tap == nil ? start() : stop()
    }

    private func start() {
        guard AXIsProcessTrusted(), let target = currentTarget(), installTap() else {
            requestAccessibility()
            return
        }
        self.target = target
        mode = .vision
        wholeScreen = target.window == nil
        kind = .left
        view.origin = CGDisplayBounds(target.display).origin
        window.setFrame(target.screen.frame, display: false)
        refresh()
        window.orderFrontRegardless()
    }

    private func stop() {
        scan += 1
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        tapSource = nil
        view.hints = []
        window.orderOut(nil)
    }

    // MARK: Finding targets

    private func refresh() {
        guard let target else { return }
        scan += 1
        let current = scan
        view.hints = []
        view.typed = ""

        let screenArea = CGDisplayBounds(target.display)
        // Accessibility only covers the front window.
        let windowOnly = !wholeScreen || mode == .accessibility
        let area = (windowOnly ? target.window?.intersection(screenArea) : nil)?.integral ?? screenArea

        switch mode {
        case .grid:
            show(gridBoxes(in: area, spacing: 70))
        case .accessibility:
            showStatus("Looking…")
            DispatchQueue.global(qos: .userInteractive).async {
                let boxes = mergeBoxes(accessibilityBoxes(pid: target.pid, in: area))
                DispatchQueue.main.async { if current == self.scan { self.show(boxes) } }
            }
        case .vision:
            guard CGPreflightScreenCaptureAccess() else {
                CGRequestScreenCaptureAccess()
                view.status = "Keyhop needs Screen Recording permission, then a restart.   [ accessibility   ; grid   Esc cancel"
                return
            }
            Task.detached(priority: .userInitiated) {
                let result: Result<[CGRect], Error>
                do {
                    let image = try await capture(area, on: target.display)
                    result = .success(mergeBoxes(detectBoxes(in: image, size: area.size))
                        .map { $0.offsetBy(dx: area.minX, dy: area.minY) })
                } catch { result = .failure(error) }
                await MainActor.run {
                    guard current == self.scan else { return }
                    switch result {
                    case .success(let boxes): self.show(boxes)
                    case .failure(let error): self.view.status = "Could not read the screen: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func show(_ boxes: [CGRect]) {
        view.hints = zip(makeLabels(boxes.count), boxes).map { Hint(label: $0, box: $1) }
        showStatus(boxes.isEmpty ? "Nothing found" : nil)
    }

    private func showStatus(_ note: String? = nil) {
        let range = mode == .accessibility || !wholeScreen ? "Window" : "Screen"
        view.status = [note, kind.rawValue, mode.rawValue, range].compactMap { $0 }.joined(separator: "  ·  ")
    }

    // MARK: Keys

    /// Returns true if the key was for us and must not reach the app underneath.
    private func handle(_ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
        if !event.flags.intersection([.maskCommand, .maskAlternate]).isEmpty {
            stop()
            return false
        }
        switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
        case kVK_Escape, kVK_Return: stop()
        case kVK_Tab: if target?.window != nil { wholeScreen.toggle(); refresh() }
        case kVK_ANSI_LeftBracket: mode = mode == .accessibility ? .vision : .accessibility; refresh()
        case kVK_ANSI_Semicolon: mode = mode == .grid ? .vision : .grid; refresh()
        case kVK_ANSI_1: kind = .left; showStatus()
        case kVK_ANSI_2: kind = .right; showStatus()
        case kVK_ANSI_3: kind = .double; showStatus()
        case kVK_Delete: view.typed = String(view.typed.dropLast())
        default: type(event)
        }
        return true
    }

    private func type(_ event: CGEvent) {
        // shortcut: labels need a Latin keyboard layout, translate key codes if someone uses Cyrillic etc.
        guard let letter = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased(), !letter.isEmpty else { return }
        let typed = view.typed + letter
        if let hint = view.hints.first(where: { $0.label == typed }) {
            let point = CGPoint(x: hint.box.midX, y: hint.box.midY), kind = kind
            stop()
            click(point, kind)
        } else if view.hints.contains(where: { $0.label.hasPrefix(typed) }) {
            view.typed = typed
        }
    }

    /// A tap reads keys without taking focus, so open menus and popovers stay open.
    private func installTap() -> Bool {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let session = Unmanaged<HintSession>.fromOpaque(info!).takeUnretainedValue()
            switch type {
            case .keyDown:
                return session.handle(event) ? nil : Unmanaged.passUnretained(event)
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let tap = session.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            default:
                session.stop() // the user reached for the mouse
            }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        return true
    }
}

func requestAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
}
