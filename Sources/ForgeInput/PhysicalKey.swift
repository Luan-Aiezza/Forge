// Copyright © 2026 Luan Aiezza.

/// Physical key identified by its **HID usage** (USB HID, page 0x07). It is the same numbering as `UIKey.keyCode`
/// (iOS), `GCKeyCode` (GameController) and SDL scancodes, so it works on all three platforms; only macOS's NSEvent
/// uses another (`kVK_*`) and needs the `MacKeyMap` table. Corresponds to Godot's `physical_keycode`:
/// the key's position, which does not change with the layout (WASD stays WASD on an AZERTY or Dvorak keyboard).
public struct PhysicalKey: Hashable, Sendable, RawRepresentable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public init(_ hid: UInt16) { rawValue = hid }

    public static let a = PhysicalKey(0x04), b = PhysicalKey(0x05), c = PhysicalKey(0x06), d = PhysicalKey(0x07)
    public static let e = PhysicalKey(0x08), f = PhysicalKey(0x09), g = PhysicalKey(0x0A), h = PhysicalKey(0x0B)
    public static let i = PhysicalKey(0x0C), j = PhysicalKey(0x0D), k = PhysicalKey(0x0E), l = PhysicalKey(0x0F)
    public static let m = PhysicalKey(0x10), n = PhysicalKey(0x11), o = PhysicalKey(0x12), p = PhysicalKey(0x13)
    public static let q = PhysicalKey(0x14), r = PhysicalKey(0x15), s = PhysicalKey(0x16), t = PhysicalKey(0x17)
    public static let u = PhysicalKey(0x18), v = PhysicalKey(0x19), w = PhysicalKey(0x1A), x = PhysicalKey(0x1B)
    public static let y = PhysicalKey(0x1C), z = PhysicalKey(0x1D)
    public static let digit1 = PhysicalKey(0x1E), digit0 = PhysicalKey(0x27)
    public static let returnKey = PhysicalKey(0x28), escape = PhysicalKey(0x29), backspace = PhysicalKey(0x2A)
    public static let tab = PhysicalKey(0x2B), space = PhysicalKey(0x2C)
    public static let right = PhysicalKey(0x4F), left = PhysicalKey(0x50), down = PhysicalKey(0x51), up = PhysicalKey(0x52)
    public static let home = PhysicalKey(0x4A), end = PhysicalKey(0x4D), deleteForward = PhysicalKey(0x4C)
    public static let leftControl = PhysicalKey(0xE0), leftShift = PhysicalKey(0xE1)
    public static let leftAlt = PhysicalKey(0xE2), leftCommand = PhysicalKey(0xE3)
    public static let rightControl = PhysicalKey(0xE4), rightShift = PhysicalKey(0xE5)
    public static let rightAlt = PhysicalKey(0xE6), rightCommand = PhysicalKey(0xE7)

    public var isModifier: Bool { (0xE0...0xE7).contains(rawValue) }
}

/// `kVK_*` (NSEvent.keyCode) -> HID usage table, the same as SDL's (`SDL_cocoakeyboard.m`, `darwin_scancode_table`).
public enum MacKeyMap {
    public static let table: [UInt16: UInt16] = [
        0: 0x04, 1: 0x16, 2: 0x07, 3: 0x09, 4: 0x0B, 5: 0x0A, 6: 0x1D, 7: 0x1B, 8: 0x06, 9: 0x19, 10: 0x64, 11: 0x05,
        12: 0x14, 13: 0x1A, 14: 0x08, 15: 0x15, 16: 0x1C, 17: 0x17, 18: 0x1E, 19: 0x1F, 20: 0x20, 21: 0x21, 22: 0x23,
        23: 0x22, 24: 0x2E, 25: 0x26, 26: 0x24, 27: 0x2D, 28: 0x25, 29: 0x27, 30: 0x30, 31: 0x12, 32: 0x18, 33: 0x2F,
        34: 0x0C, 35: 0x13, 36: 0x28, 37: 0x0F, 38: 0x0D, 39: 0x34, 40: 0x0E, 41: 0x33, 42: 0x31, 43: 0x36, 44: 0x38,
        45: 0x11, 46: 0x10, 47: 0x37, 48: 0x2B, 49: 0x2C, 50: 0x35, 51: 0x2A, 53: 0x29, 54: 0xE7, 55: 0xE3, 56: 0xE1,
        57: 0x39, 58: 0xE2, 59: 0xE0, 60: 0xE5, 61: 0xE6, 62: 0xE4, 64: 0x6C, 65: 0x63, 67: 0x55, 69: 0x57, 71: 0x53,
        72: 0x80, 73: 0x81, 74: 0x7F, 75: 0x54, 76: 0x58, 78: 0x56, 79: 0x6D, 80: 0x6E, 81: 0x67, 82: 0x62, 83: 0x59,
        84: 0x5A, 85: 0x5B, 86: 0x5C, 87: 0x5D, 88: 0x5E, 89: 0x5F, 91: 0x60, 92: 0x61, 93: 0x89, 94: 0x87, 95: 0x85,
        96: 0x3E, 97: 0x3F, 98: 0x40, 99: 0x3C, 100: 0x41, 101: 0x42, 102: 0x91, 103: 0x44, 104: 0x90, 105: 0x68,
        106: 0x6B, 107: 0x69, 109: 0x43, 110: 0x65, 111: 0x45, 113: 0x6A, 114: 0x49, 115: 0x4A, 116: 0x4B, 117: 0x4C,
        118: 0x3D, 119: 0x4D, 120: 0x3B, 121: 0x4E, 122: 0x3A, 123: 0x50, 124: 0x4F, 125: 0x51, 126: 0x52,
    ]

    public static func physicalKey(forKeyCode keyCode: UInt16) -> PhysicalKey? { table[keyCode].map { PhysicalKey($0) } }

    /// Character produced by the key at the **ANSI position** on the US layout without modifiers; only for
    /// printable keys. Serves as an independent oracle to validate the table above against the system layout.
    public static let ansiCharacter: [UInt16: Character] = {
        var map: [UInt16: Character] = [:]
        for (i, ch) in "abcdefghijklmnopqrstuvwxyz".enumerated() { map[UInt16(0x04 + i)] = ch }
        for (i, ch) in "1234567890".enumerated() { map[UInt16(0x1E + i)] = ch }
        let punctuation: [(UInt16, Character)] = [
            (0x2D, "-"), (0x2E, "="), (0x2F, "["), (0x30, "]"), (0x31, "\\"), (0x33, ";"), (0x34, "'"), (0x35, "`"),
            (0x36, ","), (0x37, "."), (0x38, "/"),
        ]
        for (hid, ch) in punctuation { map[hid] = ch }
        return map
    }()
}
