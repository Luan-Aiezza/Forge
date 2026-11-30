// Copyright © 2026 Luan Aiezza.

// swiftlint:disable file_length

import ForgeCore

// Schemas de dados dos componentes do MVP (1.12). Convenções: pixels, Y para baixo, radianos,
// cores RGBA 0…1 não pré-multiplicadas em sRGB (ADRs 0013 e 0014). Padrões nunca mudam sem subir a versão.

@Component("transform")
public struct Transform: Equatable {
    public var position: SIMD2<Float> = .zero
    @Prop(animatable: true, angle: true) public var rotation: Float = 0
    @Prop(animatable: true) public var scale: SIMD2<Float> = .one
    public init() {}
    public init(position: SIMD2<Float> = .zero, rotation: Float = 0, scale: SIMD2<Float> = .one) {
        self.position = position; self.rotation = rotation; self.scale = scale
    }
}

public enum BlendMode: String, FieldEnum { case alpha, add, multiply, premultiplied }

@Component("sprite")
public struct Sprite: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    /// (0, 0) = tamanho da textura.
    public var size: SIMD2<Float> = .zero
    public var offset: SIMD2<Float> = .zero
    /// Recorte da textura em pixels: (x, y, largura, altura). Largura 0 = textura inteira. As animações escrevem aqui.
    public var region: SIMD4<Float> = .zero
    @Prop(animatable: true) public var tint: SIMD4<Float> = .one
    public var flipX = false
    public var flipY = false
    public var blend: BlendMode = .alpha
    /// Mapa de normais (RGB, verde para cima): com `Light2D` na cena, o sprite é aceso por ele (até 8 luzes; sem sombras).
    @Prop(assetKind: "texture") public var normalMap: AssetRef = AssetRef(path: "")
    /// Brilho especular (Blinn-Phong) com `normalMap`: 0 = fosco; 8…64 = cada vez mais polido.
    @Prop(min: 0) public var shininess: Float = 0
    /// Shader MSL do usuário (`forge_fragment`); vazio = padrão. Erro de compilação cai no padrão.
    @Prop(assetKind: "shader") public var shader: AssetRef = AssetRef(path: "")
    /// Camada de render: o Z não cruza camadas.
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

public enum TextAlign: String, FieldEnum { case left, center, right }

@Component("text")
public struct Text: Equatable {
    @Prop(multiline: true) public var text: String = ""
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 1, step: 1) public var size: Float = 16
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var align: TextAlign = .left
    /// 0 = sem quebra automática.
    public var maxWidth: Float = 0
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

@Component("camera")
public struct Camera: Equatable {
    public var current = false
    @Prop(min: 0.01, animatable: true) public var zoom: Float = 1
    @Prop(animatable: true) public var offset: SIMD2<Float> = .zero
    /// Suavização (`position_smoothing_speed`): 0 = a câmera cola no alvo; maior = alcança mais rápido (por segundo).
    @Prop(min: 0) public var smoothing: Float = 0
    /// Limites do mundo (`limit_left/top/right/bottom`): a vista não sai do retângulo (se couber nele).
    public var limitEnabled = false
    public var limitLeft: Float = -10_000_000
    public var limitTop: Float = -10_000_000
    public var limitRight: Float = 10_000_000
    public var limitBottom: Float = 10_000_000
    /// Posição suavizada (estado do `CameraSystem`).
    @Prop(usage: .readOnly) public var smoothed: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var smoothedValid = false
    public init() {}
}

@Component("audioSource")
public struct AudioSource: Equatable {
    @Prop(assetKind: "audio") public var stream: AssetRef = AssetRef(path: "")
    /// Bus de destino (ADR do áudio: o padrão é "Master").
    public var bus: String = "Master"
    @Prop(min: 0, max: 1, step: 0.01, animatable: true) public var volume: Float = 1
    public var loop = false
    public var autoplay = false
    @Prop(min: 1) public var maxPolyphony: Int = 1
    /// `AudioStreamPlayer2D`: o volume cai com a distância até o `audioListener` (ou a câmera) e o som panorâmica pela posição.
    public var spatial = false
    /// Distância (px) em que o som some.
    @Prop(min: 1) public var maxDistance: Float = 2000
    public init() {}
}

/// Ouvinte de áudio 2D (`AudioListener2D`): a posição de quem escuta. Sem nenhum `current`, vale a câmera atual (ou a origem).
@Component("audioListener")
public struct AudioListener: Equatable {
    public var current = true
    public init() {}
}

