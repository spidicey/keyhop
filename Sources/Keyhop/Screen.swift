import AppKit
import ScreenCaptureKit

enum ClickKind: String {
    case left = "Left click", right = "Right click", double = "Double-click"
}

struct Target {
    let pid: pid_t
    let window: CGRect? // global points, top-left origin
    let screen: NSScreen
    let display: CGDirectDisplayID
}

private func displayID(of screen: NSScreen) -> CGDirectDisplayID {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
}

/// The front window and the display it is mostly on, or the display under the mouse if there is no window.
func currentTarget() -> Target? {
    let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    let window = (list ?? []).lazy.compactMap { info -> CGRect? in
        guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 50, rect.height > 50 else { return nil }
        return rect
    }.first
    let point = window.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGEvent(source: nil)?.location ?? .zero
    let screens = NSScreen.screens
    guard let screen = screens.first(where: { CGDisplayBounds(displayID(of: $0)).contains(point) }) ?? screens.first
    else { return nil }
    return Target(pid: pid, window: window, screen: screen, display: displayID(of: screen))
}

/// Captures `area` (global points) at one pixel per point, which is all detection needs.
func capture(_ area: CGRect, on displayID: CGDirectDisplayID) async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw CocoaError(.fileNoSuchFile) }
    let origin = CGDisplayBounds(displayID).origin
    let config = SCStreamConfiguration()
    config.sourceRect = area.offsetBy(dx: -origin.x, dy: -origin.y)
    config.width = Int(area.width)
    config.height = Int(area.height)
    config.showsCursor = false
    // Leave out our own overlay, which is on screen when switching modes.
    let own = content.applications.filter { $0.processID == getpid() }
    let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
}

/// Boxes of controls that the app reports through the accessibility API.
func accessibilityBoxes(pid: pid_t, in area: CGRect) -> [CGRect] {
    let clickable: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField",
        "AXTextArea", "AXComboBox", "AXSlider", "AXIncrementor", "AXDisclosureTriangle", "AXMenuItem", "AXCell",
    ]
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    // Electron apps only build their accessibility tree when asked.
    AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var root: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &root) == .success,
          let root, CFGetTypeID(root) == AXUIElementGetTypeID() else { return [] }

    let names = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
    let deadline = Date().addingTimeInterval(2) // shortcut: slow apps give partial results, raise if items go missing
    var queue = [root as! AXUIElement], next = 0, boxes: [CGRect] = []
    while next < queue.count, Date() < deadline {
        let element = queue[next]
        next += 1
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names, [], &raw) == .success,
              let values = raw as? [AnyObject], values.count == 4 else { continue }
        var position = CGPoint.zero, size = CGSize.zero
        if CFGetTypeID(values[1]) == AXValueGetTypeID(), CFGetTypeID(values[2]) == AXValueGetTypeID(),
           AXValueGetValue(values[1] as! AXValue, .cgPoint, &position), AXValueGetValue(values[2] as! AXValue, .cgSize, &size) {
            let visible = CGRect(origin: position, size: size).intersection(area)
            if let role = values[0] as? String, clickable.contains(role), visible.width >= 5, visible.height >= 5 {
                boxes.append(visible)
            }
        }
        if let children = values[3] as? [AXUIElement] { queue += children }
    }
    return boxes
}

func click(_ point: CGPoint, _ kind: ClickKind) {
    let source = CGEventSource(stateID: .hidSystemState)
    func post(_ type: CGEventType, _ button: CGMouseButton, count: Int64 = 0) {
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: count)
        event?.flags = [] // a Ctrl key that is still held would turn this into a right-click
        event?.post(tap: .cghidEventTap)
    }
    post(.mouseMoved, .left)
    switch kind {
    case .right:
        post(.rightMouseDown, .right, count: 1)
        post(.rightMouseUp, .right, count: 1)
    case .left, .double:
        for count in 1...(kind == .double ? 2 : 1) {
            post(.leftMouseDown, .left, count: Int64(count))
            post(.leftMouseUp, .left, count: Int64(count))
        }
    }
}
