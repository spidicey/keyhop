import AppKit
import Carbon.HIToolbox
import KeyhopCore

/// One round of hints: from the hotkey until a click or cancel. Runs on the main thread.
final class HintSession {
    enum Mode: String, CaseIterable { case vision = "Vision", accessibility = "Accessibility", grid = "Grid" }

    private enum Selection { case single, dual, multi, path }

    private let view = OverlayView()
    private lazy var window = makeOverlayWindow(view: view)
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    /// The key being handled. If it closes Keyhop while held down, its repeats must not reach the app: ⌫ would delete more.
    private var closingKey: Int?
    private var isDraining = false
    private var target: Target?
    private var mode = Mode.vision
    private var wholeScreen = false
    private var tool = Tool.left
    private var selection = Selection.single
    private var sticky = false
    private var everyWord = false // label single words instead of chunks
    /// Many labels or a path: pick first, then choose what to do with the picks.
    private var pickingSeveral: Bool { selection == .multi || selection == .path }
    private var showHelp = false
    private var overlapping: [AppWindow] = [] // for cycling with Shift+Q and Shift+E
    /// What the last scan found: every word, and words joined into phrases. The same unless reading the screen.
    private var words: [CGRect] = [], phrases: [CGRect] = []
    /// Set after the pointer moved to a label: what it landed on. Keys then fine-tune the pointer or click.
    private var landed: CGRect?
    /// The text being picked: one end stays, keys and labels move the other. Nothing in the app changes until an action.
    private var stretch: (fixed: CGRect, end: CGRect)?
    /// While scrolling or zooming. The keys that are down, and what each one starts.
    private var moving = false
    private var steps = 0 // bumped on every step through text, so an older key's timer is ignored
    private var held = HeldKeys(), starts: [Int: (Int) -> Void] = [:]
    /// Not empty while choosing a panel to scroll or scrolling one. `panel` is the chosen one.
    private var panels: [CGRect] = [], panel: Int?
    /// How the panel looked when it last stood still, to notice when it does not move.
    private var panelImage: CGImage?
    /// Just clicked with Enter: a second Enter within this many seconds makes it a double-click.
    private var awaitsSecondEnter = false
    private static let secondEnterTime = 0.4
    private var scan = 0 // bumped on every change, so late results are ignored

    func toggle() {
        let wantsLabels = tap == nil || awaitsSecondEnter || isDraining
        stop()
        if wantsLabels { start() }
    }

    private func start() {
        removeTap() // it may still be draining
        guard AXIsProcessTrusted(), let target = makeTarget(for: frontWindow()), installTap() else {
            requestAccessibility()
            return
        }
        mode = Settings.mode
        wholeScreen = Settings.wholeScreen || target.window == nil
        tool = Settings.tool
        selection = .single
        everyWord = Settings.everyWord
        sticky = false
        showHelp = false
        overlapping = []
        view.fraction = OverlayView.centre
        aim(at: target)
        window.orderFrontRegardless()
    }

    private func aim(at target: Target) {
        self.target = target
        view.picks = []
        view.origin = CGDisplayBounds(target.display).origin
        window.setFrame(target.screen.frame, display: false)
        refresh()
    }

    private func stop() {
        hide()
        awaitsSecondEnter = false
        isDraining = true
        drain()
    }

    /// Listens on only to swallow repeats of the key that closed Keyhop, until it is up.
    private func drain() {
        guard isDraining else { return }
        guard let closingKey, CGEventSource.keyState(.hidSystemState, key: CGKeyCode(closingKey)) else { return removeTap() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.drain() }
    }

    private func removeTap() {
        isDraining = false
        closingKey = nil
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        tapSource = nil
    }

    /// Takes everything off the screen but keeps listening for keys.
    private func hide() {
        scan += 1
        leavePanels()
        view.hints = []
        view.picks = []
        view.bar = nil
        landed = nil
        stretch = nil
        window.orderOut(nil)
    }

    // MARK: Finding targets

    private var area: CGRect {
        guard let target else { return .zero }
        let screenArea = CGDisplayBounds(target.display)
        // Accessibility only covers the front window.
        let windowOnly = !wholeScreen || mode == .accessibility
        return (windowOnly ? target.window?.frame.intersection(screenArea) : nil)?.integral ?? screenArea
    }

