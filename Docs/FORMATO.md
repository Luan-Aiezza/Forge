# Formato `.forge.json` (v1)

Consolida as ADRs 0001–0012 como o que **está implementado** em `ForgeScene`/`ForgeJSON` (2026-11-28).
Onde a implementação difere ou estende uma ADR, está marcado **(emenda)**.

## Envelope (ADR 0003)

```json
{
  "kind": "scene",
  "version": 1,
  "uid": "uid://q8d2m5v1ra",
  "name": "Level1",
  "dependencies": [{"uid": "uid://k3m9x2q7w4", "path": "art/hero.png"}],
  "editor": {"grid": 16},
  "entities": []
}
```

- `kind` ∈ `scene | resource | project`; prefab é uma cena. Só `scene` tem `entities` (nos outros, a chave é preservada como desconhecida).
- `version` é a do envelope. Versão **futura** = erro claro (`$.version`: "atualize o Forge"); versão antiga passa por `SceneMigrations` (`v(n) → v(n+1)` sobre o JSON cru).
- Ordem de escrita: `kind, version, uid, name, dependencies`, chaves desconhecidas do topo (na ordem do arquivo), `entities`.
- **Desconhecido nunca se perde:** chaves do topo, da entidade, componentes e campos desconhecidos são preservados byte a byte na releitura.

## Entidades (ADR 0005, 0006)

Lista **plana em pré-ordem**: o pai vem antes dos filhos, cada subárvore é um bloco contíguo, os irmãos aparecem na ordem em que valem.

```json
{"id": "player", "name": "Player", "parent": "root", "components": {"transform": {"position": [10, 3]}}}
```

- `id`: texto opaco, único no arquivo, **estável e separado do nome**, até 128 caracteres. IDs automáticos: `e_` + 8 caracteres.
- `name`: exibição; duplicado entre irmãos é aviso.
- `parent`: id do pai. Sem aninhamento no JSON.
- `components`: `nome → objeto de campos`. Um componente com `{}` existe com todos os campos no padrão.
- Chaves desconhecidas da entidade (`prefab`, `overrides`, `editor`…) ficam entre `parent` e `components`.

## Regras de escrita canônica (ADR 0009)

- **Padrões omitidos** (comparados já interpretados: `1.0` = `1`); campos na **ordem de declaração do registro**; desconhecidos depois, na ordem original.
- Nome antigo de componente (alias) é regravado com o nome atual.
- Números: menor forma exata (`Float` gravado como `Float`, lido do texto); `-0` → `0`; sem `NaN`/`Inf`; inteiro acima de 2⁵³ é erro de leitura (grave como texto).
- Folhas em uma linha: campos vec2/cor/`entityRef`/`assetRef` do registro, `uid`, `path`, e objetos/arrays só de escalares com **até 4 elementos**. Resto: um por linha, 2 espaços.
- LF, uma quebra de linha final, UTF-8. O leitor é estrito (sem comentário, vírgula final, chave repetida…) e informa **caminho, linha e coluna**.
- **Ida e volta:** `ler → gravar → ler` é idêntico; `gravar` de um arquivo canônico reproduz os mesmos bytes; mudar 1 campo muda 1 linha.

## Tipos de campo (ADR 0010)

| Tipo | JSON | Observação |
|---|---|---|
| `bool`, `int`, `float`, `string` | escalar | inteiro vale como `float` na leitura |
| `vec2`, `color` | `[x, y]`, `[r, g, b, a]` | cor sRGB 0…1 **não pré-multiplicada** (ADR 0013); ângulo em radianos, Y para baixo, pixels (ADR 0014) |
| `enumeration` | texto | casos no schema; caso desconhecido = erro de campo |
| `entityRef` | `"id"` ou `{"instance", "entity"}` ou `null` | resolução em 2ª passada; ausente = `MissingRef` (aviso) |
| `assetRef` | `{"uid"?, "path"}` ou `null` | caminho relativo à raiz do projeto, `/`, sem `..` |