/// `polygon` (`CollisionPolygon2D`): `points` ("x y" por linha), qualquer polígono simples — a física o divide em triângulos convexos.
/// `none`: o corpo não tem forma própria — as formas vêm dos filhos `collisionShape` (como `StaticBody2D` + `CollisionShape2D`).
public enum ColliderShape: String, FieldEnum { case box, circle, capsule, none, polygon }

@Component("collider")
public struct Collider: Equatable {
    public var shape: ColliderShape = .box
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 16
    public var offset: SIMD2<Float> = .zero
    /// `shape = polygon`: vértices, um "x y" por linha.
    @Prop(multiline: true) public var points: String = ""
    public var isTrigger = false
    /// Máscaras de colisão (bits), como no Godot: em que camadas está e com quais colide.
    public var layers: Int = 1
    public var mask: Int = 1
    public init() {}
}

/// Forma de colisão filha (`CollisionShape2D`): entra no corpo (`collider`/`rigidBody`/`characterBody`) do **pai direto**, na posição
/// e rotação relativas a ele. Um corpo pode ter várias (formas compostas). Com `collider.shape = none`, só as filhas valem.
@Component("collisionShape")
public struct CollisionShape: Equatable {
    public var shape: ColliderShape = .box
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 16
    public var offset: SIMD2<Float> = .zero
    /// `shape = polygon`: vértices, um "x y" por linha.
    @Prop(multiline: true) public var points: String = ""
    public var disabled = false
    public init() {}

    /// A mesma forma como `Collider` (reaproveita a construção das formas da física).
    public var asCollider: Collider {
        var c = Collider(); c.shape = shape; c.size = size; c.radius = radius; c.offset = offset; c.points = points
        return c
    }
}

public enum CharacterMotionMode: String, FieldEnum { case grounded, floating }

/// O que acontece com a velocidade ao sair de uma plataforma móvel (`CharacterBody2D.platform_on_leave`).
public enum PlatformExit: String, FieldEnum { case addVelocity, addUpwardVelocity, doNothing }

/// Corpo controlado por código com `move_and_slide` (porta do `CharacterBody2D`): o jogo escreve `velocity`; a física move,
/// desliza em paredes e rampas e preenche `onFloor`/`onWall`/`onCeiling`. Precisa de `collider`; não combina com `rigidBody`.
@Component("characterBody")
public struct CharacterController: Equatable {
    public var velocity: SIMD2<Float> = .zero
    public var motionMode: CharacterMotionMode = .grounded
    /// Direção "para cima" (padrão Y para baixo: (0, −1)).
    public var upDirection: SIMD2<Float> = SIMD2(0, -1)
    @Prop(min: 0, angle: true) public var floorMaxAngle: Float = 0.7853982
    @Prop(min: 0) public var floorSnapLength: Float = 1
    public var floorStopOnSlope = true
    public var floorBlockOnWall = true
    public var floorConstantSpeed = false
    public var slideOnCeiling = true
    public var platformOnLeave: PlatformExit = .addVelocity
    @Prop(min: 1) public var maxSlides: Int = 4
    @Prop(min: 0, angle: true) public var wallMinSlideAngle: Float = 0.2617994
    // resultado do último passo (somente leitura no inspetor)
    @Prop(usage: .readOnly) public var onFloor = false
    @Prop(usage: .readOnly) public var onWall = false
    @Prop(usage: .readOnly) public var onCeiling = false
    @Prop(usage: .readOnly) public var floorNormal: SIMD2<Float> = .zero
    public init() {}
}

/// Animação por quadros (`AnimatedSprite2D` do Godot): lê um recurso `spriteFrames` (de `forge import`/Aseprite) e escreve o
/// recorte no `sprite` da mesma entidade a cada quadro.
@Component("animatedSprite")
public struct AnimatedSprite: Equatable {
    @Prop(assetKind: "spriteFrames") public var frames: AssetRef = AssetRef(path: "")
    public var animation: String = ""
    public var playing = true
    @Prop(min: 0) public var speed: Float = 1
    // estado de execução (somente leitura no inspetor)
    @Prop(usage: .readOnly) public var frame: Int = 0
    @Prop(usage: .readOnly) public var time: Float = 0
    @Prop(usage: .readOnly) public var finished = false
    public init() {}
}