    private func refresh() {
        guard let target else { return }
        let area = area
        scan += 1
        let current = scan
        leavePanels()
        view.hints = []
        view.typed = ""

        switch mode {
        case .grid:
            let cells = gridBoxes(in: area, spacing: 70)
            show(cells, cells)
        case .accessibility:
            showStatus("Looking…")
            DispatchQueue.global(qos: .userInteractive).async {
                let boxes = mergeBoxes(target.window.map { accessibilityBoxes(pid: $0.pid, in: area) } ?? [])
                DispatchQueue.main.async { if current == self.scan { self.show(boxes, boxes) } }
            }
        case .vision:
            guard canReadScreen() else { return }
            if view.bar != nil { showStatus() } // at first, wait for the labels to know where the bar fits
            let windows = openWindows().map(\.frame)
            Task.detached(priority: .userInitiated) {
                let result: Result<(words: [CGRect], phrases: [CGRect]), Error>
                do { result = .success(try await Self.find(in: area, on: target.display, windows: windows)) } catch { result = .failure(error) }
                await MainActor.run {
                    guard current == self.scan else { return }
                    switch result {
                    case .success(let found): self.show(found.words, found.phrases)
                    case .failure(let error): self.showMessage("Could not read the screen: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private static func find(in area: CGRect, on display: CGDirectDisplayID, windows: [CGRect]) async throws -> (words: [CGRect], phrases: [CGRect]) {
        let image = try await capture(area, on: display)
        let found = detectBoxes(in: image, size: area.size, windows: windows.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) })
            .map { $0.offsetBy(dx: area.minX, dy: area.minY) }
        return (mergeBoxes(joinPunctuation(found)), mergeBoxes(groupWords(found)))
    }

    private func canReadScreen() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        showMessage("Keyhop needs Screen Recording permission, then a restart.   [ accessibility   ; grid   Esc cancel")
        return false
    }

    private func show(_ words: [CGRect], _ phrases: [CGRect]) {
        self.words = words
        self.phrases = phrases
        label()
        showStatus(words.isEmpty ? "Nothing found" : nil)
    }

    /// Selecting text needs a label on every word; everything else reads better with fewer.
    private func label() {
        let boxes = usesWords ? words : phrases
        view.typed = ""
        view.centred = mode == .grid
        view.hints = zip(makeLabels(boxes.count, letters: Settings.letters), boxes).map { Hint(label: $0, box: $1) }
    }

    private var usesWords: Bool { everyWord || tool == .selectText }

    private func toggleWords() {
        everyWord.toggle()
        if !view.hints.isEmpty { label() }
        showStatus()
    }

    /// Steps through the layers of crowded labels, then back to all of them.
    private func revealNext() {
        guard view.partCount > 1 else { return showStatus("Nothing is hidden") }
        let next = (view.part ?? -1) + 1
        view.part = next < view.partCount ? next : nil
        showStatus()
    }

    private func showMessage(_ message: String) {
        view.bar = OverlayView.Bar(status: message, mustBeFull: true)
    }

    private func showStatus(_ note: String? = nil) {
        let range = mode == .accessibility || !wholeScreen ? "Window" : "Screen"
        let count = view.picks.count
        var step = "", short = "" // the same thing, for the full bar and for the small one
        if tool.needsTwo {
            step = count == 0 ? "Pick the start" : "Start picked, now pick the end"
            short = count == 0 ? "pick the start" : "pick the end"
        } else {
            switch selection {
            case .single: break
            case .dual:
                step = "Two labels  ·  \(count) of 2 picked"
                short = "\(count) of 2 picked"
            case .multi:
                step = "Multi-select  ·  " + (count == 0 ? "type labels to pick items" : "\(count) picked, now choose what to do")
                short = count == 0 ? "pick items" : "\(count) picked  ·  ↩ click"
            case .path:
                let items = boxesAlong(view.picks, in: view.hints.map(\.box)).count
                step = "Path  ·  " + (count < 2 ? "pick where it starts and ends" : "\(items) items, now choose what to do")
                short = count < 2 ? "pick start and end" : "\(items) items  ·  ↩ click"
            }
        }
        view.marksPath = selection == .path && !tool.needsTwo
        func line(_ parts: [String?]) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ") }
        let part = view.part.map { "Part \($0 + 1) of \(view.partCount)" }
        let showsTools = Settings.showKeys || showHelp

        var bar = OverlayView.Bar()
        if pickingSeveral {
            bar.tools = Self.actions.map { ($0.0, $0.1, false) }
        } else if showsTools {
            bar.tools = Tool.allCases.map { ("\($0.rawValue)", $0.name, $0 == tool) } + [("9", "Scroll", false)]
        }
        bar.status = line([note, part.map { $0 + "  ·  ` for the next" }, step, sticky ? "Sticky" : "",
                           mode == .vision ? (usesWords ? "Words" : "Chunks") : mode.rawValue, range])
        bar.tips = showHelp ? Self.help : pickingSeveral ? Self.pickingTips : showsTools ? Self.tips : ""
        bar.short = line([note, part, short, "/ keys"])
        bar.mustBeFull = showHelp
        view.bar = bar
    }

    /// After the pointer moved to a label.
    private func showLanded() {
        view.bar = OverlayView.Bar(tools: Self.landedActions.map { ($0.0, $0.1, false) }, status: Self.landedStatus,
                                   tips: "+ −  zoom     Any other key closes Keyhop", short: "↩ click  ·  ⌘C copy  ·  ⌘V paste  ·  + − zoom")
    }

    private static let tips = "↩  click at pointer, ↩↩ double     '  words or chunks     `  reveal hidden     ⌃M  pick several     Space  scroll     + −  zoom     Tab  screen     /  all keys"
    private static let actions = [("↩", "Click"), ("2", "Right click"), ("3", "Double-click"), ("8", "⌘ click"),
                                  ("⌘C", "Copy text"), ("⌘X", "Cut text")]
    private static let pickingTips = "'  words or chunks     `  reveal hidden     ⌫  undo last pick     Same label again  unpick     Esc  cancel"
    private static let landedActions = [("↩", "Click"), ("↩↩", "Double-click"), ("2", "Right click"), ("⌘C", "Copy"), ("⌘X", "Cut"),
                                        ("⌘V", "Paste here"), ("⇧⌘V", "Replace"), ("⌫", "Delete"), ("6", "Select more"), ("5", "Drag from here")]
    private static let stretchActions = [("⌘C", "Copy"), ("⌘X", "Cut"), ("⇧⌘V", "Replace"), ("⌫", "Delete"), ("↩", "Just select"), ("Esc", "Cancel")]
    private static let stretchStatus = "Selecting:  ⇧← ⇧→  by word     ⇧↑ ⇧↓  by line     or type the label of the last word"
    private static let landedStatus = "Aim:  ← →  start or end     ⌥← ⌥→  word by word     ⇧1–9  part-way across     ⇧← ⇧→  select more"

    private static let help = """

    ⌃D  click two labels     ⌃M  pick several     ⌃P  pick everything along a path
    Then:  ↩ or 1–4, 8  click them     ⌘C  copy their text     ⌘X  cut their text
    ⌃S  keep labels up after a click
    ↩  click where the pointer is     ↩↩  double-click there
    ← ↑ → ↓  aim at an edge     ⇧1–9  aim part-way across     ⇧0  aim at the centre
    After Move pointer:  ⌥← ⌥→  word by word     ↩ or 1–4, 8  click there     5  drag from there
    Select text:  6 and the first word, or ⇧← ⇧→ ⇧↑ ⇧↓ after Move pointer;  then arrows or a label for the last word
    ⌘C  copy     ⌘X  cut     ⌘V  paste there     ⇧⌘V  replace with the clipboard     ⌫  delete
    Space  scroll down     ⇧Space  scroll up     9  choose a panel, then scroll with H J K L
    + −  zoom where the pointer is, with labels up, after Move pointer or in a panel
    ⇧W ⇧A ⇧S ⇧D  window above, left, below, right
    ⇧Q ⇧E  cycle overlapping windows     ⇧Z  window behind
    '  words or chunks     `  show crowded labels one part at a time
    Tab  window or screen     [  accessibility     ;  grid
    ⌫  undo     ↩  finish     Esc  cancel
    """

    // MARK: Keys

    /// Returns true if the key was for us and must not reach the app underneath.
    private func handle(_ event: CGEvent) -> Bool {
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        // Keys that go on while held are watched in `move` and `step`. Nothing else may happen twice.
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return true }
        if awaitsSecondEnter {
            let isEnter = key == kVK_Return || key == kVK_ANSI_KeypadEnter
            let isPlain = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
            stop()
            guard isEnter, isPlain else { return false }
            Mouse.queue.async {
                if let point = CGEvent(source: nil)?.location { Mouse.clickAgain(at: point) }
            }
            return true
        }
        if Settings.hotkey.matches(event) { // otherwise a ⌘ or ⌥ shortcut would close the labels and reopen them
            let wantsLabels = landed != nil || !panels.isEmpty
            stop()
            if wantsLabels { start() }
            return true
        }
        if pickingSeveral, !view.picks.isEmpty, event.flags.contains(.maskCommand), !event.flags.contains(.maskAlternate),
           let letter = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased(), letter == "c" || letter == "x" {
            takeText(cut: letter == "x")
            return true
        }
        if landed != nil || stretch != nil, event.flags.contains(.maskCommand), event.flags.intersection([.maskAlternate, .maskControl]).isEmpty,
           let letter = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased() {
            switch letter {
            case "c": takeText(cut: false); return true
            case "x": takeText(cut: true); return true
            case "v" where event.flags.contains(.maskShift): change(.replace); return true
            case "v" where landed != nil: pasteAtPointer(); return true
            default: break
            }
        }
        if landed != nil, event.flags.intersection([.maskCommand, .maskAlternate]) == .maskAlternate, key == kVK_LeftArrow || key == kVK_RightArrow {
            hold(key) { self.step($0, while: { CGEventSource.flagsState(.hidSystemState).contains(.maskAlternate) }, self.stepWord) }
            return true
        }
        if !event.flags.intersection([.maskCommand, .maskAlternate]).isEmpty {
            stop()
            return false
        }
        let shift = event.flags.contains(.maskShift), control = event.flags.contains(.maskControl)
        let letter = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased() ?? ""
        if stretch == nil, !control, panels.isEmpty || panel != nil, let step = Self.zoomStep(letter) {
            hold(key) { self.zoom($0, by: step) }
            return true
        }
        if landed != nil { return fineTune(key, shift: shift, control: control) }
        if !panels.isEmpty { return panelKey(key, letter: control ? "" : letter, shift: shift) }
        if stretch != nil { return stretchKey(key, letter: letter, control: control) }

        switch key {
        case kVK_Escape: stop()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if view.picks.isEmpty {
                clickAtPointer(tool == .move || tool.needsTwo ? .left : tool)
            } else {
                selection == .single ? stop() : act()
            }
        case kVK_Tab: if target?.window != nil { wholeScreen.toggle(); refresh() }
        case kVK_ANSI_LeftBracket: mode = mode == .accessibility ? .vision : .accessibility; refresh()
        case kVK_ANSI_Semicolon: mode = mode == .grid ? .vision : .grid; refresh()
        case kVK_ANSI_Quote: toggleWords()
        case kVK_ANSI_Grave: revealNext()
        case _ where key == kVK_ANSI_Slash || letter == "/": // also the number pad's slash
            showHelp.toggle(); showStatus()
        case kVK_Space: hold(shift ? key + Self.shifted : key) { self.scroll($0, up: shift) }
        case kVK_LeftArrow: view.fraction = CGPoint(x: 0, y: 0.5)
        case kVK_RightArrow: view.fraction = CGPoint(x: 1, y: 0.5)
        case kVK_UpArrow: view.fraction = CGPoint(x: 0.5, y: 0)
        case kVK_DownArrow: view.fraction = CGPoint(x: 0.5, y: 1)
        case kVK_Delete:
            if view.typed.isEmpty { _ = view.picks.popLast() } else { view.typed.removeLast() }
            showStatus()
        default:
            if let digit = Self.digits.firstIndex(of: key) {
                if shift {
                    view.fraction = CGPoint(x: digit == 0 ? 0.5 : CGFloat(digit) / 10, y: 0.5)
                } else if digit == 9 {
                    choosePanel()
                } else if let picked = Tool(rawValue: digit), pickingSeveral {
                    if picked == .selectText {
                        toggleWords()
                    } else if !picked.needsTwo, picked != .move, !view.picks.isEmpty {
                        tool = picked
                        act()
                    }
                } else if let picked = Tool(rawValue: digit) {
                    let usedWords = usesWords
                    tool = picked
                    view.picks = []
                    if usesWords != usedWords, !view.hints.isEmpty { label() }
                    showStatus()
                }
            } else if shift {
                switchWindow(letter)
            } else if control {
                switch letter {
                case "d": choose(.dual)
                case "m": choose(.multi)
                case "p": choose(.path)
                case "s": sticky.toggle(); showStatus()
                default: break
                }
            } else {
                type(letter)
            }
        }
        return true
    }

    private static let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
                                 kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// Keys after the pointer landed on a label. Anything else closes Keyhop and goes to the app.
    private func fineTune(_ key: Int, shift: Bool, control: Bool) -> Bool {
        let digit = Self.digits.firstIndex(of: key)
        if shift, Self.arrows.contains(key) {
            startStretch(view.picks[0])
            return stretchKey(key, letter: "", control: false)
        }
        switch key {
        case kVK_Escape: stop()
        case kVK_Return, kVK_ANSI_KeypadEnter: clickAtPointer(.left)
        case kVK_Delete: change(.delete)
        case kVK_LeftArrow, kVK_RightArrow:
            view.fraction = CGPoint(x: key == kVK_RightArrow ? 1 : 0, y: 0.5)
            movePointer()
        case kVK_UpArrow, kVK_DownArrow:
            view.fraction = CGPoint(x: 0.5, y: key == kVK_DownArrow ? 1 : 0)
            movePointer()
        default:
            if let digit, shift {
                view.fraction = CGPoint(x: digit == 0 ? 0.5 : CGFloat(digit) / 10, y: 0.5)
                movePointer()
            } else if digit == 9, !control {
                choosePanel()
            } else if let digit, !control, let picked = Tool(rawValue: digit) {
                if picked == .selectText {
                    startStretch(view.picks[0])
                } else if picked == .drag || picked == .move {
                    tool = picked
                    landed = nil
                    if picked == .move { view.picks = [] } // a drag starts from here
                    view.fraction = OverlayView.centre
                    label()
                    showStatus()
                } else {
                    clickAtPointer(picked)
                }
            } else {
                stop()
                return false
            }
        }
        return true
    }

    private static let arrows = [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]

    private func startStretch(_ box: CGRect) {
        landed = nil
        tool = .selectText // labels every word
        stretch = (nextWord(from: box, forward: true, in: box, words: words), nextWord(from: box, forward: false, in: box, words: words))
        view.fraction = OverlayView.centre
        label()
        showStretch()
    }

    private var stretchLines: [CGRect] {
        stretch.map { highlight(from: $0.fixed, to: $0.end, in: textWords(words)) } ?? []
    }

    private func showStretch() {
        view.picks = stretchLines
        view.bar = OverlayView.Bar(tools: Self.stretchActions.map { ($0.0, $0.1, false) }, status: Self.stretchStatus,
                                   short: "⌘C copy  ·  ⇧→ more  ·  ↩ select")
    }

    /// Keys while stretching. Anything else closes Keyhop and goes to the app.
    private func stretchKey(_ key: Int, letter: String, control: Bool) -> Bool {
        guard let stretch else { return false }
        switch key {
        case kVK_Escape: stop(); return true
        case kVK_Return, kVK_ANSI_KeypadEnter: change(.select); return true
        case kVK_Delete:
            if view.typed.isEmpty { change(.delete) } else { view.typed.removeLast() }
            return true
        case kVK_ANSI_Grave: revealNext(); showStretch(); return true
        case _ where Self.arrows.contains(key): hold(key) { self.step($0, self.stepStretch) }
        default:
            guard !control, view.hints.contains(where: { $0.label.hasPrefix(view.typed + letter) }), !letter.isEmpty else {
                // A letter that starts no label is a slip, not something for the app.
                if !control, letter.count == 1, letter >= "a", letter <= "z" { return true }
                stop()
                return false
            }
            view.typed += letter
            guard let hint = view.hints.first(where: { $0.label == view.typed }) else { return true }
            view.typed = ""
            self.stretch = (stretch.fixed, hint.box)
            showStretch()
        }
        return true
    }

    /// Moves the end of the stretched text one word or line.
    private func stepStretch(_ key: Int) {
        guard let (fixed, end) = stretch else { return }
        let words = textWords(words), next: CGRect?
        switch key {
        case kVK_RightArrow: next = wordAfter(end, in: words)
        case kVK_LeftArrow: next = wordBefore(end, in: words)
        case kVK_DownArrow: next = wordBelow(end, in: words)
        default: next = wordAbove(end, in: words)
        }
        guard let next else { return }
        stretch = (fixed, next)
        showStretch()
    }

    /// Moves the pointer one word along what it landed on.
    private func stepWord(_ key: Int) {
        guard let landed else { return }
        view.picks = [nextWord(from: view.picks[0], forward: key == kVK_RightArrow, in: landed, words: words)]
        view.fraction = OverlayView.centre
        movePointer()
    }

    private func movePointer() {
        let point = targetPoint(in: view.picks[0], at: view.fraction)
        Mouse.queue.async { Mouse.use(.move, at: point) }
        Ring.show(at: point)
    }

    private func clickAtPointer(_ tool: Tool) {
        if tool == .left, !sticky {
            hide()
            awaitsSecondEnter = true
            let current = scan
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondEnterTime) { if current == self.scan { self.stop() } }
        } else if !sticky {
            stop()
        }
        Mouse.queue.async {
            guard let point = CGEvent(source: nil)?.location else { return }
            Mouse.use(tool, at: point)
            DispatchQueue.main.async { Ring.show(at: point) }
        }
    }

