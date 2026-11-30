// Copyright © 2026 Luan Aiezza.

#if os(macOS)
import Carbon.HIToolbox
import Foundation

/// Consulta de layouts de teclado do sistema (TIS/UCKeyTranslate). Serve para traduzir uma tecla **física** na
/// letra que ela produz num layout (`key_label` do Godot) sem trocar o layout do usuário.
public enum KeyLayout {
    /// O HIToolbox (TIS) **aborta o processo** se duas threads o inicializam ao mesmo tempo (`InitTSMFirstEventTime` →
    /// `islGetInputSourceListWithAdditions`, achado quando dois testes paralelos o chamaram). Toda chamada TIS passa
    /// por este lock; o produto deve consultar os layouts uma vez, na main, e guardar o resultado.
    private static let tisLock = NSLock()

    public struct Source {
        public let id: String
        public let name: String
        fileprivate let layoutData: Data
    }

    /// Layouts instalados (não só os habilitados), com dados de teclas Unicode.
    public static func installed() -> [Source] {
        tisLock.lock()
        defer { tisLock.unlock() }
        let filter = [kTISPropertyInputSourceType: kTISTypeKeyboardLayout as CFString] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.compactMap { source in
            guard let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID),
                  let namePtr = TISGetInputSourceProperty(source, kTISPropertyLocalizedName),
                  let dataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
            let name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
            let data = Unmanaged<CFData>.fromOpaque(dataPtr).takeUnretainedValue() as Data
            return Source(id: id, name: name, layoutData: data)
        }
    }

    /// ID do layout de teclado atual (o que o `NSTextInputContext` usa para interpretar as teclas).
    public static func currentID() -> String? {
        tisLock.lock()
        defer { tisLock.unlock() }
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    /// Teclas (kVK) que iniciam uma composição por tecla morta (acento) neste layout, sem modificadores.
    public static func deadKeys(in source: Source) -> [UInt16] {
        (0..<128).compactMap { code -> UInt16? in
            var dead: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = source.layoutData.withUnsafeBytes { raw -> OSStatus in
                guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
                return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), 0, &dead,
                                      chars.count, &length, &chars)
            }
            return status == noErr && dead != 0 ? UInt16(code) : nil
        }
    }

    /// Texto que `keyCode` (kVK) produz com os modificadores do Carbon (`shiftKey >> 8` etc.); `nil` se for tecla morta
    /// ou não imprimível.
    public static func character(keyCode: UInt16, in source: Source, carbonModifiers: UInt32 = 0) -> String? {
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = source.layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown), carbonModifiers >> 8, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0, dead == 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length)
        return s.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) ? s : nil
    }
}
#endif
