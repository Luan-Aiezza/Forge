// Copyright © 2026 Luan Aiezza.

#if os(macOS)
import Foundation
import Testing
@testable import ForgeInput

@Suite struct KeyTableTests {
    @Test func tableMapsEveryMacKeyCodeToADistinctHIDUsage() {
        let values = Array(MacKeyMap.table.values)
        #expect(Set(values).count == values.count, "dois kVK com o mesmo uso HID")
        #expect(MacKeyMap.table.count >= 110)
        #expect(MacKeyMap.physicalKey(forKeyCode: 13) == .w && MacKeyMap.physicalKey(forKeyCode: 0) == .a)
        #expect(MacKeyMap.physicalKey(forKeyCode: 1) == .s && MacKeyMap.physicalKey(forKeyCode: 2) == .d)
        #expect(MacKeyMap.physicalKey(forKeyCode: 49) == .space && MacKeyMap.physicalKey(forKeyCode: 126) == .up)
        #expect(MacKeyMap.physicalKey(forKeyCode: 200) == nil)
    }

    @Test func tableAgreesWithTheSystemUSLayoutForEveryPrintableANSIKey() throws {
        let us = try #require(KeyLayout.installed().first { $0.id == "com.apple.keylayout.US" })
        var checked = 0
        for (keyCode, hid) in MacKeyMap.table {
            guard let expected = MacKeyMap.ansiCharacter[hid] else { continue }
            let produced = KeyLayout.character(keyCode: keyCode, in: us)
            #expect(produced == String(expected), "kVK \(keyCode) → HID \(hid): layout US produz \(String(describing: produced)), esperado \(expected)")
            checked += 1
        }
        #expect(checked == 26 + 10 + 11, "esperava 47 teclas imprimíveis ANSI, verificou \(checked)")
    }

    @Test func modifierAndNavigationKeysUseTheirHIDBlocks() {
        for (keyCode, hid) in MacKeyMap.table where (0xE0...0xE7).contains(hid) {
            #expect(PhysicalKey(hid).isModifier, "kVK \(keyCode)")
        }
        let modifiers = MacKeyMap.table.filter { (0xE0...0xE7).contains($0.value) }
        #expect(modifiers.count == 8)
    }

    @Test func physicalKeyIsStableAcrossLayoutsWhileTheLabelChanges() throws {
        let layouts = KeyLayout.installed()
        let us = try #require(layouts.first { $0.id == "com.apple.keylayout.US" })
        // As quatro teclas WASD (por posição) em todos os layouts instalados: a tecla física é sempre a mesma, a letra não.
        let wasdCodes: [UInt16] = [13, 0, 1, 2]
        var layoutsWhereLabelDiffers = 0
        for layout in layouts {
            let labels = wasdCodes.map { KeyLayout.character(keyCode: $0, in: layout) ?? "?" }
            if labels != wasdCodes.map({ KeyLayout.character(keyCode: $0, in: us) ?? "?" }) { layoutsWhereLabelDiffers += 1 }
            for code in wasdCodes { #expect(MacKeyMap.physicalKey(forKeyCode: code) != nil) }
        }
        #expect(layouts.count >= 1)
        // Se houver layouts não-QWERTY instalados (AZERTY, Dvorak, Colemak…), a letra muda; o teste só exige que a
        // tabela não dependa disso.
        print("layouts instalados: \(layouts.count); com rótulos WASD diferentes do US: \(layoutsWhereLabelDiffers)")
    }
}

@Suite struct ModifierTrackerTests {
    private let leftShiftKey: UInt16 = 56, rightShiftKey: UInt16 = 60, leftCmd: UInt16 = 55, rightCmd: UInt16 = 54
    private let shiftGeneric: UInt = 1 << 17, cmdGeneric: UInt = 1 << 20

    @Test func pressAndReleaseFromDeviceBits() {
        var t = ModifierTracker()
        let down = t.flagsChanged(keyCode: leftShiftKey, modifierFlags: shiftGeneric | ModifierTracker.Device.leftShift)
        #expect(down?.key == .leftShift && down?.pressed == true)
        let up = t.flagsChanged(keyCode: leftShiftKey, modifierFlags: 0)
        #expect(up?.key == .leftShift && up?.pressed == false)
    }

    @Test func leftAndRightAreDistinguishedWhenTheSystemFillsDeviceBits() {
        var t = ModifierTracker()
        let l = ModifierTracker.Device.leftShift, r = ModifierTracker.Device.rightShift
        #expect(t.flagsChanged(keyCode: leftShiftKey, modifierFlags: shiftGeneric | l)?.pressed == true)
        #expect(t.flagsChanged(keyCode: rightShiftKey, modifierFlags: shiftGeneric | l | r)?.pressed == true)
        // Solta a esquerda: o bit genérico continua ligado por causa da direita, mas o do dispositivo diz a verdade.
        let up = t.flagsChanged(keyCode: leftShiftKey, modifierFlags: shiftGeneric | r)
        #expect(up?.key == .leftShift && up?.pressed == false)
        #expect(t.down == [rightShiftKey])
    }

    @Test func withoutDeviceBitsTheGenericBitCannotTellWhichSideWasReleased() {
        // Limite conhecido (eventos sintéticos): com as duas apertadas, soltar uma mantém o bit genérico → "ainda apertada".
        var t = ModifierTracker()
        _ = t.flagsChanged(keyCode: leftCmd, modifierFlags: cmdGeneric)
        _ = t.flagsChanged(keyCode: rightCmd, modifierFlags: cmdGeneric)
        let up = t.flagsChanged(keyCode: leftCmd, modifierFlags: cmdGeneric)
        #expect(up?.pressed == true)                       // incorreto, e é por isso que se prefere o bit do dispositivo
        let last = t.flagsChanged(keyCode: rightCmd, modifierFlags: 0)
        #expect(last?.pressed == false)
    }

    @Test func nonModifierKeysAndCapsLockAreIgnored() {
        var t = ModifierTracker()
        #expect(t.flagsChanged(keyCode: 57, modifierFlags: 1 << 16) == nil)     // caps lock
        #expect(t.flagsChanged(keyCode: 63, modifierFlags: 1 << 23) == nil)     // fn
        #expect(t.flagsChanged(keyCode: 13, modifierFlags: 0) == nil)
    }
}
#endif
