// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeScene
import ForgeMath

private final class Blob: @unchecked Sendable { let name: String; init(_ n: String) { name = n } }

@Suite struct AssetPathsTests {
    @Test func resolvesResAndUserAndRejectsEscapes() {
        let p = AssetPaths(resRoot: URL(fileURLWithPath: "/game/res"), userRoot: URL(fileURLWithPath: "/data/user"))
        #expect(p.resolve("res://art/a.png")?.path == "/game/res/art/a.png" && p.resolve("art/a.png")?.path == "/game/res/art/a.png")
        #expect(p.resolve("user://save.json")?.path == "/data/user/save.json")
        for bad in ["../x", "res://../x", "user://a/../../x", "/etc/passwd", "res://", "", "a//b", "a\\b", "./a"] { #expect(p.resolve(bad) == nil, "\(bad)") }
        #expect(AssetPaths.standard(resRoot: URL(fileURLWithPath: "/r"), appName: "Jogo").userRoot.path.hasSuffix("Application Support/Jogo"))
    }
}

@Suite struct AssetStoreTests {
    @Test func sharesWhileAliveAndReloadsAfterRelease() throws {
        let store = AssetStore<Blob> { Blob($0) }
        var a: Blob? = try #require(store.load("a"))
        let b = try #require(store.load("a"))
        #expect(a === b && store.loads == 1 && store.aliveCount == 1)
        a = nil
        #expect(store.cached("a") === b, "ainda há um dono")
        weak var weakB = b
        _ = weakB
        var c: Blob? = try #require(store.load("c"))
        c = nil
        #expect(store.cached("c") == nil, "ninguém segura: foi liberado")
        #expect(try #require(store.load("c")).name == "c" && store.loads == 3, "recarrega do zero")
        store.purgeDead()
        _ = (a, c)
    }

    @Test func failedLoadsAreNotCached() {
        let count = Counter()
        let store = AssetStore<Blob> { _ in count.bump(); return nil }
        #expect(store.load("x") == nil && store.load("x") == nil)
        #expect(count.value == 2, "falha tenta de novo")
    }

