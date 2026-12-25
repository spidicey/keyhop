import AppKit
import Carbon.HIToolbox
import KeyhopCore
import Vision

/// Copies or cuts the text of several picked items and puts it on the clipboard, one item per line.
enum PickedText {
    private enum Place { case text, control, unknown }

    /// macOS spends about half a minute preparing text recognition the first time a new version of the app uses it.
    /// Doing that in the background at launch keeps the first copy fast.
    static func warmUp() {
        DispatchQueue.global(qos: .utility).async {
            guard let blank = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage() else { return }
            _ = try? recognise(blank)
        }
    }

    /// With `ends`, the boxes are the lines of one text between two words, and are taken in one go where the app allows it.
    static func take(_ boxes: [CGRect], ends: (from: CGRect, to: CGRect)? = nil, cut: Bool, on display: CGDirectDisplayID) async {
        var texts = await withCheckedContinuation { done in
            Mouse.queue.async { done.resume(returning: ends == nil ? select(boxes, cut: cut) : [:]) }
        }
        if let ends {
            let text = await withCheckedContinuation { done in
                Mouse.queue.async { done.resume(returning: grab(from: ends.from, to: ends.to, cut: cut)) }
            }
            if let text {
                await MainActor.run {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    let count = text.split(whereSeparator: \.isWhitespace).count
                    Toast.show("\(cut ? "Cut" : "Copied") \(count) \(count == 1 ? "word" : "words")")
                }
                return
            }
        }
        if !cut {
            for (i, box) in boxes.enumerated() where texts[i] == nil { texts[i] = reportedText(of: box) }
        }
        let selected = texts.count
        let clipboard = NSPasteboard.general.changeCount
        if !cut, selected < boxes.count {
            let notice = Task { @MainActor in
                try await Task.sleep(for: .milliseconds(400))
                Toast.show("Reading text from the screen…")
            }
            defer { notice.cancel() }
            for (i, box) in boxes.enumerated() where texts[i] == nil {
                for _ in 0..<2 where texts[i] == nil { // the first try can fail while macOS is still preparing
                    do { texts[i] = try await read(box, on: display) } catch { NSLog("Keyhop could not read text: \(error)") }
                }
            }
        }
        let found = boxes.indices.compactMap { texts[$0] }
        let readFromScreen = found.count > selected
        await MainActor.run {
            guard !found.isEmpty else {
                Toast.show(cut ? "Nothing was cut: this text can't be edited" : "No text found to copy")
                return
            }
            guard NSPasteboard.general.changeCount == clipboard else {
                Toast.show("Not copied: the clipboard changed while reading the screen")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(found.joined(separator: "\n"), forType: .string)
            let count = found.count == boxes.count ? "\(found.count)" : "\(found.count) of \(boxes.count)"
            Toast.show("\(cut ? "Cut" : "Copied") \(count) \(boxes.count == 1 ? "item" : "items")"
                + (readFromScreen ? "  ·  read from the screen, so check the spelling" : ""))
        }
    }

    enum Edit { case select, replace, delete }

    /// Selects the text from one item to another, then leaves it selected, pastes over it or deletes it. Use from `Mouse.queue`.
    /// Returns a message if it could not.
    static func change(from: CGRect, to: CGRect, _ edit: Edit) -> String? {
        let place = place(from: from, to: to)
        guard place != .control else { return "This isn't text that can be selected" }
        let ends = textSelection(from: from, to: to)
        Mouse.selectText(from: ends.start, to: ends.end)
        usleep(50_000)
        if edit == .select { return nil }
        // Without a selection these would hit the wrong text, so be sure there is one.
        guard place == .text || selectedText() != nil else {
            return "Nothing was changed: this app doesn't show Keyhop what is selected"
        }
        edit == .replace ? Mouse.pressCommand(kVK_ANSI_V) : Mouse.press(kVK_Delete)
        return nil
    }

    /// Clicks at `point` and pastes there. Use from `Mouse.queue`. Returns a message if it could not.
    static func paste(at point: CGPoint) -> String? {
        guard place(at: point) != .control else { return "There is nowhere to paste here" }
        Mouse.use(.left, at: point)
        usleep(100_000)
        Mouse.pressCommand(kVK_ANSI_V)
        return nil
    }

    /// Selects each item in the app and presses ⌘C or ⌘X, for the app's exact text.
    private static func select(_ boxes: [CGRect], cut: Bool) -> [Int: String] {
        var texts: [Int: String] = [:]
        // Last item first, so that cutting does not move the ones still to come.
        let order = boxes.indices.sorted { (boxes[$0].midY, boxes[$0].minX) > (boxes[$1].midY, boxes[$1].minX) }
        for i in order { texts[i] = grab(from: boxes[i], to: boxes[i], cut: cut) }
        return texts
    }

    /// Selects from one item to another and takes the app's own text. Nil if that is not possible.
    private static func grab(from: CGRect, to: CGRect, cut: Bool) -> String? {
        // Dragging over a button would press it. Copying has a safe fallback, so there it must surely be text.
        let place = place(from: from, to: to)
        guard place == .text || (cut && place == .unknown) else { return nil }
        let ends = textSelection(from: from, to: to)
        Mouse.selectText(from: ends.start, to: ends.end)
        usleep(50_000)
        // Asking the app avoids the prompt macOS shows when an app reads the clipboard.
        let text = selectedText()
        if text != nil, !cut { return text }
        let before = NSPasteboard.general.changeCount
        Mouse.pressCommand(cut ? kVK_ANSI_X : kVK_ANSI_C)
        for _ in 0..<30 where NSPasteboard.general.changeCount == before { usleep(10_000) }
        guard NSPasteboard.general.changeCount != before else { return nil }
        return text ?? NSPasteboard.general.string(forType: .string)
    }

    private static func place(from: CGRect, to: CGRect) -> Place {
        let ends = [from, to].map { place(at: CGPoint(x: $0.midX, y: $0.midY)) }
        return ends.contains(.control) ? .control : ends.contains(.unknown) ? .unknown : .text
    }

    private static func selectedText() -> String? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.5)
        var focused: CFTypeRef?, text: CFTypeRef?
        guard AXUIElementCopyAttributeValue(everything, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
              AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &text) == .success,
              let text = text as? String, !text.isEmpty else { return nil }
        return text
    }

    private static func element(at point: CGPoint) -> AXUIElement? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.5)
        var element: AXUIElement?
        AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &element)
        return element
    }

    /// The text a button, title or link reports about itself. Nil for anything much bigger than the item, such as a whole page.
    private static func reportedText(of box: CGRect) -> String? {
        guard let element = element(at: CGPoint(x: box.midX, y: box.midY)) else { return nil }
        var raw: CFTypeRef?, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &raw) == .success, let raw,
              CFGetTypeID(raw) == AXValueGetTypeID(), AXValueGetValue(raw as! AXValue, .cgSize, &size),
              size.height <= box.height + 30, size.width <= box.width + 60 else { return nil }
        for name in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
            if let text = value as? String, !text.isEmpty { return text }
        }
        return nil
    }

    private static func place(at point: CGPoint) -> Place {
        // Dragging a file's name would move the file.
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" { return .control }
        guard let element = element(at: point) else { return .unknown }
        var parent: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent)
        let parentRole = parent.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? role(of: $0 as! AXUIElement) : nil }
        let controls: Set<String> = [
            "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXMenuItem", "AXMenuBarItem",
            "AXCell", "AXRow", "AXSlider", "AXImage", "AXTabGroup", "AXToolbar", "AXWindow",
        ]
        let role = role(of: element) ?? ""
        if controls.contains(role) || controls.contains(parentRole ?? "") { return .control }
        return ["AXTextArea", "AXTextField", "AXComboBox", "AXStaticText"].contains(role) ? .text : .unknown
    }

    private static func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        return value as? String
    }

    /// Reads the item from the screen, for text the app won't let you select.
    private static func read(_ box: CGRect, on display: CGDirectDisplayID) async throws -> String? {
        let area = box.insetBy(dx: -8, dy: -6).intersection(CGDisplayBounds(display)).integral
        return try recognise(try await capture(area, on: display, scale: 3))
    }

    private static func recognise(_ image: CGImage) throws -> String? {
        let request = VNRecognizeTextRequest()
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }
}

/// A short message near the bottom of the screen that fades by itself.
enum Toast {
    static func show(_ message: String) {
        guard let screen = NSScreen.main else { return }
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 32, height: label.frame.height + 20)
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.88).cgColor
        view.layer?.cornerRadius = 8
        label.setFrameOrigin(CGPoint(x: 16, y: 10))
        view.addSubview(label)
        let window = makeOverlayWindow(view: view)
        window.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + 90, width: size.width, height: size.height),
                        display: true)
        window.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { window.orderOut(nil) }
    }
}