    /// Acts on the stretched text, or on the item the pointer landed on.
    private func change(_ edit: PickedText.Edit) {
        let (from, to) = stretch ?? (view.picks[0], view.picks[0])
        stop()
        Mouse.queue.async {
            if let problem = PickedText.change(from: from, to: to, edit) { DispatchQueue.main.async { Toast.show(problem) } }
        }
    }

    private func pasteAtPointer() {
        stop()
        Mouse.queue.async {
            guard let point = CGEvent(source: nil)?.location else { return }
            if let problem = PickedText.paste(at: point) { DispatchQueue.main.async { Toast.show(problem) } }
        }
    }

    private func choose(_ new: Selection) {
        selection = selection == new ? .single : new
        // Moving the pointer or dragging makes no sense for several items, so they start with a click.
        tool = selection == .single ? Settings.tool : .left
        view.picks = []
        if !view.hints.isEmpty { label() }
        showStatus()
    }

    private func type(_ letter: String) {
        // shortcut: labels need a Latin keyboard layout, translate key codes if someone uses Cyrillic etc.
        guard !letter.isEmpty else { return }
        let typed = view.typed + letter
        if let hint = view.hints.first(where: { $0.label == typed }) {
            view.typed = ""
            if tool == .selectText, mode != .grid { // grid cells are not words, so there it still takes two labels
                startStretch(hint.box)
                return
            }
            if selection == .multi, !tool.needsTwo, let i = view.picks.firstIndex(of: hint.box) {
                view.picks.remove(at: i) // picking it again takes it back
                showStatus()
                return
            }
            view.picks.append(hint.box)
            let wanted = tool.needsTwo || selection == .dual ? 2 : selection == .single ? 1 : Int.max
            if view.picks.count >= wanted {
                act()
            } else {
                Ring.show(at: targetPoint(in: hint.box, at: view.fraction))
                showStatus()
            }
        } else if view.hints.contains(where: { $0.label.hasPrefix(typed) }) {
            view.typed = typed
        }
    }

