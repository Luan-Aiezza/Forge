// Copyright © 2026 Luan Aiezza.

import Foundation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Área de transferência do sistema (texto). Em plataformas sem ela, uma cópia em memória.
enum Clipboard {
    nonisolated(unsafe) private static var fallback = ""

    static func get() -> String {
        #if canImport(AppKit)
        return NSPasteboard.general.string(forType: .string) ?? ""
        #elseif canImport(UIKit) && !os(visionOS)
        return UIPasteboard.general.string ?? ""
        #else
        return fallback
        #endif
    }

    static func set(_ s: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #elseif canImport(UIKit) && !os(visionOS)
        UIPasteboard.general.string = s
        #else
        fallback = s
        #endif
    }
}