    @Test func concurrentAsyncLoadsShareOneTask() async throws {
        let count = Counter()
        let store = AssetStore<Blob> { p in count.bump(); Thread.sleep(forTimeInterval: 0.1); return Blob(p) }
        async let a = store.loadAsync("big"), b = store.loadAsync("big"), c = store.loadAsync("big")
        let results = await [a, b, c]
        #expect(results.allSatisfy { $0 != nil } && results[0] === results[1] && results[1] === results[2])
        #expect(count.value == 1, "carregou uma vez só")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    func bump() { lock.lock(); n += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return n }
}

@Suite struct ProjectSettingsTests {
    private func read(_ settings: String) throws -> ProjectSettings {
        try ProjectSettings.read(Array(#"{"kind":"project","version":1,"name":"Jogo","settings":\#(settings)}"#.utf8))
    }

    @Test func defaultsAndFullFile() throws {
        let d = try ProjectSettings.read(Array(#"{"kind":"project","version":1}"#.utf8))
        #expect(d.physicsTicksPerSecond == 60 && d.maxPhysicsStepsPerFrame == 8 && d.mainScene == nil && d.stretch.mode == .disabled)
        let p = try read(#"""
        {"mainScene":{"path":"levels/1.forge.json"},"physicsTicksPerSecond":120,"maxPhysicsStepsPerFrame":4,"timeScale":0.5,
         "stretch":{"mode":"viewport","aspect":"expand","scale":"integer","baseSize":[320,180]},
         "renderLayers":["fundo","jogo","hud"],"clearColor":[0.1,0.2,0.3,1]}
        """#)
        #expect(p.name == "Jogo" && p.mainScene?.path == "levels/1.forge.json" && p.physicsTicksPerSecond == 120 && p.maxPhysicsStepsPerFrame == 4)
        #expect(p.timeScale == 0.5 && p.stretch.mode == .viewport && p.stretch.aspect == .expand && p.stretch.scale == .integer)
        #expect(p.stretch.baseSize == SIMD2(320, 180) && p.renderLayerNames == ["fundo", "jogo", "hud"] && p.clearColor == SIMD4(0.1, 0.2, 0.3, 1))
    }

    @Test func invalidValuesAreErrorsWithPaths() {
        let cases: [(String, String)] = [
            (#"{"physicsTicksPerSecond":0}"#, "physicsTicksPerSecond"), (#"{"physicsTicksPerSecond":59.5}"#, "physicsTicksPerSecond"),
            (#"{"physicsTicksPerSecond":"60"}"#, "physicsTicksPerSecond"), (#"{"maxPhysicsStepsPerFrame":1000}"#, "maxPhysicsStepsPerFrame"),
            (#"{"timeScale":-1}"#, "timeScale"), (#"{"mainScene":5}"#, "mainScene"), (#"{"stretch":{"mode":"x"}}"#, "stretch.mode"),
            (#"{"stretch":{"baseSize":[0,10]}}"#, "stretch.baseSize"), (#"{"stretch":{"aspect":"y"}}"#, "stretch.aspect"),
            (#"{"renderLayers":["a",""]}"#, "renderLayers[1]"), (#"{"clearColor":[1,2]}"#, "clearColor"),
        ]
        for (json, path) in cases {
            do { _ = try read(json); Issue.record("aceitou \(json)") } catch let e as SceneError { #expect(e.path == "$.settings." + path, "\(json) → \(e.path)") } catch { Issue.record("\(error)") }
        }
        #expect(throws: SceneError.self) { try ProjectSettings.read(Array(#"{"kind":"scene","version":1}"#.utf8)) }
        #expect(throws: SceneError.self) { try ProjectSettings.read(Array("lixo".utf8)) }
    }

    @Test func findsTheProjectFileUpTheTree() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-proj-\(UUID().uuidString)")
        let deep = root.appendingPathComponent("a/b/c")
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(ProjectSettings.find(from: deep) == nil)
        try Data(#"{"kind":"project","version":1}"#.utf8).write(to: root.appendingPathComponent(ProjectSettings.filename))
        #expect(ProjectSettings.find(from: deep)?.lastPathComponent == ProjectSettings.filename)
    }
}

@Suite struct TimerSystemTests {
    private func run(_ w: inout World, _ e: Entity, steps: Int, dt: Double = 1.0 / 60) -> [Int] {
        var fired: [Int] = []
        for i in 0..<steps {
            TimerSystem.update(&w, dt: dt)
            if w.get(CountdownTimer.self, for: e)!.timedOut { fired.append(i) }
        }
        return fired
    }

    @Test func oneShotFiresOnceAfterWaitTimeAndStops() {
        var w = World()
        var t = CountdownTimer(); t.waitTime = 0.5; t.oneShot = true
        let e = w.spawn(t)
        let fired = run(&w, e, steps: 120)
        #expect(fired.count == 1 && (29...31).contains(fired[0]), "0,5 s a 60 Hz ≈ passo 30: \(fired)")
        let after = w.get(CountdownTimer.self, for: e)!
        #expect(!after.running && !after.timedOut && after.timeLeft == 0)
    }

    @Test func repeatingKeepsThePeriodAndTimedOutLastsOneStep() {
        var w = World()
        var t = CountdownTimer(); t.waitTime = 0.25
        let e = w.spawn(t)
        let fired = run(&w, e, steps: 120)   // 2 s
        #expect((7...8).contains(fired.count) && zip(fired, fired.dropFirst()).allSatisfy { (14...16).contains($1 - $0) }, "7–8 disparos a cada ≈ 15 passos (a 8ª cai na fronteira dos 2 s): \(fired)")
        #expect(Set(fired).count == fired.count, "nunca dois passos seguidos no mesmo disparo")
    }

    @Test func autostartOffNeedsStartAndStopWorks() {
        var w = World()
        var t = CountdownTimer(); t.waitTime = 0.1; t.autostart = false; t.oneShot = true
        let e = w.spawn(t)
        #expect(run(&w, e, steps: 30).isEmpty && !w.get(CountdownTimer.self, for: e)!.running)
        TimerSystem.start(e, in: &w, waitTime: 0.2)
        #expect(run(&w, e, steps: 30).count == 1)
        TimerSystem.start(e, in: &w)
        TimerSystem.stop(e, in: &w)
        #expect(run(&w, e, steps: 30).isEmpty)
    }

    @Test func hugeStepsAndTinyWaitDoNotLoopForever() {
        var w = World()
        var t = CountdownTimer(); t.waitTime = 0.001
        let e = w.spawn(t)
        _ = run(&w, e, steps: 50, dt: 10)
        #expect(w.get(CountdownTimer.self, for: e)!.timeLeft > 0, "dt gigante: um disparo por passo, sem laço")
    }
}
