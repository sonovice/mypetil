import AppKit
import Carbon.HIToolbox

/// Modifier keys, independent of the event API they came from.
struct Modifiers: OptionSet, Hashable {
    let rawValue: UInt8

    static let control = Modifiers(rawValue: 1 << 0)
    static let option = Modifiers(rawValue: 1 << 1)
    static let shift = Modifiers(rawValue: 1 << 2)
    static let command = Modifiers(rawValue: 1 << 3)

    /// In the order macOS writes them.
    private static let all: [(modifier: Modifiers, name: String, symbol: String, cg: CGEventFlags, ns: NSEvent.ModifierFlags)] = [
        (.control, "ctrl", "⌃", .maskControl, .control),
        (.option, "alt", "⌥", .maskAlternate, .option),
        (.shift, "shift", "⇧", .maskShift, .shift),
        (.command, "cmd", "⌘", .maskCommand, .command),
    ]

    init(rawValue: UInt8) { self.rawValue = rawValue }

    init(_ flags: CGEventFlags) {
        self = Self.all.reduce(into: []) { if flags.contains($1.cg) { $0.insert($1.modifier) } }
    }

    init(_ flags: NSEvent.ModifierFlags) {
        self = Self.all.reduce(into: []) { if flags.contains($1.ns) { $0.insert($1.modifier) } }
    }

    init?(name: String) {
        guard let match = Self.all.first(where: { $0.name == name }) else { return nil }
        self = match.modifier
    }

    var symbols: String { Self.all.filter { contains($0.modifier) }.map(\.symbol).joined() }
    var names: [String] { Self.all.filter { contains($0.modifier) }.map(\.name) }
    var eventFlags: NSEvent.ModifierFlags {
        Self.all.reduce(into: []) { if contains($1.modifier) { $0.insert($1.ns) } }
    }
}

/// Stored as "ctrl+alt"; an empty string means none.
extension Modifiers: Codable {
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = try text.split(separator: "+").reduce(into: []) { result, name in
            guard let modifier = Modifiers(name: String(name)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown modifier “\(name)”"))
            }
            result.insert(modifier)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(names.joined(separator: "+"))
    }
}

/// A key with modifiers. Keys are physical (virtual key codes), so a shortcut stays where the
/// fingers are; what is printed on the key depends on the keyboard layout and is looked up
/// for display only.
struct Shortcut: Hashable {
    var keyCode: Int
    var modifiers: Modifiers

    /// How the user's keyboard labels it, e.g. "⌃⌥T".
    var symbols: String { modifiers.symbols + KeyNames.label(for: keyCode) }

    /// Text form for the config file, e.g. "ctrl+alt+t". Key names follow the US layout.
    var text: String { (modifiers.names + [KeyNames.name(for: keyCode)]).joined(separator: "+") }

    init(_ keyCode: Int, _ modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(text: String) {
        var parts = text.lowercased().split(separator: "+").map(String.init)
        guard let key = parts.popLast(), let code = KeyNames.keyCode(named: key) else { return nil }
        var modifiers: Modifiers = []
        for part in parts {
            guard let modifier = Modifiers(name: part) else { return nil }
            modifiers.insert(modifier)
        }
        self.init(code, modifiers)
    }

    /// Without a real modifier a shortcut would swallow ordinary typing; function keys are fine alone.
    var isUsable: Bool {
        !modifiers.subtracting(.shift).isEmpty || KeyNames.functionKeys.contains(keyCode)
    }
}

extension Shortcut: Codable {
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let shortcut = Shortcut(text: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown shortcut “\(text)”"))
        }
        self = shortcut
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

enum KeyNames {
    /// Config names of the keys (US layout positions).
    private static let codes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
        "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
        "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
        "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
        "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "minus": kVK_ANSI_Minus, "equal": kVK_ANSI_Equal, "leftbracket": kVK_ANSI_LeftBracket,
        "rightbracket": kVK_ANSI_RightBracket, "semicolon": kVK_ANSI_Semicolon, "quote": kVK_ANSI_Quote,
        "comma": kVK_ANSI_Comma, "period": kVK_ANSI_Period, "slash": kVK_ANSI_Slash,
        "backslash": kVK_ANSI_Backslash, "grave": kVK_ANSI_Grave, "section": kVK_ISO_Section,
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
        "tab": kVK_Tab, "space": kVK_Space, "return": kVK_Return, "enter": kVK_ANSI_KeypadEnter,
        "escape": kVK_Escape, "delete": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
        "f13": kVK_F13, "f14": kVK_F14, "f15": kVK_F15, "f16": kVK_F16, "f17": kVK_F17,
        "f18": kVK_F18, "f19": kVK_F19, "f20": kVK_F20,
    ]
    private static let names = Dictionary(uniqueKeysWithValues: codes.map { ($1, $0) })

    static let functionKeys = Set((1...20).compactMap { codes["f\($0)"] })

    /// Labels of keys that type nothing printable.
    private static let symbols: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Tab: "⇥", kVK_Space: "␣", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Escape: "⎋",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    /// Keys without a name are written by number ("key93") so every key can be stored.
    static func name(for keyCode: Int) -> String { names[keyCode] ?? "key\(keyCode)" }

    static func keyCode(named name: String) -> Int? {
        codes[name] ?? (name.hasPrefix("key") ? Int(name.dropFirst(3)) : nil)
    }

    static func label(for keyCode: Int) -> String {
        if let symbol = symbols[keyCode] { return symbol }
        if functionKeys.contains(keyCode) { return name(for: keyCode).uppercased() }
        return character(for: keyCode)?.uppercased() ?? name(for: keyCode).uppercased()
    }

    /// What the key types without modifiers on the current keyboard layout.
    static func character(for keyCode: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw in
            UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode),
                           UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
    }
}
