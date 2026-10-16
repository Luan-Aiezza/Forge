import Testing
@testable import ForgeScene

@Test func formatVersionIsPositive() {
    #expect(SceneFormat.currentVersion >= 1)
}
