# Mapeamento do formato `.sks`

Gerado com `SKSProbe` (`swift run SKSProbe --summary Fixtures/sks/apple/*.sks`, ou `SKSProbe arquivo.sks --tree` para a árvore completa).

## Como o arquivo é

- **Plist binário** de um `NSKeyedArchiver` (`$archiver`, `$objects`, `$top`). Tudo é grafo de objetos com referências por UID; objetos compartilhados (ex.: `_attributeValues`) aparecem uma vez e são referenciados várias.
- `$top` contém `root` (o nó), `document.type` (`com.apple.spritekit.scene` ou equivalente para ações/tile sets), `_info` (`_spriteKitVersion`) e `_gkScene` (GameplayKit; vazio nas amostras).
- A versão do SpriteKit vem em formatos diferentes: `"18088000"` (cenas) e `"18.13"` (ações). O importador não deve depender dela, só registrá-la.
- Valores geométricos são `NSValue` com **strings**: `NS.pointval = "{0.5, 0.5}"`, `NS.sizeval`, `NS.rectval` (`NS.special` indica o tipo). Precisa de parser próprio de `"{x, y}"`.
- Cores são 4 floats separados: `_colorR/G/B/A`, `_fontColorR…`, `_fillColorR…`, `_strokeColorR…`, `_backgroundColorR…`. Floats vêm em precisão dupla com ruído (`0.1000000014901161` = `0.1f`); o conversor deve arredondar para `Float`.
- Hierarquia: `_children` → `NSMutableArray` → `NS.objects`.
- `UID` é opaco no Foundation (`CFKeyedArchiverUID`); o spike lê o valor pela `description`, o que é frágil. A Fase 2 usa um leitor próprio do plist (via `XMLDocument`/`plutil -convert xml1`, onde UIDs viram `{CF$UID: n}`) **sem linkar SpriteKit**. Isso evita tipos faltando e mantém o conversor rodando sem AppKit.

## Amostras analisadas (9 arquivos, todos decodificam sem erro)

`Scene_template`, `GameScene`, `MyScene` (882 objetos), `Actions`, `Action_template`, `SKLibraryBasicSpriteNode`, `SKLibraryBasicShapeNode-Circle`, `SKLibraryBasicEmitterNode`, `TileSet_grid` (4322 objetos). Todas vêm de templates do Xcode, que **não são redistribuíveis**: ficam em `Fixtures/sks/apple/` (ignorado pelo git).

## Classes encontradas e plano de cobertura

| Classe | Ocorrências | Prioridade | Observações |
|---|---|---|---|
| `SKScene` | 10 | P0 | `Scene_bounds`, `_anchorPoint`, `_backgroundColor*`, `_scaleMode`, `_camera`, `_physicsWorld` (`PKPhysicsWorld`), `_scenePinBody`, `_children` |
| `SKSpriteNode` | 26 | P0 | `_texture`, `_position`, `_xScale/_yScale`, `_zRotation`, `_zPosition`, `_anchorPoint`, `_colorMix`, `_opacity`, `_blendMode`, `_name` |
| `SKTexture` | 22 | P0 | `_imgName`, `_textRect`, `_size`, `_filteringMode`, atlas (`_originalAtlasName`, `_subTextureName`) |
| `SKLabelNode` | 4 | P0 | `_text`, `_fontName`, `_fontSize`, `_fontColor*`, alinhamentos horizontal/vertical |
| `SKShapeNode` | 3 | P1 | `_cgPath` (CGPath serializado — precisa decodificar), `_lineWidth`, `_fillColor*`, `_strokeColor*` |
| `SKEmitterNode` | 3 | P1 | ~60 parâmetros de partículas (`_birthrate`, `_lifetime`, `_startSpeed`, `_emissionAngle`, `_startScale`, `_particleTexture`…) |
| `PKPhysicsBody` | 6 | P1 | `_shapeType`, `_size`/`_radius`, máscaras (`categoryBitMask`, `collisionBitMask`…), `dynamic`, `friction`, `restitution`… |
| `SKTileSet` / `SKTileGroup` / `SKTileGroupRule` / `SKTileDefinition` | 1 cada | P1 | Documento próprio (`TileSet_grid`); o tile set é grande (4k objetos), com `_textures`, `_adjacency` |
| `SKSequence` / `SKGroup` / `SKScale` | 1 cada | P1 | Ações vivem em `Actions.sks` (`root.actions[nome]`) ou em `_actions`/`_registeredActions` dos nós. Há estado de runtime serializado (`_beginTime`, `_isRunning`, `_finished`) que deve ser **descartado** |
| `NSValue`, `NSDictionary`, `NSMutableDictionary`, `NSArray`, `NSMutableArray`, `NSMutableString`, `NSMapTable` | — | P0 | Infraestrutura do arquivo. `NSMapTable` aparece (4×): descobrir o uso antes da Fase 2 |
| `GKScene` | 2 | P2 | Vazio nas amostras; registrar e ignorar |

