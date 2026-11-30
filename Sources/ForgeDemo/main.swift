// Copyright © 2026 Luan Aiezza.

import AppKit
import ForgeDemoGame
import ForgeRender
import Metal
import SwiftUI

/// `swift run ForgeDemo`: arrows or A/D move, space jumps; collect the 3 coins.
struct DemoApp: App {
    @State private var runtime: GameRuntime? = {
        guard let device = MTLCreateSystemDefaultDevice(), let rt = try? GameRuntime(device: device) else { return nil }
        _ = try? CoinDash.setUp(rt)
        return rt
    }()

    var body: some Scene {
        WindowGroup("Coin Dash") {
            if let runtime { ForgeView(runtime: runtime).frame(minWidth: 640, minHeight: 360) } else { Text("No Metal GPU.") }
        }
    }
}

NSApplication.shared.setActivationPolicy(.regular)
DemoApp.main()
