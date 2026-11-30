// Copyright © 2026 Luan Aiezza.

import Foundation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// System clipboard (text). On platforms without one, an in-memory copy.
enum Clipboard {
    nonisolated(unsafe) private static var fallback = ""

    static func get() -> String {
        #if canImport(AppKit)
        return NSPasteboard.general.string(forType: .string) ?? ""
        #elseif canImport(UIKit) && !os(visionOS) && !os(tvOS)
        return UIPasteboard.general.string ?? ""
        #else
        return fallback
        #endif
    }

    static func set(_ s: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #elseif canImport(UIKit) && !os(visionOS) && !os(tvOS)
        UIPasteboard.general.string = s
        #else
        fallback = s
        #endif
    }
}
