import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let session = HintSession()
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_: Notification) {
        let hotkeyWorks = registerHotkey()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "character.cursor.ibeam", accessibilityDescription: "Keyhop")
        let menu = NSMenu()
        menu.addItem(withTitle: hotkeyWorks ? "Show Hints (⌃↩)" : "Show Hints (⌃↩ is taken by another app)",
                     action: #selector(showHints), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Keyhop", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu

        if !AXIsProcessTrusted() { requestAccessibility() }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    @objc private func showHints() { session.toggle() }

    private func registerHotkey() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, info in
            Unmanaged<AppDelegate>.fromOpaque(info!).takeUnretainedValue().session.toggle()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4B48_4F50, id: 1) // "KHOP"
        return RegisterEventHotKey(UInt32(kVK_Return), UInt32(controlKey), id, GetApplicationEventTarget(), 0, &ref) == noErr
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
