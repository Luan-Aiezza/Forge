// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeScene
import ForgeTesting
@testable import ForgeRender

private func sheet() -> SpriteFrames {
    var f = SpriteFrames()
    f.image = "sheet.png"
    f.frames = [.init(region: SIMD4(0, 0, 1, 1), duration: 0.1), .init(region: SIMD4(1, 0, 1, 1), duration: 0.1), .init(region: SIMD4(2, 0, 1, 1), duration: 0.2)]
    f.animations = [("walk", .init(from: 0, to: 2)), ("once", .init(from: 0, to: 2, direction: .forward, loop: false))]
    return f
}

@Suite struct AnimationSystemTests {
    private func world(_ anim: String = "walk", playing: Bool = true, speed: Float = 1) -> (World, Entity, AnimationSystem) {
        var w = World()
        var a = AnimatedSprite(); a.frames = AssetRef(path: "sheet.forge.json"); a.animation = anim; a.playing = playing; a.speed = speed
        let e = w.spawn(Transform(), Sprite(), a)
        let sys = AnimationSystem()
        sys.register("sheet.forge.json", sheet())
        return (w, e, sys)
    }
    private func frame(_ w: World, _ e: Entity) -> Int { w.get(AnimatedSprite.self, for: e)!.frame }

    @Test func advancesByTimeLoopsAndWritesTheRegion() {
        var (w, e, sys) = world()
        sys.update(&w, dt: 0)
        #expect(frame(w, e) == 0 && w.get(Sprite.self, for: e)!.region == SIMD4(0, 0, 1, 1))
        #expect(w.get(Sprite.self, for: e)!.texture.path == "sheet.png", "sem textura própria, usa a imagem do recurso")
        sys.update(&w, dt: 0.11); #expect(frame(w, e) == 1)
        sys.update(&w, dt: 0.1); #expect(frame(w, e) == 2 && w.get(Sprite.self, for: e)!.region == SIMD4(2, 0, 1, 1))
        sys.update(&w, dt: 0.25); #expect(frame(w, e) == 0, "passou de 0,4 s: volta ao início (laço)")
    }

    @Test func nonLoopingStopsOnTheLastFrameAndSpeedAndPauseWork() {
        var (w, e, sys) = world("once")
        for _ in 0..<10 { sys.update(&w, dt: 0.1) }
        let a = w.get(AnimatedSprite.self, for: e)!
        #expect(a.finished && !a.playing && a.frame == 2)
        var (w2, e2, sys2) = world(speed: 2)
        sys2.update(&w2, dt: 0.06)                                 // 0,12 s efetivos
        #expect(frame(w2, e2) == 1, "o dobro da velocidade")
        var (w3, e3, sys3) = world(playing: false)
        sys3.update(&w3, dt: 5)
        #expect(frame(w3, e3) == 0 && w3.get(AnimatedSprite.self, for: e3)!.time == 0, "pausada não anda")
    }

    @Test func unknownAnimationFallsBackToTheFirstAndMissingResourceIsIgnored() {
        var (w, e, sys) = world("nao-existe")
        sys.update(&w, dt: 0.15)
        #expect(frame(w, e) == 1)
        var broken = World()
        var a = AnimatedSprite(); a.frames = AssetRef(path: "ausente.forge.json")
        let x = broken.spawn(Sprite(), a)
        let s2 = AnimationSystem()
        s2.update(&broken, dt: 0.1)
        #expect(s2.missing == ["ausente.forge.json"] && broken.get(Sprite.self, for: x)!.region == .zero)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct AnimationRenderTests {
    @Test func theRegionPicksTheRightPartOfTheSheet() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.renderer.register("sheet.png", TextureData(width: 3, height: 1, rgba: [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255]))   // vermelho, verde, azul
        rt.animations.register("sheet.forge.json", sheet())
        var a = AnimatedSprite(); a.frames = AssetRef(path: "sheet.forge.json"); a.animation = "walk"
        var s = Sprite(); s.size = SIMD2(8, 8)
        _ = rt.simulation.world.spawn(Transform(position: SIMD2(16, 16)), s, a)
        func color() throws -> RGBAImage.Pixel {
            try ctx.render(width: 32, height: 32) { rt.encode(viewport: (32, 32), into: $0) }.image![16, 16]
        }
        rt.step(frames: 1)
        #expect(try color() == .init(r: 255, g: 0, b: 0), "quadro 0 = vermelho")
        rt.step(frames: 8)                                          // ≈ 0,15 s
        #expect(try color() == .init(r: 0, g: 255, b: 0), "quadro 1 = verde")
        rt.step(frames: 10)                                         // ≈ 0,32 s
        #expect(try color() == .init(r: 0, g: 0, b: 255), "quadro 2 = azul")
    }
}