/// Temporizador (`Timer` do Godot): conta `waitTime` segundos e, ao chegar, levanta `timedOut` por **um** passo fixo
/// (os sistemas do jogo leem `timedOut`); `oneShot = false` recomeça sozinho.
@Component("timer")
public struct CountdownTimer: Equatable {
    @Prop(min: 0.001) public var waitTime: Float = 1
    public var oneShot = false
    public var autostart = true
    @Prop(usage: .readOnly) public var running = false
    @Prop(usage: .readOnly) public var timeLeft: Float = 0
    @Prop(usage: .readOnly) public var timedOut = false
    /// Interno: já aplicou `autostart`.
    @Prop(usage: .editorOnly) public var started = false
    public init() {}
}

/// Raio que a física dispara todo passo (`RayCast2D`): de `transform` até `target` (local, em pixels).
@Component("rayCast")
public struct RayCast: Equatable {
    public var target: SIMD2<Float> = SIMD2(0, 50)
    public var enabled = true
    /// Camadas que o raio enxerga (bits).
    public var mask: Int = 1
    @Prop(usage: .readOnly) public var isColliding = false
    @Prop(usage: .readOnly) public var collider: Entity?
    @Prop(usage: .readOnly) public var point: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var normal: SIMD2<Float> = .zero
    public init() {}
}

/// Varredura de uma forma (`ShapeCast2D`): desloca a forma de `transform` até `target` (local, px) e diz onde e no que ela bate primeiro.
/// A busca amostra o trajeto e refina o ponto de contato (precisão de ~1/64 do passo).
@Component("shapeCast")
public struct ShapeCast: Equatable {
    public var shape: ColliderShape = .circle
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 8
    public var target: SIMD2<Float> = SIMD2(0, 50)
    public var enabled = true
    public var mask: Int = 1
    @Prop(usage: .readOnly) public var isColliding = false
    @Prop(usage: .readOnly) public var collider: Entity?
    /// Centro da forma no instante do contato (mundo) e fração do trajeto percorrida (0…1).
    @Prop(usage: .readOnly) public var point: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var fraction: Float = 1
    public init() {}
}

/// Fundo em paralaxe (`ParallaxLayer`): 1 = anda com o mundo, 0,5 = metade da velocidade da câmera, 0 = fixo na tela.
/// Vale para `sprite`, `tilemap` e `text` da mesma entidade.
@Component("parallax")
public struct Parallax: Equatable {
    public var factor: SIMD2<Float> = SIMD2(0.5, 0.5)
    public init() {}
}