## Lacunas: não aparecem nas amostras

Sem fixtures para: **`SKTileMapNode`**, **`SKCameraNode`**, `SKAudioNode`, `SKLightNode`, `SKReferenceNode`, `SKCropNode`, `SKEffectNode`, `SKVideoNode`, `SKTransformNode`, `SKFieldNode`, joints de física, `SKConstraint`, ações além de scale/sequence/group (move, rotate, fade, repeat, run block, animate texture…).

**Ação para a Fase 2:** gerar essas amostras por código (um programa que monta cenas com SpriteKit e grava com `NSKeyedArchiver`, para cada classe acima) e/ou pedir `.sks` reais de projetos de terceiros. Sem isso a cobertura de tilemaps e câmera é um palpite. Esses são justamente os itens de maior valor do conversor.

## Decisões para a Fase 2

1. Leitor próprio do `NSKeyedArchiver` (grafo de objetos genérico: `Obj { className, fields }` com resolução de UID e detecção de ciclos), sem linkar SpriteKit. O mapeamento de classes para componentes Forge fica em cima desse grafo.
2. Chaves desconhecidas não derrubam a conversão: viram aviso no relatório, e o nó é preservado com o que for conhecido.
3. Ignorar estado de runtime (`_isRunning`, `_beginTime`, `_pausedTime`, `_finished`, `_orderAdded`, `_lastRatio`).
4. Arredondar floats para `Float` e normalizar nomes (`_xScale/_yScale` → `scale: [x, y]`).
5. Testes de ida e volta usam fixtures próprias geradas por código (redistribuíveis), não os templates da Apple.

## Implementado (2026-11-28)

- **Arquivo:** `BinaryPlist` + `KeyedArchive` (Swift puro). A raiz está em `root` **ou** `scene` (templates antigos da biblioteca de mídia); o tamanho da cena em `Scene_bounds` (`_bounds` nos antigos); `NSValue` guarda o texto atrás de um UID (`NS.pointval`, `NS.rectval`…).
- **Nó comum:** `_name`, `_position`, `_xScale/_yScale`, `_zRotation`, `_zPosition`, `_opacity`, `_children`, `_blendMode`, `_colorMix` + `_baseColorR/G/B/A`, `_anchorPoint`, `_originalClass` (classe personalizada do Xcode), `_PKPhysicsBody`, `_actions`, `_hidden`. Estado de runtime ignorado.
- **Sprite:** tamanho em `_bounds` (a origem é a posição calculada, não serve); textura em `_texture` (`_imgName`, atlas em `_originalAtlasName` + `_subTextureName`; `_isPath` + caminho absoluto = textura do sistema, sem imagem).
- **Label:** `_text`, `_fontName`, `_fontSize`, `_fontColorR/G/B/A`, `_horizontalAlignmentMode` (0 centro, 1 esquerda, 2 direita), `_verticalAlignmentMode`. Os **filhos de um label são sprites de glifos gerados** em execução: descartados.
- **Câmera:** `SKScene._camera` aponta para o `SKCameraNode`; escala 2 afasta, então `zoom = 1 / escala`.
- **Eixos:** `y' = -y`, `rotação' = -rotação`; a origem do mundo Forge é a origem da cena SpriteKit; sem câmera no arquivo, `scene_camera` enquadra a cena.
- **Fixtures próprias:** `Fixtures/sks/own` (gerador `sks-fixture-gen`). Os templates da Apple seguem fora do git.
- **Documentos que ainda não convertem:** tile sets, ações soltas (`Actions.sks`): erro claro (`SKSImportError.unsupportedDocument`).
