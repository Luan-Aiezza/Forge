// Copyright © 2026 Luan Aiezza.

/// Derives press/release of each modifier from `flagsChanged`. AppKit only says "the modifiers changed"
/// with the key's `keyCode` and the resulting mask: it does not say whether it was a press or a release (Godot decides
/// by the presence of the bit, `godot_content_view.mm:732-790`). The device-dependent bits distinguish left
/// and right when both are held.
public struct ModifierTracker: Sendable {
    /// `NX_DEVICE*KEYMASK` masks (IOKit/hidsystem/IOLLEvent.h): separate left and right sides.
    public enum Device {
        public static let leftControl: UInt = 0x0000_0001, leftShift: UInt = 0x0000_0002, rightShift: UInt = 0x0000_0004
        public static let leftCommand: UInt = 0x0000_0008, rightCommand: UInt = 0x0000_0010
        public static let leftOption: UInt = 0x0000_0020, rightOption: UInt = 0x0000_0040, rightControl: UInt = 0x0000_2000
    }

    private static let deviceBit: [UInt16: UInt] = [
        59: Device.leftControl, 56: Device.leftShift, 60: Device.rightShift, 55: Device.leftCommand,
        54: Device.rightCommand, 58: Device.leftOption, 61: Device.rightOption, 62: Device.rightControl,
    ]
    private static let genericBit: [UInt16: UInt] = [
        59: 1 << 18, 62: 1 << 18, 56: 1 << 17, 60: 1 << 17, 55: 1 << 20, 54: 1 << 20, 58: 1 << 19, 61: 1 << 19,
    ]

    public private(set) var down: Set<UInt16> = []
    public init() {}

    /// Returns `(key, pressed)` or `nil` for keys that are not modifiers (Caps Lock and fn included:
    /// they have toggle semantics and `flagsChanged` does not report the physical state).
    public mutating func flagsChanged(keyCode: UInt16, modifierFlags: UInt) -> (key: PhysicalKey, pressed: Bool)? {
        guard let device = Self.deviceBit[keyCode], let generic = Self.genericBit[keyCode],
              let hid = MacKeyMap.physicalKey(forKeyCode: keyCode) else { return nil }
        // The low 16 bits are the device-dependent ones: when the system fills them in, the key's own bit
        // says whether it is down (left and right separate). Without them (synthetic events, some remote
        // keyboards) only the generic bit is left, which stays on while EITHER of the two is down.
        let hasDeviceBits = modifierFlags & 0xFFFF != 0
        let pressed = hasDeviceBits ? modifierFlags & device != 0 : modifierFlags & generic != 0
        if pressed { down.insert(keyCode) } else { down.remove(keyCode) }
        return (hid, pressed)
    }

    public mutating func reset() { down.removeAll() }
}
