// Copyright © 2026 Luan Aiezza.

/// Deriva pressionar/soltar de cada modificador a partir de `flagsChanged`. O AppKit só avisa "os modificadores
/// mudaram" com o `keyCode` da tecla e a máscara resultante: não diz se foi pressão ou soltura (o Godot decide
/// pela presença do bit, `godot_content_view.mm:732-790`). Os bits dependentes de dispositivo distinguem esquerda
/// e direita quando as duas estão apertadas.
public struct ModifierTracker: Sendable {
    /// Máscaras `NX_DEVICE*KEYMASK` (IOKit/hidsystem/IOLLEvent.h): separam lado esquerdo e direito.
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

    /// Devolve `(tecla, pressionada)` ou `nil` para teclas que não são modificadores (Caps Lock e fn incluídos:
    /// têm semântica de alternância e `flagsChanged` não informa o estado físico).
    public mutating func flagsChanged(keyCode: UInt16, modifierFlags: UInt) -> (key: PhysicalKey, pressed: Bool)? {
        guard let device = Self.deviceBit[keyCode], let generic = Self.genericBit[keyCode],
              let hid = MacKeyMap.physicalKey(forKeyCode: keyCode) else { return nil }
        // Os 16 bits baixos são os dependentes de dispositivo: quando o sistema os preenche, o bit da própria tecla
        // diz se ela está apertada (esquerda e direita separadas). Sem eles (eventos sintéticos, alguns teclados
        // remotos) só resta o bit genérico, que fica ligado enquanto QUALQUER das duas estiver apertada.
        let hasDeviceBits = modifierFlags & 0xFFFF != 0
        let pressed = hasDeviceBits ? modifierFlags & device != 0 : modifierFlags & generic != 0
        if pressed { down.insert(keyCode) } else { down.remove(keyCode) }
        return (hid, pressed)
    }

    public mutating func reset() { down.removeAll() }
}
