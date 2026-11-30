# Convenções do Forge

Regras que valem para todo o código, os arquivos e a documentação. As decisões que mudam formato ou API pública estão nas ADRs (`adr/`); este documento reúne o resto e aponta para elas.

**Status:** Proposta (2026-10-16), junto com as ADRs. Aguarda aprovação no Gate 0.

## 1. Idioma

| Onde | Idioma |
|---|---|
| Identificadores de código (tipos, funções, variáveis, módulos) | inglês |
| Comentários de código e documentação DocC | português |
| Documentos em `Docs/` | português |
| Mensagens de erro e avisos mostrados ao usuário final | inglês nas APIs e na CLI (para busca e issues), com a chave estável de erro em inglês |
| Mensagens de commit | português, no formato `tipo: resumo` |

Tipos de commit: `feat`, `fix`, `docs`, `test`, `refactor`, `perf`, `build`, `chore`.

## 2. Coordenadas, unidades e cor

Ver [ADR 0014](adr/0014-unidades-e-sistema-de-coordenadas.md) e [ADR 0013](adr/0013-espaco-de-cor-e-formato-de-pixel.md).

- Unidade de mundo = **1 pixel de jogo**. Eixo **Y para baixo**. Origem de tela no canto superior esquerdo.
- Rotação em **radianos**, positiva de +X para +Y (horário na tela). O editor mostra graus.
- Tempo em **segundos** (`Double`); passo de física **60 Hz**; gravidade padrão **980 px/s²**.
- Posições e transforms em `Float`; tempo em `Double`.
- Cor: valores **sRGB**, alpha **reto**, mistura em espaço sRGB por padrão. Arquivos: `[r, g, b, a]` de 0 a 1.

## 3. Tipos de matemática

- Vetores: `SIMD2<Float>` (`Vector2`), `SIMD2<Int32>` (`Vector2i`) com extensões em `ForgeMath` (etapa 3.0).
- `Transform2D` é uma matriz 3×2 (origem + dois eixos), como no Godot.
- Comparações com tolerância usam `isApproximatelyEqual`; nunca `==` em `Float` calculado.
- Aleatoriedade: sempre `Random` com semente explícita (reprodutível entre plataformas). Nunca o gerador global do sistema em código de jogo ou de teste.

## 4. Nomes (Swift API Design Guidelines)

- Tipos: `UpperCamelCase`. Funções e propriedades: `lowerCamelCase`.
- **Componentes** são substantivos e `struct` (`Transform`, `Sprite`, `RigidBody`). **Sistemas** terminam em `System` (`TransformSystem`). **Eventos** terminam em `Event`.
- Chaves JSON dos componentes: `lowerCamelCase` (`animatedSprite`), iguais ao nome do campo Swift.
- Nada de abreviações que o Godot usa e o Swift não (`xform`, `rid`): `transform`, `handle`.
- Um módulo por pasta em `Sources/`; o prefixo `Forge` só no nome do módulo, não nos tipos (`Sprite`, não `ForgeSprite`).

## 5. Erros

- **Erro de programação** (pré-condição violada): `precondition` ou `fatalError` com mensagem clara. Exemplo: mutar a hierarquia durante a propagação.
- **Erro de dados ou ambiente** (arquivo inválido, asset ausente): `throws` com **tipo de erro por módulo** (`SceneError`, `AssetError`…), com `path` do campo (`player/sprite/texture`), severidade e uma chave estável.
- **Nunca ignorar em silêncio.** O Godot ignora caminhos inexistentes e devolve valores padrão com `ERR_FAIL_*`; o Forge reporta (log + erro ou aviso). Diferença deliberada.
- **Modos de carga:** *estrito* (jogo exportado: falha na primeira dependência ausente) e *tolerante* (editor: cria `Missing*` que preserva os dados). Ver ADR 0001 e 0008.

## 6. Log

