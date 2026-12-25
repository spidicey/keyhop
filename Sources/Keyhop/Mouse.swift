import AppKit
import KeyhopCore

/// The number is the key that selects the tool.
enum Tool: Int, CaseIterable {
    case left = 1, right, double, middle, drag, selectText, move, commandClick

    var name: String {
        switch self {
        case .left: "Left click"
        case .right: "Right click"
        case .double: "Double-click"
        case .middle: "Middle click"
        case .drag: "Drag"
        case .selectText: "Select text"
        case .move: "Move pointer"
        case .commandClick: "⌘ click"
        }
    }

    /// Drag and text selection go from one label to another.
    var needsTwo: Bool { self == .drag || self == .selectText }
}

/// Sends mouse events. Use from `Mouse.queue`: drags need pauses that must not block the main thread.
enum Mouse {
    static let queue = DispatchQueue(label: "keyhop.mouse", qos: .userInteractive)
    /// Marks our own events, so the key tap can tell them from the user's mouse.
    static let tag: Int64 = 0x4B484F50

    private static func post(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton = .left,
                             count: Int = 0, flags: CGEventFlags = []) {
        let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                            mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        event?.setIntegerValueField(.eventSourceUserData, value: tag)
        event?.flags = flags // set even when empty: a Ctrl key still held would make this a right-click
        event?.post(tap: .cghidEventTap)
    }

    static func use(_ tool: Tool, at point: CGPoint) {
        post(.mouseMoved, point)
        switch tool {
        case .right:
            post(.rightMouseDown, point, .right, count: 1)
            post(.rightMouseUp, point, .right, count: 1)
        case .middle:
            post(.otherMouseDown, point, .center, count: 1)
            post(.otherMouseUp, point, .center, count: 1)
        case .left, .double, .commandClick:
            let flags: CGEventFlags = tool == .commandClick ? .maskCommand : []
            for count in 1...(tool == .double ? 2 : 1) {
                post(.leftMouseDown, point, count: count, flags: flags)
                post(.leftMouseUp, point, count: count, flags: flags)
            }
        case .move, .drag, .selectText: break
        }
    }

    /// Turns the click just made at `point` into a double-click.
    static func clickAgain(at point: CGPoint) {
        post(.leftMouseDown, point, count: 2)
        post(.leftMouseUp, point, count: 2)
    }

    static func selectText(from start: CGPoint, to end: CGPoint) {
        // Clear any selection first: pressing on selected text would move it instead.
        use(.left, at: start)
        usleep(100_000)
        drag(from: start, to: end, settle: 40_000)
    }

    // shortcut: assumes C, X and V sit where QWERTY has them, look the key up in the layout if someone uses Dvorak etc.
    static func pressCommand(_ key: Int) { press(key, flags: .maskCommand) }

    static func press(_ key: Int, flags: CGEventFlags = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(key), keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// `settle` is how long to hold still before letting go, so a drop target can react.
    static func drag(from start: CGPoint, to end: CGPoint, settle: useconds_t = 200_000) {
        post(.mouseMoved, start)
        usleep(50_000)
        post(.leftMouseDown, start, count: 1)
        usleep(150_000) // apps ignore drags that start too fast
        for step in 1...20 {
            let t = CGFloat(step) / 20
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t), count: 1)
            usleep(12_000)
        }
        usleep(settle)
        post(.leftMouseUp, end, count: 1)
    }

    /// Glides for about a third of a second, so the eye can follow the page.
    static func scroll(_ pixels: CGFloat, in area: CGRect) {
        scroll(steps: scrollSteps(total: Int(pixels), count: 40), in: area)
    }

    static func scroll(steps: [Int], sideways: Bool = false, in area: CGRect) {
        if let pointer = CGEvent(source: nil)?.location, !area.contains(pointer) {
            post(.mouseMoved, CGPoint(x: area.midX, y: area.midY))
            usleep(20_000)
        }
        for step in steps {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                wheel1: sideways ? 0 : Int32(step), wheel2: sideways ? Int32(step) : 0, wheel3: 0)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
            usleep(8_000) // about one frame at 120 Hz
        }
    }

    enum PinchPhase: Int64 { case began = 1, changed = 2, ended = 4 }

    /// One moment of a trackpad pinch at the pointer. A pinch is one `began`, any number of `changed` and one `ended`.
    // shortcut: macOS has no public way to send a pinch, so these are undocumented field numbers; check them if zooming stops after an update.
    static func pinch(_ phase: PinchPhase, by amount: Double = 0) {
        let event = CGEvent(source: nil)
        for (field, value) in [(55, 29), (110, 8), (132, phase.rawValue)] as [(UInt32, Int64)] { // a gesture, of the zoom kind
            CGEventField(rawValue: field).map { event?.setIntegerValueField($0, value: value) }
        }
        CGEventField(rawValue: 113).map { event?.setDoubleValueField($0, value: amount) }
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
}
