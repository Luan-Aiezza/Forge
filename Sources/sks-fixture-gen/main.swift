// Copyright © 2026 Luan Aiezza.

import Foundation
import SpriteKit

// 2.0 — fixtures redistribuíveis: monta cenas com SpriteKit e grava com NSKeyedArchiver.
// Uso: swift run sks-fixture-gen <pasta-de-saída>
// Os arquivos gerados aqui (Fixtures/sks/own) podem ir para o git; os templates da Apple não.

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Fixtures/sks/own")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func write(_ root: Any, _ name: String) throws {
    let data = try NSKeyedArchiver.archivedData(withRootObject: root, requiringSecureCoding: false)
    try data.write(to: outDir.appendingPathComponent(name))
    print("\(name): \(data.count) bytes")
}

// MARK: basic.sks — o que o importador P0 precisa

let basic = SKScene(size: CGSize(width: 800, height: 600))
basic.backgroundColor = SKColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)
basic.scaleMode = .aspectFit

let hero = SKSpriteNode(imageNamed: "hero")
hero.name = "hero"
hero.size = CGSize(width: 64, height: 48)
hero.position = CGPoint(x: 100, y: 200)
hero.zRotation = 0.5
hero.zPosition = 3
hero.xScale = 2
hero.alpha = 0.75
hero.blendMode = .add
basic.addChild(hero)

let tinted = SKSpriteNode(imageNamed: "tile")
tinted.name = "tinted"
tinted.size = CGSize(width: 32, height: 32)
tinted.color = SKColor(red: 1, green: 0, blue: 0, alpha: 1)
tinted.colorBlendFactor = 1
tinted.anchorPoint = CGPoint(x: 0, y: 1)
tinted.position = CGPoint(x: -50, y: 40)
hero.addChild(tinted)

let group = SKNode()
group.name = "group"
group.position = CGPoint(x: 400, y: 300)
basic.addChild(group)
let label = SKLabelNode(text: "Placar 100")
label.name = "score"
label.fontName = "Helvetica"
label.fontSize = 24
label.fontColor = SKColor(red: 1, green: 1, blue: 0, alpha: 1)
label.horizontalAlignmentMode = .left
label.position = CGPoint(x: 0, y: 10)
group.addChild(label)

let sameName1 = SKNode(); sameName1.name = "dup"; group.addChild(sameName1)
let sameName2 = SKNode(); sameName2.name = "dup"; group.addChild(sameName2)
let unnamed = SKNode(); unnamed.position = CGPoint(x: 1, y: 2); basic.addChild(unnamed)

let camera = SKCameraNode()
camera.name = "cam"
camera.setScale(2)
camera.position = CGPoint(x: 400, y: 300)
basic.addChild(camera)
basic.camera = camera

try write(basic, "basic.sks")

// MARK: kitchen_sink.sks — classes que o importador ainda NÃO converte (devem virar aviso, nunca crash)

let sink = SKScene(size: CGSize(width: 1024, height: 768))
sink.anchorPoint = CGPoint(x: 0.5, y: 0.5)

let shape = SKShapeNode(circleOfRadius: 20); shape.name = "circle"; shape.fillColor = .green; shape.lineWidth = 2
shape.position = CGPoint(x: -100, y: -100)
sink.addChild(shape)

let emitter = SKEmitterNode(); emitter.name = "sparks"; emitter.particleBirthRate = 50; emitter.particleLifetime = 1.5
emitter.particleSpeed = 80; emitter.position = CGPoint(x: 50, y: 50)
sink.addChild(emitter)

let physics = SKSpriteNode(color: .blue, size: CGSize(width: 40, height: 40)); physics.name = "crate"
physics.physicsBody = SKPhysicsBody(rectangleOf: CGSize(width: 40, height: 40))
physics.physicsBody?.mass = 3
sink.addChild(physics)

let acting = SKSpriteNode(imageNamed: "coin"); acting.name = "coin"
acting.run(.repeatForever(.sequence([.moveBy(x: 50, y: 0, duration: 1), .rotate(byAngle: 1, duration: 0.5), .fadeAlpha(to: 0.2, duration: 0.3)])), withKey: "spin")
sink.addChild(acting)

