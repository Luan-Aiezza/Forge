# Primeiros passos

Um jogo com um sprite em poucas linhas, depois física, entrada e um componente seu.

## Hello sprite

Coloque `Level1.forge.json` nos recursos do app e use ``ForgeGame``:

```swift
@main struct Hello: App {
    var body: some Scene { WindowGroup { ForgeGame(scene: "Level1") } }
}
```

A cena:

```json
{"kind": "scene", "version": 1, "entities": [
  {"id": "cam", "components": {"camera": {"current": true}}},
  {"id": "hero", "components": {"transform": {"position": [0, 0]},
                                "sprite": {"texture": {"path": "hero.png"}}}}
]}
```

Unidades são **pixels**, o eixo Y aponta **para baixo** e ângulos são em **radianos** (horário na tela).

## Lógica do jogo

``ForgeGame`` aceita funções por quadro (`update`) e por passo fixo (`fixedUpdate`):

```swift
ForgeGame(scene: "Level1", update: { world, dt in
    world.update(Transform.self) { _, t in t.position.x += 60 * Float(dt) }
})
```

Para algo maior, crie um ``GameRuntime``, registre sistemas em `simulation.updateSchedule`/`fixedSchedule` e leia a entrada em
`runtime.input` (ações definidas com `defineAction`). `Coin Dash` (`swift run ForgeDemo`) é um exemplo completo.

## Física

Um `collider` sem `rigidBody` é estático (chão); com `"rigidBody": {}` é dinâmico. `layers` e `mask` dizem com quem colide, e
`lockRotation` impede de girar. A gravidade vem de `forge.project.json` (`"gravity": [0, 980]`, padrão do Godot).

## Seus próprios componentes

```swift
@Component("health")
struct Health { @Prop(min: 0, max: 100) var points: Float = 100; init() {} }
```

Registre em um `ComponentRegistry`; `forge export-schema` publica o schema para o editor e `forge validate` confere os arquivos.

## Ferramentas

`forge validate`, `forge fmt`, `forge convert Cena.sks`, `forge atlas pasta --out atlas`, `forge import .` — veja `forge help`.
