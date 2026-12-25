import AppKit
import Carbon.HIToolbox
import KeyhopCore

struct Hotkey: Equatable {
    var key = kVK_Return
    var modifiers: NSEvent.ModifierFlags = .control
    var keyName = "↩"

    static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    var name: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyName
    }

    var carbonModifiers: UInt32 {
        let codes: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        return UInt32(codes.filter { modifiers.contains($0.0) }.map(\.1).reduce(0, |))
    }

    func matches(_ event: CGEvent) -> Bool {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)).intersection(Self.allowed)
        return Int(event.getIntegerValueField(.keyboardEventKeycode)) == key && flags == modifiers
    }

    /// Nil unless the key is held with Control, Option or Command, since a bare key would be lost to typing.
    init?(_ event: NSEvent) {
        let held = event.modifierFlags.intersection(Self.allowed)
        guard !held.intersection([.control, .option, .command]).isEmpty else { return nil }
        let special = [kVK_Return: "↩", kVK_Space: "Space", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←",
                       kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        key = Int(event.keyCode)
        modifiers = held
        keyName = special[key] ?? event.charactersIgnoringModifiers?.uppercased() ?? "Key \(key)"
    }

    init() {}
}

/// Choices from the Settings window, kept in the app's user defaults.
enum Settings {
    private static let store = UserDefaults.standard

    static func registerDefaults() {
        store.register(defaults: ["labelSize": 11.0, "letters": defaultLetters, "showKeys": true, "tool": Tool.move.rawValue])
    }

    static var labelSize: CGFloat { store.double(forKey: "labelSize") }
    static var letters: String { cleanLetters(store.string(forKey: "letters") ?? "") }
    static var showKeys: Bool { store.bool(forKey: "showKeys") }
    static var tool: Tool { Tool(rawValue: store.integer(forKey: "tool")) ?? .move }
    static var everyWord: Bool { store.bool(forKey: "everyWord") }
    static var wholeScreen: Bool { store.bool(forKey: "wholeScreen") }
    static var mode: HintSession.Mode { HintSession.Mode(rawValue: store.string(forKey: "mode") ?? "") ?? .vision }

    static var hotkey: Hotkey {
        get {
            var hotkey = Hotkey()
            guard let name = store.string(forKey: "hotkeyName") else { return hotkey }
            hotkey.key = store.integer(forKey: "hotkeyKey")
            hotkey.modifiers = NSEvent.ModifierFlags(rawValue: UInt(store.integer(forKey: "hotkeyModifiers")))
            hotkey.keyName = name
            return hotkey
        }
        set {
            store.set(newValue.key, forKey: "hotkeyKey")
            store.set(Int(newValue.modifiers.rawValue), forKey: "hotkeyModifiers")
            store.set(newValue.keyName, forKey: "hotkeyName")
        }
    }
}
