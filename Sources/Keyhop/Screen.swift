import AppKit
import ScreenCaptureKit

struct AppWindow: Equatable {
    let pid: pid_t
    let frame: CGRect // global points, top-left origin
}

struct Target {
    let window: AppWindow?
    let screen: NSScreen
    let display: CGDirectDisplayID
}

private func displayID(of screen: NSScreen) -> CGDirectDisplayID {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
}

/// Ordinary windows of all apps, front to back.
func openWindows() -> [AppWindow] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    return (list ?? []).compactMap { info in
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, info[kCGWindowLayer as String] as? Int == 0,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 50, frame.height > 50 else { return nil }
        return AppWindow(pid: pid, frame: frame)
    }
}

func frontWindow() -> AppWindow? {
    let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
    return openWindows().first { $0.pid == pid }
}

/// `window` and the display it is mostly on, or the display under the mouse if there is no window.
func makeTarget(for window: AppWindow?) -> Target? {
    let point = window.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? CGEvent(source: nil)?.location ?? .zero
    let screens = NSScreen.screens
    guard let screen = screens.first(where: { CGDisplayBounds(displayID(of: $0)).contains(point) }) ?? screens.first
    else { return nil }
    return Target(window: window, screen: screen, display: displayID(of: screen))
}

func bringToFront(_ window: AppWindow) {
    let app = AXUIElementCreateApplication(window.pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    let match = (value as? [AXUIElement])?.first { element in
        var raw: CFTypeRef?, position = CGPoint.zero
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID(), AXValueGetValue(raw as! AXValue, .cgPoint, &position)
        else { return false }
        return abs(position.x - window.frame.minX) < 2 && abs(position.y - window.frame.minY) < 2
    }
    if let match { AXUIElementPerformAction(match, kAXRaiseAction as CFString) }
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
}

/// Captures `area` (global points). One pixel per point is all detection needs; reading text needs more.
func capture(_ area: CGRect, on displayID: CGDirectDisplayID, scale: CGFloat = 1) async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == displayID }) else { throw CocoaError(.fileNoSuchFile) }
    let origin = CGDisplayBounds(displayID).origin
    let config = SCStreamConfiguration()
    config.sourceRect = area.offsetBy(dx: -origin.x, dy: -origin.y)
    config.width = Int(area.width * scale)
    config.height = Int(area.height * scale)
    config.showsCursor = false
    // Leave out our own overlay, which is on screen when switching modes, but not the Settings window.
    let overlays = content.windows.filter { $0.owningApplication?.processID == getpid() && $0.windowLayer > 0 }
    let filter = SCContentFilter(display: display, excludingWindows: overlays)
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