/// Linha poligonal (`Line2D`): `points` em texto (um `x y` por linha, ver `PointList`), espessura em pixels.
@Component("line")
public struct Line2D: Equatable {
    @Prop(multiline: true) public var points: String = ""
    /// Curva suave (Catmull-Rom) pelos pontos em vez de segmentos retos.
    public var smooth = false
    @Prop(min: 0) public var width: Float = 2
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var closed = false
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Polígono preenchido (`Polygon2D`): triangulado por ear clipping; cor sólida (sem textura por ora).
@Component("polygon")
public struct Polygon2D: Equatable {
    @Prop(multiline: true) public var points: String = ""
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Caminho (`Path2D`): a polilinha que `pathFollow` percorre.
@Component("path")
public struct GamePath: Equatable {
    @Prop(multiline: true) public var points: String = ""
    /// Curva suave (Catmull-Rom) pelos pontos: o `pathFollow` anda pela curva.
    public var smooth = false
    public var closed = false
    public init() {}
}

/// Segue um `path` (`PathFollow2D`): `progress` em pixels ao longo do caminho; `speed` em px/s move sozinho.
@Component("pathFollow")
public struct PathFollower: Equatable {
    /// Entidade com o componente `path` (por id no arquivo).
    public var path: Entity?
    @Prop(min: 0, animatable: true) public var progress: Float = 0
    public var speed: Float = 0
    public var loop = true
    /// Gira a entidade na direção do caminho.
    public var rotates = true
    public init() {}
}

/// Camada de tela (`CanvasLayer`): a entidade e seus descendentes são desenhados **em pixels da tela**, sem a câmera
/// (HUD, fundos fixos), por cima das camadas de menor número.
@Component("canvasLayer")
public struct CanvasLayer: Equatable {
    public var layer: Int = 1
    public init() {}
}

/// Avisa se uma área está na tela (`VisibleOnScreenNotifier2D`): `rect` (largura, altura) centrado na entidade.
@Component("visibilityNotifier")
public struct VisibilityNotifier: Equatable {
    @Prop(min: 0) public var rect: SIMD2<Float> = SIMD2(32, 32)
    @Prop(usage: .readOnly) public var onScreen = false
    public init() {}
}

/// Reprodutor de animações (`AnimationPlayer`): toca uma animação de um recurso `animationLibrary` mudando campos por `FieldPath`.
@Component("animationPlayer")
public struct AnimationPlayer: Equatable {
    @Prop(assetKind: "animationLibrary") public var library: AssetRef = AssetRef(path: "")
    public var animation: String = ""
    public var playing = true
    @Prop(min: 0) public var speed: Float = 1
    @Prop(usage: .readOnly) public var time: Float = 0
    @Prop(usage: .readOnly) public var finished = false
    public init() {}
}

/// Regiões de navegação (`NavigationRegion2D`): o `tilemap` apontado define a grade (quadrada, isométrica ou hexagonal); tile vazio é caminhável,
/// exceto com `emptyBlocks`; ids em `blockedTiles` ("1,2,5") são paredes.
@Component("navigationRegion")
public struct NavigationRegion: Equatable {
    /// Entidade com o componente `tilemap`.
    public var tilemap: Entity?
    public var blockedTiles: String = ""
    /// Só o que tem tile é caminhável (piso), em vez de só o que está vazio.
    public var emptyBlocks = false
    public var allowDiagonals = true
    public init() {}
}

/// Atalho de navegação (`NavigationLink2D`): liga o ponto `start` ao `end` (locais à entidade) na `region`; agentes podem atravessá-lo
/// como se as duas células fossem vizinhas (escadas, portais, saltos).
@Component("navigationLink")
public struct NavigationLink: Equatable {
    public var region: Entity?
    public var start: SIMD2<Float> = SIMD2(-32, 0)
    public var end: SIMD2<Float> = SIMD2(32, 0)
    public var bidirectional = true
    public init() {}
}

/// Obstáculo de navegação (`NavigationObstacle2D`): as células da grade cujo centro cai a menos de `radius` pixels da entidade viram parede
/// em todas as regiões.
@Component("navigationObstacle")
public struct NavigationObstacle: Equatable {
    @Prop(min: 0) public var radius: Float = 24
    public var enabled = true
    public init() {}
}

/// Agente de navegação (`NavigationAgent2D`): acha o caminho até `target` (em mundo) dentro da `region` e expõe o próximo ponto
/// em `nextPosition`. Com `speed > 0` ele mesmo move a entidade.
@Component("navigationAgent")
public struct NavigationAgent: Equatable {
    /// Entidade com o componente `navigationRegion`.
    public var region: Entity?
    public var target: SIMD2<Float> = .zero
    @Prop(min: 0) public var speed: Float = 0
    @Prop(min: 0) public var targetDistance: Float = 4
    @Prop(usage: .readOnly) public var nextPosition: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var finished = true
    @Prop(usage: .readOnly) public var reachable = true
    public init() {}
}

public enum LightKind: String, FieldEnum { case point, directional }

/// Luz 2D aproximada (`PointLight2D`; com `kind = directional`, `DirectionalLight2D`: soma `color × energy` na tela toda): brilho radial **aditivo** de `radius` pixels, desenhado por cima da cena. Combine com
/// `canvasModulate` para escurecer o resto. Com `shadows`, os `lightOccluder` bloqueiam o brilho. Sprites com `normalMap` são acesos por até 8 luzes (difusa por pixel, sem
/// sombras e sem luz especular); o brilho aditivo continua somando por cima.
@Component("light")
public struct Light2D: Equatable {
    public var kind: LightKind = .point
    public var color: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    @Prop(min: 0) public var energy: Float = 1
    @Prop(min: 0) public var radius: Float = 128
    /// Altura da luz sobre o plano, em pixels (para o `normalMap`): menor = luz rasante, mais relevo.
    @Prop(min: 1) public var height: Float = 40
    /// Intensidade do brilho especular nos sprites com `shininess` (0 = nenhum).
    @Prop(min: 0) public var specular: Float = 0
    public var enabled = true
    /// Projeta sombras dos `lightOccluder` (só `point`): a área iluminada é o polígono de visibilidade a partir da luz.
    public var shadows = false
    public init() {}
}

/// Oclusor de luz (`LightOccluder2D`): polígono (texto "x y" por linha) que bloqueia a luz das `light` com `shadows`.
@Component("lightOccluder")
public struct LightOccluder: Equatable {
    @Prop(multiline: true) public var points: String = "-16 -16\n16 -16\n16 16\n-16 16"
    public var closed = true
    public init() {}
}

/// Cor ambiente (`CanvasModulate`): multiplica a tela inteira (escuridão de cena com `Light2D`).
@Component("canvasModulate")
public struct CanvasModulate: Equatable {
    public var color: SIMD4<Float> = SIMD4(0.2, 0.2, 0.3, 1)
    public var enabled = true
    public init() {}
}

public enum BodyType: String, FieldEnum { case dynamic, kinematic, `static` }

@Component("rigidBody")
public struct RigidBody: Equatable {
    public var type: BodyType = .dynamic
    @Prop(min: 0) public var density: Float = 1
    @Prop(min: 0, max: 1, step: 0.01) public var friction: Float = 0.2
    @Prop(min: 0, max: 1, step: 0.01) public var restitution: Float = 0.2
    @Prop(min: 0) public var linearDamping: Float = 0.1
    @Prop(min: 0) public var angularDamping: Float = 0.1
    /// 0 = não sofre gravidade.
    @Prop(min: 0) public var gravityScale: Float = 1
    public var lockRotation = false
    public var continuousDetection = false
    public init() {}
}

/// Emissor de partículas (2.7). Mesmos parâmetros do `SKEmitterNode`; faixas (`*Range`) são ± em torno do valor.
/// Ângulos em radianos no padrão Forge (positivo = horário, Y para baixo); aceleração em px/s².
@Component("particleEmitter")
public struct ParticleEmitter: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    @Prop(min: 0) public var birthRate: Float = 50
    /// 0 = emite para sempre.
    @Prop(min: 0) public var maxParticles: Int = 0
    @Prop(min: 0) public var lifetime: Float = 1
    @Prop(min: 0) public var lifetimeRange: Float = 0
    public var speed: Float = 0
    public var speedRange: Float = 0
    @Prop(angle: true) public var angle: Float = 0
    @Prop(angle: true) public var angleRange: Float = 0
    public var acceleration: SIMD2<Float> = .zero
    public var positionRange: SIMD2<Float> = .zero
    public var startScale: Float = 1
    public var scaleRange: Float = 0
    public var scaleSpeed: Float = 0
    @Prop(angle: true) public var startRotation: Float = 0
    @Prop(angle: true) public var rotationSpeed: Float = 0
    public var startColor: SIMD4<Float> = .one
    public var alphaSpeed: Float = 0
    public var blend: BlendMode = .alpha
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

extension ComponentRegistry {
    /// Registro com os componentes do MVP. O usuário acrescenta os dele com `register`.
    public static func standard() -> ComponentRegistry {
        var r = ComponentRegistry()
        do {
            try r.register(Transform.self)
            try r.register(Sprite.self)
            try r.register(Text.self)
            try r.register(Camera.self)
            try r.register(AudioSource.self)
            try r.register(Collider.self)
            try r.register(RigidBody.self)
            try r.register(CountdownTimer.self)
            try r.register(RayCast.self)
            try r.register(Parallax.self)
            try r.register(Line2D.self)
            try r.register(Polygon2D.self)
            try r.register(GamePath.self)
            try r.register(PathFollower.self)
            try r.register(CanvasLayer.self)
            try r.register(CollisionShape.self)
            try r.register(UIButton.self)
            try r.register(ProgressBar.self)
            try r.register(LineEdit.self)
            try r.register(ScrollContainer.self)
            try r.register(ItemList.self)
            try r.register(UITheme.self)
            try r.register(RichText.self)
            try r.register(Bone2D.self)
            try r.register(Skeleton2D.self)
            try r.register(NavigationLink.self)
            try r.register(NavigationObstacle.self)
            try r.register(ShapeCast.self)
            try r.register(RemoteTransform.self)
            try r.register(AudioListener.self)
            try r.register(PinJointComponent.self)
            try r.register(SpringJointComponent.self)
            try r.register(GrooveJointComponent.self)
            try r.register(AspectContainer.self)
            try r.register(Foldable.self)
            try r.register(AnimationTree.self)
            try r.register(SplitContainer.self)
            try r.register(CanvasItem.self)
            try r.register(TabContainer.self)
            try r.register(ColorPicker.self)
            try r.register(Slider.self)
            try r.register(SpinBox.self)
            try r.register(NinePatch.self)
            try r.register(UIContainer.self)
            try r.register(NavigationRegion.self)
            try r.register(NavigationAgent.self)
            try r.register(Light2D.self)
            try r.register(LightOccluder.self)
            try r.register(CanvasModulate.self)
            try r.register(VisibilityNotifier.self)
            try r.register(AnimationPlayer.self)
            try r.register(AnimatedSprite.self)
            try r.register(CharacterController.self)
            try r.register(Tilemap.self)
            try r.register(ParticleEmitter.self)
        } catch { fatalError("componentes padrão com nome repetido: \(error)") }
        return r
    }
}