Subcampos (`tint.a`, `position.x`) existem para o inspetor, a animação e os overrides.

## Prefabs, overrides e herança (ADR 0008)

Uma entidade com `"prefab": {uid, path}` é a **raiz da instância** e leva o id da instância; as outras entidades do prefab viram `instância/local`. A identidade de um filho é o par `(instância, id local)`, então renomear o nó-base **não** perde overrides.

```json
{"id": "enemy1", "parent": "level", "prefab": {"path": "enemies/slime.forge.json"},
 "components": {"transform": {"position": [50, 60]}},
 "overrides": [
   {"op": "set", "target": {"entity": "body"}, "path": "sprite.tint.a", "value": 0.5},
   {"op": "addComponent", "target": {"entity": "body"}, "component": "camera", "value": {"zoom": 2}},
   {"op": "removeEntity", "target": {"entity": "shield"}},
   {"op": "reorder", "target": {"entity": "weapon"}, "index": 0}
 ]}
```

- Operações: `set`, **`unset` (emenda: volta o campo ao padrão do prefab)**, `addComponent`, `removeComponent`, `addEntity`, `removeEntity` (remoção **explícita**), `reorder` (**emenda:** aceita `parent` para trocar de pai), `setTags`.
- Alvo: `{"entity": "x"}`; em prefab aninhado, `{"instance": "i", "entity": "x"}`.
- Os `components` da própria entidade-instância sobrepõem os da raiz do prefab, campo a campo; `name` também.
- Outras raízes do prefab ficam como filhas da instância.
- **Herança de cena:** `"base": {uid, path}` + `"overrides": [...]` no topo — a mesma máquina, com a base como primeira camada.
- Erros com caminho: ciclo (`a → b → a`), profundidade acima de 8, alvo ausente (`MissingEntity`, aviso no tolerante / erro no estrito), prefab ausente (`MissingPrefab`; a entidade **preserva** `prefab` e `overrides`).
- `PrefabResolver.makeOverrides(from:to:)` faz o caminho inverso: grava só o delta contra a base.

## Edição, desfazer e live edit (ADR 0012)

`EditCommand` é inversível e serializável (`setField`, `replaceComponent`, `setComponents`, `addComponent`, `removeComponent`, `setMeta`, `spawn`, `restore`, `destroy`, `reparent`, `rename`, `setHeader`, `batch`). `apply` devolve o inverso exato; `batch` é tudo ou nada; `destroy` guarda a subárvore (mesmos IDs) para `restore`. `SceneFile.diff(a, b)` gera comandos que levam `a` a `b` (verificado por fuzz). `EditHistory` funde arrastes (`setField` no mesmo alvo em 0,8 s). O protocolo do live edit é o mesmo JSON (`EditCommand.json`).

## Validação (1.4)

`SceneValidator` junta todos os problemas, cada um com caminho por ID: `player/sprite/texture`. Cobre: UID/caminho inválidos, id duplicado, pai ausente, pai depois do filho, ciclo, nome repetido entre irmãos, componente/campo desconhecido (aviso; erro no `--strict`), tipo errado, faixa (`min`/`max`), referência de entidade ausente. `AssetResolver` confere os assets (UID → caminho; `MissingAsset`).

## Limites (1.9)

`SceneLimits`: 64 MiB, 1 milhão de entidades, 256 componentes por entidade, id até 128 caracteres; aninhamento JSON até 256. Fuzz de 3 000 arquivos mutados: nenhum derruba o processo.

## Ferramentas

`forge export-schema [--out]`, `forge validate <arquivo> [--strict] [--format json] [--root]`, `forge fmt <arquivo>... [--check|--write]`.

## Modelos de nó (`.forge/nodes/*.node.json`)

```json
{"kind": "resource", "version": 1, "type": "nodeTemplate", "name": "Inimigo",
 "data": {"id": "inimigo", "category": "Meus nós", "icon": "ant", "summary": "…", "godot": "CharacterBody2D", "tags": ["mal"],
          "baseName": "Inimigo", "signature": ["characterBody", "animatedSprite"],
          "components": {"transform": {}, "collider": {}, "characterBody": {}},
          "children": [{"name": "Sprite", "components": {"transform": {}, "sprite": {}, "animatedSprite": {}}}]}}
```

