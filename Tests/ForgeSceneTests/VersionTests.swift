// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeScene

@Test func formatVersionIsPositive() {
    #expect(SceneFormat.currentVersion >= 1)
}