    /// The picks, and in path mode everything between them.
    private var pickedBoxes: [CGRect] {
        selection == .path && !tool.needsTwo ? boxesAlong(view.picks, in: view.hints.map(\.box)) : view.picks
    }

    private func takeText(cut: Bool) {
        guard let display = target?.display else { return }
        let boxes = stretch == nil ? pickedBoxes : stretchLines, ends = stretch.map { (from: $0.fixed, to: $0.end) }
        stop()
        Task.detached(priority: .userInitiated) { await PickedText.take(boxes, ends: ends, cut: cut, on: display) }
    }

    /// Uses the tool on the picked labels.
    private func act() {
        if tool == .move, selection == .single, !sticky {
            landed = view.picks[0]
            view.hints = []
            showLanded()
            movePointer()
            return
        }
        let tool = tool, fraction = view.fraction, grid = mode == .grid
        let boxes = pickedBoxes
        if tool.needsTwo, boxes.count != 2 { return }
        if sticky { view.picks = []; showStatus() } else { stop() }

        func ring(_ point: CGPoint) { DispatchQueue.main.async { Ring.show(at: point) } }
        Mouse.queue.async {
            switch tool {
            case .drag:
                let end = targetPoint(in: boxes[1], at: fraction)
                Mouse.drag(from: targetPoint(in: boxes[0], at: fraction), to: end)
                ring(end)
            case .selectText:
                // Grid cells do not outline words, and their edges can be the window's own border.
                let ends = grid ? (start: targetPoint(in: boxes[0], at: fraction), end: targetPoint(in: boxes[1], at: fraction))
                    : textSelection(from: boxes[0], to: boxes[1])
                Mouse.selectText(from: ends.start, to: ends.end)
                ring(ends.end)
            default:
                for box in boxes {
                    let point = targetPoint(in: box, at: fraction)
                    Mouse.use(tool, at: point)
                    ring(point)
                    usleep(60_000)
                }
            }
        }
    }