`id` único (substitui o modelo do código de mesmo `id`); `signature` diz quais componentes fazem a entidade ser **reconhecida** como este tipo (sem ela, o modelo só serve para criar). Até 8 níveis e 256 nós; o modelo é validado como uma cena.

## Adições de 2026-11-29

- **`sprite.region`** `[x, y, w, h]` em pixels (largura 0 = textura inteira) e **`sprite.shader`** (MSL do usuário).
- **`line`**: `points` (texto, um "x y" por linha), `width`, `color`, `closed`, `layer`, `z`. **`polygon`**: `points`, `color`, `layer`, `z`. **`path`**: `points`, `closed`. **`pathFollow`**: `path` (id da entidade), `progress`, `speed`, `loop`, `rotates`. **`canvasLayer`**: `layer`. **`visibilityNotifier`**: `rect`, `onScreen` (saída).
- **`navigationRegion`**: `tilemap` (id), `blockedTiles` ("1,2,5"), `emptyBlocks`, `allowDiagonals`. **`navigationAgent`**: `region` (id), `target`, `speed`, `targetDistance`; saídas `nextPosition`, `finished`, `reachable`.
- **`collisionShape`** (filho de um corpo/área): `shape` (`box`, `circle`, `capsule`), `size`, `radius`, `offset`, `disabled`; `collider.shape = none` deixa o corpo só com as formas filhas.
- **`lineEdit`**: `text`, `placeholder`, `size`, `fontSize`, `font`, `maxLength`, `editable`, cores, `layer`, `z`; saídas `focused`, `submitted`. `button.style`: `button`, `checkBox`, `textureButton` (usa `texture`), `optionButton` (`options` por linha, `selected`). `light.kind`: `point` ou `directional`.
- **`button`**: `text`, `size`, `fontSize`, `font`, `disabled`, `toggle`, cores (`normalColor`, `hoverColor`, `pressedColor`, `disabledColor`, `textColor`), `layer`, `z`; saídas `hover`, `down`, `pressed`; `isOn`. **`progressBar`**: `value`, `minValue`, `maxValue`, `size`, `fillColor`, `backColor`. **`container`**: `layout` (`vertical`, `horizontal`, `grid`), `separation`, `columns`, `padding`; saída `size`.
- **`lightOccluder`**: `points` (polígono "x y" por linha), `closed`. `light.shadows` liga as sombras. **`scrollContainer`**: `size`, `scroll`, `wheelStep` (o primeiro filho é o conteúdo). `lineEdit.multiline` = `TextEdit`.
- **`itemList`**: `items` (uma linha por item; com `tree`, 2 espaços/1 tab = 1 nível), `size`, `rowHeight`, `tree`, `selected`, `collapsed` ("1,4"), `scrollRow`, cores; saídas `hoverRow`, `activated`. **`uiTheme`**: cores (`normalColor`, `hoverColor`, `pressedColor`, `textColor`, `backColor`, `accentColor`), `font`, `fontSize` — vale para os descendentes. `lineEdit.caret`/`anchor` (cursor e âncora da seleção, −1 = fim/sem seleção); `button.focused` (saída).
- `sprite.normalMap` (textura RGB, verde para cima): o sprite é aceso pelas `light` de ponto (até 8, por pixel, sem sombras); `light.height` (px) é a altura da luz sobre o plano.
- **`slider`**: `value`, `minValue`, `maxValue`, `step`, `vertical`, `size`, cores; saídas `dragging`, `changed`. **`spinBox`**: `value`, `minValue`, `maxValue`, `step`, `size`, fonte, cores; saída `changed`. **`ninePatch`**: `texture`, `size`, `margins` (esquerda, cima, direita, baixo, em px da textura), `tint`.
- **`canvasItem`**: `visible` (falso esconde a entidade e os descendentes). **`tabContainer`**: `tabs` (uma por linha), `current`, `size`, `tabHeight`, cores; os filhos diretos são as páginas; saída `changed`. `button.style = menuButton`: `options` por linha, `selected`, saída `isOpen`/`pressed`. **`colorPicker`**: `color`, `size`; saídas `changed`, `dragging`.
- `sprite.shininess` (0 = fosco) e `light.specular` (0 = sem brilho): realce especular nos sprites com `normalMap`. `itemList.columns`: células por item separadas por `|`; um item pode começar com `@textura.png ` para mostrar um ícone.
- **`pinJoint`**: `bodyA`, `bodyB`, `softness`, `angularLimit`, `limitLower`, `limitUpper`, `motor`, `motorSpeed`. **`springJoint`**: `bodyA`, `bodyB`, `length`, `restLength`, `stiffness`, `damping`. **`grooveJoint`**: `bodyA`, `bodyB`, `length`, `initialOffset`. A posição da entidade é o ponto de ancoragem.
- **`shapeCast`**: `shape`, `size`, `radius`, `target`, `enabled`, `mask`; saídas `isColliding`, `collider`, `point`, `fraction`. **`remoteTransform`**: `target`, `updatePosition`, `updateRotation`, `updateScale`. **`audioListener`**: `current`; `audioSource.spatial`/`maxDistance`. `collider`/`collisionShape.shape = polygon` com `points`. **`richText`**: `text` (BBCode), `font`, `size`, `color`. **`bone2d`**: `length`. **`skeleton2d`**: `restPose`. `canvasItem.modulate`. `camera.smoothing`, `limitEnabled`, `limitLeft/Top/Right/Bottom`. `container.layout`: também `center` e `flow` (`wrapWidth`). `progressBar.under`/`progress`/`fillMode` (TextureProgressBar); `button.style = link`.
- **`splitContainer`**: `vertical`, `size`, `ratio`, `dividerWidth`, `dividerColor`; saída `dragging`. `container.background` (PanelContainer). **`navigationLink`**: `region`, `start`, `end`, `bidirectional`. **`navigationObstacle`**: `radius`, `enabled`. `line.smooth`, `path.smooth`. `lineEdit.selecting` (saída); BBCode `[b]`/`[i]` no `richText`.
- **`aspectContainer`**: `size`, `ratio`. **`foldable`**: `title`, `folded`, `size`, `headerHeight`, cores; saída `changed`. **`animationTree`**: `player`, `states` (`estado=animação`), `transitions` (`de>para[:auto]`), `current`, `travel`; saída `changed`. `richText.maxWidth` (quebra por palavras).
- **`light`**: `color`, `energy`, `radius`, `enabled` (brilho aditivo, aproximação). **`canvasModulate`**: `color`, `enabled`.
- **`animationPlayer`**: `library`, `animation`, `playing`, `speed`; saídas `time`, `finished`. Recurso `animationLibrary`: `data.animations{nome:{length,loop,tracks[{target,path,interpolation,keys[{t,value}]}]}}`; `path` é `componente.campo[.sub]`.
- **`tilemap`**: `shape` (`square`, `isometric`, `hexagonalPointy`, `hexagonalFlat`), `tileset`, `tileSize`, `columns`, `spacing`, `margin`, `data` em CSV (`id` + bandeiras `h`/`v`/`t`, vazio = sem tile).
- **`animatedSprite`** `{frames, animation, playing, speed}` + recurso **`spriteFrames`** (`kind: "resource"`, `type: "spriteFrames"`, `data: {image, frames: [{region, duration}], animations: {nome: {from, to, direction, loop}}}`).
- **Física:** `collider`, `rigidBody`, `characterBody` (porta do `CharacterBody2D`); `forge.project.json` ganha `gravity`.
- **Importadores:** `.sks` (SpriteKit), `.tmj` (Tiled) e a exportação JSON do Aseprite viram arquivos Forge com `forge convert`.
