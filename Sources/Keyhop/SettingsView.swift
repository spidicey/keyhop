import Combine
import KeyhopCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    /// Registers the shortcut, or releases it when nil. Returns false if another app holds it.
    let register: (Hotkey?) -> Bool

    @AppStorage("labelSize") private var labelSize = 11.0
    @AppStorage("letters") private var letters = defaultLetters
    @AppStorage("showKeys") private var showKeys = true
    @AppStorage("tool") private var tool = Tool.move.rawValue
    @AppStorage("everyWord") private var everyWord = false
    @AppStorage("wholeScreen") private var wholeScreen = false
    @AppStorage("mode") private var mode = HintSession.Mode.vision.rawValue
    @State private var hotkey = Settings.hotkey
    @State private var recorder: Any?
    @State private var hotkeyNote = ""
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginNote = ""
    @State private var canControl = AXIsProcessTrusted()
    @State private var canSee = CGPreflightScreenCaptureAccess()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("General") {
                Toggle("Start Keyhop when you log in", isOn: Binding(get: { opensAtLogin }, set: setLogin))
                if !loginNote.isEmpty { Text(loginNote).foregroundStyle(.secondary) }
                LabeledContent("Shortcut") {
                    Button(recorder == nil ? hotkey.name : "Press a shortcut…") { recorder == nil ? record() : endRecording() }
                        .accessibilityLabel("Shortcut, \(hotkey.name). Press to change")
                }
                if !hotkeyNote.isEmpty { Text(hotkeyNote).foregroundStyle(.secondary) }
            }
            Section("When labels appear") {
                Picker("Start with", selection: $tool) {
                    ForEach(Tool.allCases, id: \.rawValue) { Text("\($0.rawValue)  \($0.name)").tag($0.rawValue) }
                }
                Picker("Cover", selection: $wholeScreen) {
                    Text("Front window").tag(false)
                    Text("Whole screen").tag(true)
                }
                Picker("Label text by", selection: $everyWord) {
                    Text("Chunk of words").tag(false)
                    Text("Single word").tag(true)
                }
                Picker("Find items by", selection: $mode) {
                    Text("Reading the screen").tag(HintSession.Mode.vision.rawValue)
                    Text("Asking the app").tag(HintSession.Mode.accessibility.rawValue)
                    Text("Even grid").tag(HintSession.Mode.grid.rawValue)
                }
                Toggle("Show the numbered tools", isOn: $showKeys)
            }
            Section("Labels") {
                Slider(value: $labelSize, in: 9...20, step: 1) { Text("Size: \(Int(labelSize))") }
                TextField("Letters, easiest first", text: $letters)
                if cleanLetters(letters) != letters {
                    Text("Keyhop will use: \(cleanLetters(letters)). It needs at least 8 different letters from a to z.")
                        .foregroundStyle(.secondary)
                }
                Button("Reset labels") { letters = defaultLetters; labelSize = 11 }
            }
            Section("Permissions") {
                permission("Accessibility", canControl, "Privacy_Accessibility")
                permission("Screen Recording", canSee, "Privacy_ScreenCapture")
                if !canSee { Text("After turning on Screen Recording, quit and reopen Keyhop.").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 720)
        .onReceive(tick) { _ in
            canControl = AXIsProcessTrusted()
            canSee = CGPreflightScreenCaptureAccess()
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in endRecording() }
    }

    private func permission(_ name: String, _ on: Bool, _ pane: String) -> some View {
        LabeledContent {
            Button("Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
        } label: {
            Label("\(name): \(on ? "on" : "off")", systemImage: on ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }
    }

    private func setLogin(_ on: Bool) {
        loginNote = ""
        do {
            on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
        } catch {
            loginNote = "macOS did not allow this: \(error.localizedDescription)"
        }
        if SMAppService.mainApp.status == .requiresApproval {
            loginNote = "Allow Keyhop in System Settings > General > Login Items."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func record() {
        hotkeyNote = "Hold Control, Option or Command with another key. Esc cancels."
        _ = register(nil) // so pressing the current shortcut is recorded, not run
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { endRecording(); return nil }
            guard let new = Hotkey(event) else { return nil }
            if register(new) {
                hotkey = new
                Settings.hotkey = new
                endRecording()
            } else {
                hotkeyNote = "\(new.name) is taken by another app. Try a different one."
            }
            return nil
        }
    }

    private func endRecording() {
        guard let monitor = recorder else { return }
        NSEvent.removeMonitor(monitor)
        recorder = nil
        hotkeyNote = register(hotkey) ? "" : "\(hotkey.name) is taken by another app."
    }
}