    private func scroll(_ key: Int, up: Bool) {
        let area = area
        view.picks = []
        view.hints = [] // they are about to be in the wrong place
        move(whileHeld: key, done: { self.refresh(after: 0.15) }) { Mouse.scroll(area.height * (up ? 0.6 : -0.6), in: area) }
    }

    private func refresh(after delay: Double) {
        let current = scan
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { if current == self.scan { self.refresh() } }
    }

    // MARK: Scrolling a chosen panel

    private func leavePanels() {
        panels = []
        panel = nil
        panelImage = nil
        view.outline = nil
        view.big = false
        releaseKeys()
    }

    private func choosePanel() {
        guard let target, canReadScreen() else { return }
        let area = area
        let frames = wholeScreen ? openWindows().map(\.frame) : [target.window?.frame ?? area]
        scan += 1
        let current = scan
        leavePanels()
        landed = nil
        view.picks = []
        view.hints = []
        view.typed = ""
        Task.detached(priority: .userInitiated) {
            let found: [CGRect]
            do {
                let image = try await capture(area, on: target.display)
                found = KeyhopCore.panels(in: image, size: area.size, windows: frames.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) })
                    .map { $0.offsetBy(dx: area.minX, dy: area.minY) }
            } catch {
                await MainActor.run { if current == self.scan { self.showMessage("Could not read the screen: \(error.localizedDescription)") } }
                return
            }
            await MainActor.run {
                guard current == self.scan else { return }
                self.panels = found.isEmpty ? [area] : found
                if self.panels.count == 1 { return self.startScrolling(0) }
                self.view.big = true
                self.view.centred = true
                self.view.hints = zip(makeLabels(self.panels.count, letters: Settings.letters), self.panels).map { Hint(label: $0, box: $1) }
                self.view.bar = OverlayView.Bar(status: "Type the letter of the panel to scroll  ·  ↩  back to labels  ·  Esc  cancel",
                                                short: "pick a panel")
            }
        }
    }

    private func startScrolling(_ index: Int) {
        scan += 1 // stops a glide in the panel before this one
        releaseKeys()
        panel = index
        panelImage = nil
        view.hints = []
        view.typed = ""
        view.big = false
        view.outline = panels[index]
        showScrolling()
        let point = CGPoint(x: panels[index].midX, y: panels[index].midY)
        Mouse.queue.async { Mouse.use(.move, at: point) }
        Ring.show(at: point)
        checkMoved()
    }

    private func showScrolling(_ note: String? = nil) {
        let parts = [note, "← ↓ ↑ →  or  H J K L  scroll, hold to keep going", "Space ⇧Space  a page", "+ −  zoom", panels.count > 1 ? "Tab  next panel" : nil,
                     panels.count > 1 ? "9  choose again" : nil, "↩  labels", "Esc  done"]
        view.bar = OverlayView.Bar(status: parts.compactMap { $0 }.joined(separator: "  ·  "), short: note ?? "H J K L  scroll  ·  + −  zoom  ·  Esc  done")
    }

    /// Keys while choosing or scrolling a panel.
    private func panelKey(_ key: Int, letter: String, shift: Bool) -> Bool {
        switch key {
        case kVK_Escape: stop()
        case kVK_Return, kVK_ANSI_KeypadEnter: refresh()
        case kVK_ANSI_9: choosePanel()
        case kVK_Tab:
            let count = panels.count
            startScrolling(panel.map { ($0 + (shift ? count - 1 : 1)) % count } ?? 0)
        case kVK_Space: if panel != nil { hold(shift ? key + Self.shifted : key) { self.page($0, up: shift) } }
        case _ where panel != nil && (key == kVK_DownArrow || letter == "j"): hold(key) { self.glide($0, by: -7) }
        case _ where panel != nil && (key == kVK_UpArrow || letter == "k"): hold(key) { self.glide($0, by: 7) }
        case _ where panel != nil && (key == kVK_LeftArrow || letter == "h"): hold(key) { self.glide($0, by: 7, sideways: true) }
        case _ where panel != nil && (key == kVK_RightArrow || letter == "l"): hold(key) { self.glide($0, by: -7, sideways: true) }
        case _ where Self.arrows.contains(key): break
        case kVK_Delete where panel == nil: if !view.typed.isEmpty { view.typed.removeLast() }
        default:
            // Like after moving the pointer, any other key is for the app.
            guard panel == nil else { stop(); return false }
            guard !letter.isEmpty, view.hints.contains(where: { $0.label.hasPrefix(view.typed + letter) }) else { return true }
            view.typed += letter
            if let i = view.hints.firstIndex(where: { $0.label == view.typed }) { startScrolling(i) }
        }
        return true
    }

    private func page(_ key: Int, up: Bool) {
        guard let panel else { return }
        let area = panels[panel]
        move(whileHeld: key, done: { self.checkMoved(stuck: Self.stuck) }) { Mouse.scroll(area.height * (up ? 0.85 : -0.85), in: area) }
    }

    /// A short, even glide that goes on for as long as the key is down.
    private func glide(_ key: Int, by step: Int, sideways: Bool = false) {
        guard let panel else { return }
        let area = panels[panel]
        move(whileHeld: key, done: { self.checkMoved(stuck: Self.stuck) }) { Mouse.scroll(steps: Array(repeating: step, count: 12), sideways: sideways, in: area) }
    }

    private static let stuck = "Nothing moved: this is the end, or it does not scroll"

    /// Added to a key's number when Shift makes it do something else.
    private static let shifted = 256

    private func hold(_ key: Int, _ start: @escaping (Int) -> Void) {
        held.press(key)
        starts[key] = start
        if !moving { startHeld() }
    }

    private func nextHeld() -> Int? { held.next { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0 % Self.shifted)) } }

    private func startHeld() {
        if let key = nextHeld() { starts[key]?(key) }
    }

    private func releaseKeys() {
        steps += 1
        held = HeldKeys()
        starts = [:]
    }

    /// Does `action` now, and again for as long as the key is down, as fast as the Mac's keyboard settings say.
    private func step(_ key: Int, isRepeat: Bool = false, while canGoOn: @escaping () -> Bool = { true }, _ action: @escaping (Int) -> Void) {
        steps += 1 // a newer key does not wait for its turn
        let current = steps
        action(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + (isRepeat ? NSEvent.keyRepeatInterval : NSEvent.keyRepeatDelay)) {
            guard current == self.steps, !self.moving, canGoOn(), let following = self.nextHeld() else { return }
            if following == key { self.step(key, isRepeat: true, while: canGoOn, action) } else { self.starts[following]?(following) }
        }
    }

    /// Repeats `glide` until the key is up or a newer one takes over. `end` always runs, `done` only when everything stopped.
    private func move(whileHeld key: Int, end: @escaping () -> Void = {}, done: @escaping () -> Void, _ glide: @escaping () -> Void) {
        scan += 1
        let current = scan
        moving = true
        func next() {
            Mouse.queue.async {
                glide()
                DispatchQueue.main.async {
                    let isCurrent = current == self.scan, following = self.nextHeld()
                    if isCurrent, following == key { return next() }
                    Mouse.queue.async(execute: end)
                    self.moving = false
                    if let following { self.starts[following]?(following) } else if isCurrent { done() }
                }
            }
        }
        next()
    }

    /// Compares the panel with how it was, once it stands still.
    private func checkMoved(stuck message: String? = nil) {
        guard let panel, let display = target?.display else { return }
        let area = panels[panel], before = panelImage, current = scan
        panelImage = nil // until the new picture is in, there is nothing to compare with
        Task.detached(priority: .userInitiated) {
            try? await Task.sleep(for: .milliseconds(600)) // the page may still bounce back from its end
            guard let image = try? await capture(area, on: display) else { return }
            let stuck = before.map { looksSame($0, image) } ?? false
            await MainActor.run {
                guard current == self.scan, self.panel == panel else { return }
                self.panelImage = image
                self.showScrolling(stuck ? message : nil)
            }
        }
    }

    // MARK: Zooming

    private static func zoomStep(_ letter: String) -> Double? {
        switch letter {
        case "+", "=": 0.015
        case "-", "_": -0.015
        default: nil
        }
    }

    /// Pinches where the pointer is, for as long as the key is down. Works with labels up, after moving to one, and in a panel.
    private func zoom(_ key: Int, by step: Double) {
        guard let pointer = CGEvent(source: nil)?.location else { return }
        let area = panel.map { panels[$0] } ?? area
        let point = area.contains(pointer) ? pointer : CGPoint(x: area.midX, y: area.midY)
        let done: () -> Void
        if panel != nil {
            done = { self.checkMoved(stuck: "Nothing changed: it cannot zoom further, or not at all") }
        } else if landed != nil {
            // Everything but the spot under the pointer is about to be somewhere else.
            land(on: CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20))
            done = findLanded
        } else {
            view.picks = []
            view.hints = []
            done = { self.refresh(after: Self.settleTime) }
        }
        Mouse.queue.async {
            Mouse.use(.move, at: point)
            usleep(20_000)
            Mouse.pinch(.began)
        }
        move(whileHeld: key, end: { Mouse.pinch(.ended) }, done: done) {
            for _ in 0..<12 {
                Mouse.pinch(.changed, by: step)
                usleep(8_000)
            }
        }
    }

    /// Apps finish a zoom with a short animation.
    private static let settleTime = 0.35

    private func land(on box: CGRect) {
        landed = box
        view.picks = [box]
        view.fraction = OverlayView.centre
    }

    /// Finds the item under the pointer again after a zoom, so copying and aiming use its new place.
    private func findLanded() {
        guard let display = target?.display, CGPreflightScreenCaptureAccess() else { return }
        let area = area, windows = openWindows().map(\.frame), current = scan
        Task.detached(priority: .userInitiated) {
            try? await Task.sleep(for: .seconds(Self.settleTime))
            guard let found = try? await Self.find(in: area, on: display, windows: windows) else { return }
            await MainActor.run {
                guard current == self.scan, self.landed != nil, let pointer = CGEvent(source: nil)?.location else { return }
                self.words = found.words
                self.phrases = found.phrases
                if let item = item(at: pointer, in: self.usesWords ? found.words : found.phrases) { self.land(on: item) }
            }
        }
    }

    private func switchWindow(_ letter: String) {
        let windows = openWindows()
        guard let current = target?.window ?? windows.first else { return }
        var next: AppWindow?
        switch letter {
        case "w", "a", "s", "d":
            let direction = ["w": CGVector(dx: 0, dy: -1), "a": CGVector(dx: -1, dy: 0),
                             "s": CGVector(dx: 0, dy: 1), "d": CGVector(dx: 1, dy: 0)][letter]!
            next = nextWindow(from: current.frame, toward: direction, in: windows.map(\.frame)).map { windows[$0] }
            overlapping = []
        case "z":
            next = windows.first { $0 != current && $0.frame.intersects(current.frame) }
            overlapping = []
        case "q", "e":
            // Keep the order from the first press, because raising a window changes the real order.
            if !overlapping.contains(current) { overlapping = windows.filter { $0.frame.intersects(current.frame) } }
            guard let i = overlapping.firstIndex(of: current) else { return }
            next = overlapping[(i + (letter == "e" ? 1 : overlapping.count - 1)) % overlapping.count]
        default: return
        }
        guard let next, next != current, let newTarget = makeTarget(for: next) else { return }
        bringToFront(next)
        scan += 1
        let scanNow = scan
        view.hints = []
        wholeScreen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if scanNow == self.scan { self.aim(at: newTarget) } }
    }

    /// A tap reads keys without taking focus, so open menus and popovers stay open.
    private func installTap() -> Bool {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let session = Unmanaged<HintSession>.fromOpaque(info!).takeUnretainedValue()
            switch type {
            case .keyDown:
                let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
                if session.isDraining {
                    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    return isRepeat && key == session.closingKey ? nil : Unmanaged.passUnretained(event)
                }
                session.closingKey = key
                if session.handle(event) { return nil }
                if session.isDraining { session.removeTap() } // the key is for the app, and so are its repeats
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let tap = session.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            default:
                if !session.isDraining, event.getIntegerValueField(.eventSourceUserData) != Mouse.tag { session.stop() } // the user reached for the mouse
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