- `os.Logger`, subsistema `dev.forge`, uma categoria por módulo (`core`, `scene`, `render`, `input`, `audio`, `physics`, `editor`).
- Níveis: `debug` (desenvolvimento), `info` (eventos de ciclo de vida), `notice` (avisos de dados recuperáveis), `error` (falhas). Nada de `print` em código de biblioteca.
- O overlay de estatísticas (etapa 3.14) lê contadores, não o log.

## 7. Concorrência (Swift 6 estrito)

- Todo componente é `Sendable`. `World` é um valor (COW) e pode ser copiado como snapshot para o render.
- O render roda em seu próprio contexto e recebe **snapshots imutáveis**.
- UI (SwiftUI) e qualquer `@Observable` compartilhado com o jogo: `@MainActor`. Nunca escrever num `@Observable` fora da main.
- Estado compartilhado mutável exige `Mutex`/`Atomic` (módulo `Synchronization`) ou um actor; `@unchecked Sendable` só com a justificativa no código (ver `World`).
- Callbacks de frameworks (GameController, AVAudioEngine) são entregues a uma fila/buffer lido no início do passo; nunca tocam o `World` diretamente.
- Código de tempo real (render de áudio) não aloca, não bloqueia e não usa ARC no caminho quente.

## 8. Desempenho

- Componentes são `struct`s pequenas, sem classes nem existenciais.
- Loops quentes obtêm o buffer uma vez (`withUnsafe[Mutable]BufferPointer`); ver a lição em `SPIKES.md`.
- Toda feature com custo por quadro entra na linha de base de benchmarks (etapa 0B.5) e não pode regredir sem justificativa.

## 9. Controle de acesso e API pública

- O mínimo `public`. Entre módulos do mesmo pacote, `package`.
- Cada símbolo público tem comentário DocC. Mudança incompatível em API pública só em versão maior.
- Nada de `@_exported import` fora do módulo de fachada `Forge`.

## 10. Versões

- **SemVer** para o pacote. Antes da 1.0, mudanças incompatíveis sobem a versão menor e vão para o `CHANGELOG`.
- A **versão do formato** de arquivo é independente da do pacote (ADR 0003) e a de cada componente também (ADR 0010).
- Arquivo de versão futura: erro explicativo, nunca corrupção silenciosa.

## 11. Testes

- Swift Testing. Todo comportamento tem teste de borda, não só de caminho feliz.
- Testes de simulação usam `Simulation.step(frames:)` com **relógio injetado**; nunca display link, nunca tempo real.
- Comportamento sutil (física, terrenos, animação, ordem de desenho) tem **valores de referência do Godot** (etapa 0B.8), um **oráculo analítico** (`QuadReference`) ou imagens de referência (`GoldenStore`). Guia em `TESTES_DE_RENDER.md`. Imagens de referência só se atualizam de propósito (`FORGE_UPDATE_GOLDEN=1`) e a imagem é conferida a olho antes do commit.
- Benchmarks: `forge-bench` em release; a linha de base é por máquina e só se regrava depois de uma mudança de desempenho **intencional**.
- `swift test --sanitize=thread` passa em qualquer código com estado compartilhado.

## 12. Documentação e specs

- Antes de implementar uma feature: `Docs/features/<id>.md` conferido contra a classe em `doc/classes/*.xml` **e** o código do Godot, com os caminhos citados e as diferenças deliberadas registradas (`REVISAO_GODOT.md` §7).
- Decisões que mudam formato ou API pública: uma ADR em `Docs/adr/`.
- Diferenças deliberadas em relação ao Godot: registradas na spec e no guia "Godot → Forge".

## 13. Repositório

- Branch principal `main`. Trabalho em branches curtas (`feature/<id>`) e PRs revisados quando houver mais de uma pessoa.
- Nenhum arquivo gerado, binário de build ou fixture não redistribuível entra no git (`.gitignore`).
- Fixtures da Apple (`Fixtures/sks/apple/`) ficam fora do git; fixtures próprias são geradas por código.
- CI: `swiftlint lint --strict`, `swift build`, `swift test`, TSAN e build para iOS, tvOS e visionOS.