let audio = SKAudioNode(fileNamed: "music.mp3"); audio.name = "music"
sink.addChild(audio)

let light = SKLightNode(); light.name = "lamp"; light.falloff = 2
sink.addChild(light)

let crop = SKCropNode(); crop.name = "crop"; crop.maskNode = SKSpriteNode(color: .white, size: CGSize(width: 10, height: 10))
sink.addChild(crop)

let effect = SKEffectNode(); effect.name = "fx"; effect.shouldRasterize = true
sink.addChild(effect)

let field = SKFieldNode.radialGravityField(); field.name = "field"
sink.addChild(field)

let reference = SKReferenceNode(); reference.name = "ref"
sink.addChild(reference)

let transform = SKTransformNode(); transform.name = "t3d"; transform.xRotation = 0.3
sink.addChild(transform)

let tex = SKTexture(rect: CGRect(x: 0, y: 0, width: 1, height: 1), in: SKTexture())
let tileSet = SKTileSet(tileGroups: [SKTileGroup(tileDefinition: SKTileDefinition(texture: tex, size: CGSize(width: 16, height: 16)))])
let tilemap = SKTileMapNode(tileSet: tileSet, columns: 4, rows: 4, tileSize: CGSize(width: 16, height: 16)); tilemap.name = "ground"
sink.addChild(tilemap)

let a = SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10)), b = SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10))
sink.addChild(a); sink.addChild(b)

try write(sink, "kitchen_sink.sks")

// MARK: tilemap.sks — 2 grupos, células conhecidas (para decodificar `_rawTiles`)

let tmScene = SKScene(size: CGSize(width: 320, height: 240))
func group(_ name: String) -> SKTileGroup {
    let def = SKTileDefinition(texture: SKTexture(imageNamed: name), size: CGSize(width: 16, height: 16))
    let g = SKTileGroup(tileDefinition: def); g.name = name
    return g
}
let grass = group("grass"), water = group("water")
let set = SKTileSet(tileGroups: [grass, water]); set.name = "terreno"
let map = SKTileMapNode(tileSet: set, columns: 3, rows: 2, tileSize: CGSize(width: 16, height: 16))
map.name = "mapa"; map.position = CGPoint(x: 100, y: 100); map.anchorPoint = CGPoint(x: 0, y: 0)
map.setTileGroup(grass, forColumn: 0, row: 0)
map.setTileGroup(water, forColumn: 1, row: 0)
map.setTileGroup(grass, forColumn: 2, row: 1)
tmScene.addChild(map)
try write(tmScene, "tilemap.sks")

// MARK: actions.sks — um nó por tipo de ação (para mapear as chaves)

let actScene = SKScene(size: CGSize(width: 320, height: 240))
@MainActor func actor(_ name: String, _ action: SKAction) {
    let n = SKNode(); n.name = name
    n.run(action, withKey: "a")
    actScene.addChild(n)
}
actor("scaleBy", .scale(by: 2, duration: 1))
actor("scaleTo", .scale(to: 1.5, duration: 1))
actor("scaleXY", .scaleX(to: 2, y: 3, duration: 1))
actor("wait", .wait(forDuration: 0.5))
actor("fadeIn", .fadeIn(withDuration: 0.4))
actor("fadeOut", .fadeOut(withDuration: 0.4))
actor("fadeTo", .fadeAlpha(to: 0.3, duration: 0.4))
actor("moveTo", .move(to: CGPoint(x: 10, y: 20), duration: 1))
actor("rotateTo", .rotate(toAngle: 1.5, duration: 1))
actor("remove", .removeFromParent())
actor("hide", .hide())
actor("unhide", .unhide())
actor("group", .group([.fadeOut(withDuration: 1), .scale(by: 2, duration: 1)]))
actor("repeatN", .repeat(.rotate(byAngle: 1, duration: 1), count: 3))
actor("speed", .speed(by: 2, duration: 1))
actor("colorize", .colorize(with: .red, colorBlendFactor: 1, duration: 1))
actor("moveByEase", { let a = SKAction.moveBy(x: 5, y: 5, duration: 1); a.timingMode = .easeInEaseOut; return a }())
actor("playSound", .playSoundFileNamed("boom.wav", waitForCompletion: false))
try write(actScene, "actions.sks")
