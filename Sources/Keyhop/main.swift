import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let session = HintSession()
    private var statusItem: NSStatusItem!
    private let showItem = NSMenuItem(title: "", action: #selector(showHints), keyEquivalent: "")
    private var hotkeyRef: EventHotKeyRef?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        Settings.registerDefaults()
        installHotkeyHandler()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "character.cursor.ibeam", accessibilityDescription: "Keyhop")
        let menu = NSMenu()
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Keyhop", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu
        NSApp.mainMenu = windowMenu()
        _ = register(Settings.hotkey)
        startAtLoginOnce()
        PickedText.warmUp()

        if !AXIsProcessTrusted() { requestAccessibility() }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        if !AXIsProcessTrusted() || !CGPreflightScreenCaptureAccess() { showSettings() }
    }

    /// Opening the app again while it runs is the natural way to look for its settings.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func showHints() { session.toggle() }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(register: register)))
            window.title = "Keyhop Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Never shown for a menu bar app, but makes ⌘W, ⌘C and ⌘V work in the Settings window.
    private func windowMenu() -> NSMenu {
        let submenu = NSMenu()
        submenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        submenu.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        submenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        submenu.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        submenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let menu = NSMenu()
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = submenu
        return menu
    }

    /// Turns start at login on the first time the installed app runs, and never overrides the user after that.
    private func startAtLoginOnce() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"), !UserDefaults.standard.bool(forKey: "loginItemOffered") else { return }
        UserDefaults.standard.set(true, forKey: "loginItemOffered")
        do { try SMAppService.mainApp.register() } catch { NSLog("Keyhop could not register to start at login: \(error)") }
    }

    private func installHotkeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, info in
            Unmanaged<AppDelegate>.fromOpaque(info!).takeUnretainedValue().session.toggle()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func register(_ hotkey: Hotkey?) -> Bool {
        if let hotkeyRef { UnregisterEventHotKey(hotkeyRef) }
        hotkeyRef = nil
        guard let hotkey else { return true }
        let id = EventHotKeyID(signature: 0x4B48_4F50, id: 1) // "KHOP"
        let works = RegisterEventHotKey(UInt32(hotkey.key), hotkey.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotkeyRef) == noErr
        showItem.title = works ? "Show Labels (\(hotkey.name))" : "Show Labels (\(hotkey.name) is taken by another app)"
        return works
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
