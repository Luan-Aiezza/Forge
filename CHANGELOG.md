# Changelog

Formato: [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/). Versões seguem o semver quando houver a primeira publicação.

## [Não publicado]

### Adicionado
- ECS, `Simulation` determinística, `FixedStepClock` (porta do `MainTimerSync`), hierarquia com `enterTree`/`ready`.
- Formato `.forge.json` (envelope, IDs estáveis, pré-ordem, números exatos), leitor/escritor canônico, validador, migrações.
- Registro de componentes por macro `@Component`/`@Prop`, comandos de edição inversíveis, `diff`, prefabs com overrides e herança.
- `forge`: `export-schema`, `validate`, `fmt`, `convert` (`.sks` ⇄ Forge), `atlas`, `import`.
- Renderer 2D em batch (sprites, tilemap quadrado/isométrico/hexagonal, texto, partículas, shaders do usuário), `ForgeView`, picking, depuração.
- Entrada (ações, teclado, controle), áudio com buses, física 2D (porta do GodotPhysics2D) ligada ao ECS, com gatilhos, raycast, consultas de sobreposição e `characterBody`.
- Editor (`ForgeEditor`) sobre `ForgeEditorCore`; demo `ForgeDemo` ("Coin Dash").
- Tipos de nó ao estilo do Godot: catálogo de 85 modelos (Contêiner de Proporção e Dobrável, Barra de Menus, Árvore de Animação, quebra no RichText, duplo clique; Contêiner de Painel e Dividido, Diálogo, atalho e obstáculo de navegação, Tween por código, seleção por mouse e clipboard; juntas, polígono de colisão, ShapeCast, RemoteTransform, áudio posicional, RichText, Skeleton/Bone, modulate, câmera com suavização e limites, contêineres central e de fluxo; tabela de cobertura em `Docs/COBERTURA_NOS.md`; especular, sombras e canvasLayer nos sprites com normal map; colunas e ícones na árvore; Abas, Botão de Menu, Seletor de Cor, Item de Desenho/visible; Controle Deslizante, Campo Numérico, Nove Partes, Separador; foco por setas; normal maps nos sprites com luzes; Lista, Árvore, Tema; foco por Tab; cursor e seleção nos campos; sombras 2D com oclusores, Contêiner de Rolagem, Editor de Texto; Caixa de Seleção, Botão de Textura/Opções, Campo de Texto, Luz Direcional; navegação em mapas isométricos/hexagonais; Forma de Colisão 2D e categoria Interface: Botão, Barra, Contêineres, Painel; Luz 2D, Modulação de Tela, Região e Agente de Navegação; Linha, Polígono, Caminho, Seguidor, Camada de Tela, Notificador, Player de Animação; `AStarGrid`; inclui Temporizador, Raio 2D, Retângulo de Cor e Camada de Parallax), "Adicionar nó", "Mudar tipo", reconhecimento do tipo na árvore e modelos por projeto (`.forge/nodes`).

### Pendente
Ver [`Docs/PLANO.md`](Docs/PLANO.md): gatilhos e consultas de física, `CharacterBody` como componente, luz, verificação interativa do editor e do `ForgeView`.
