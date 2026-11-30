# ADR 0014 — Unidades e sistema de coordenadas

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 3.0, 3.1, 3.6, F1.x
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

Coordenadas, unidades e sentido de rotação aparecem em física, câmera, animação, importadores e editor.

## Decisão

- **Unidade de mundo = 1 pixel de jogo** (não ponto da tela nem pixel do dispositivo). A relação com a tela é feita pela política de stretch (câmera, etapa 3.6).
- **Eixo Y para baixo; origem no canto superior esquerdo do viewport** em espaço de tela. A origem do mundo é arbitrária.
- **Rotação em radianos; ângulo positivo gira de +X para +Y** (sentido horário na tela, por causa do Y para baixo). O editor exibe graus.
- **Tempo em segundos** (`Double`); o passo de física padrão é **60 Hz**.
- **Física em pixels:** gravidade padrão **980 px/s²**, vetor (0, 1); damping linear 0,1 e angular 1,0; margens e limites em pixels.
- A conversão para o NDC do Metal (Y para cima) é interna ao renderer; nenhuma API pública a expõe.
- `Float` (32 bits) para posições e transforms; `Double` para tempo.

## Alternativas consideradas

- **Y para cima:** natural em matemática e no Metal, mas diverge do Godot, dos editores de imagem e de arquivos importados deles.
- **Metros:** exigiria escalas em toda importação.

## Consequências

Importar de Godot e de editores de imagem não inverte eixos. Quem vem do SpriteKit (Y para cima) precisa de uma nota no guia de migração, e o importador `.sks` converte.

## Evidência no Godot

O Godot 2D usa pixels, Y para baixo, radianos, gravidade 980 px/s² (`servers/physics_2d/physics_server_2d.cpp:354`: `physics/2d/default_gravity`, `suffix:px/s²`) e 60 ticks por segundo.

## Como validar

Testes de transformação com valores de referência (etapa 3.0); o importador `.sks` inverte Y e o ângulo.


## Validação (spike S1, 2026-10-20)

Confirmada por testes de GPU (`Tests/ForgeRenderSpikeTests`): origem no canto superior esquerdo com Y para baixo, rotação de +90° leva +X para +Y e uma câmera 2×2 move e amplia como esperado. A conversão para o NDC do Metal (Y para cima) fica interna ao vertex shader.
