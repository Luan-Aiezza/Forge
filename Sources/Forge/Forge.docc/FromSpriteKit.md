# Do SpriteKit para o Forge

Equivalências e diferenças deliberadas.

## Conversão automática

`forge convert Cena.sks` lê o arquivo sem linkar SpriteKit e escreve `.forge.json` + um **relatório** do que converteu, avisou ou ignorou.
`forge convert Cena.forge.json` faz o caminho de volta (o SpriteKit real carrega o resultado).

| SpriteKit | Forge |
|---|---|
| `SKScene` (tamanho, âncora, cor, scaleMode) | cabeçalho `scene` + política de stretch (`forge.project.json`) |
| `SKNode`, hierarquia, `zPosition` | entidade com `parent`, `z` e `layer` no componente |
| `SKSpriteNode` | `transform` + `sprite` (`anchorPoint` vira `offset`; `colorBlendFactor` vira `tint`) |
| `SKLabelNode` | `text` (a fonte por nome fica em `extra.sks.fontName`) |
| `SKCameraNode` | `camera` (`zoom = 1 / escala`) |
| `SKPhysicsBody` | `rigidBody` + `collider` (retângulo e círculo) |
| `SKTileMapNode` | `tilemap` (CSV; o atlas dos tiles precisa ser montado) |
| `SKEmitterNode` | `particleEmitter` |
| `SKAction` | dados descritivos em `extra.sks.actions` (ainda não executam) |

## Diferenças deliberadas

- **Y para baixo e rotação horária** (o SpriteKit usa Y para cima, anti-horária). O conversor inverte os dois.
- **ECS em vez de herança de nós**: comportamento são sistemas sobre componentes, não subclasses de `SKNode`.
- **A cena é um arquivo de texto** com ordem de irmãos e IDs estáveis; reordenar ou renomear gera diff pequeno.
- **Ordem de desenho** é `(camada, z, ordem na árvore)`, sem reordenar por textura (a mistura de transparências é parte do resultado).
- Física própria (porta do GodotPhysics2D), em pixels, com gravidade padrão 980 px/s².
