# Registro de decisões de arquitetura (ADRs)

Decisões que mudam o **formato de arquivo** ou a **API pública** e que, se tomadas errado, exigem migração de schema e retrabalho em cadeia. Foram identificadas na revisão contra o código do Godot (`../REVISAO_GODOT.md` §1) e precisam estar aprovadas antes da Fase 1 (Gate 0).

**Status de todas: Proposta.** A decisão registrada é a recomendada; passa a `Aceita` quando o mantenedor aprovar. Mudar uma ADR depois de `Aceita` exige uma nova ADR que a substitua.

| # | Decisão | Etapas |
|---|---|---|
| [0001](0001-referencia-de-asset-uid-e-caminho-juntos.md) | Referência de asset: UID e caminho juntos | 1.0, 1.3b, 3.4 |
| [0002](0002-numeros-e-identificadores-grandes.md) | Números e identificadores grandes | 1.2 |
| [0003](0003-envelope-unico-para-cena-recurso-e-projeto.md) | Envelope único para cena, recurso e projeto | 1.0, 1.1, 1.12 |
| [0004](0004-sub-recursos-embutidos-e-externos.md) | Sub-recursos embutidos e externos | 1.0, 1.3, 2.x, F2.x, F5.x |
| [0005](0005-identidade-de-entidade-e-de-filho-de-prefab.md) | Identidade de entidade e de filho de prefab | 1.1, 1.5, 1.6 |
| [0006](0006-ordem-de-irmaos.md) | Ordem de irmãos | 1.1, 1.6, 3.1 |
| [0007](0007-referencias-entre-entidades.md) | Referências entre entidades | 1.3, 1.6 |
| [0008](0008-overrides-de-prefab-e-heranca-de-cena.md) | Overrides de prefab e herança de cena | 1.5 (absorve F5.14) |
| [0009](0009-regras-de-serializacao.md) | Regras de serialização | 1.2, 1.10 |
| [0010](0010-registro-de-componentes.md) | Registro de componentes | 1.3, 3.1, F2.05, E.4 |
| [0011](0011-como-o-editor-conhece-os-componentes-do-usuario.md) | Como o editor conhece os componentes do usuário | 1.10, E.4 |
| [0012](0012-modelo-de-edicao-scenefile-e-comandos.md) | Modelo de edição: SceneFile e comandos | 1.1, 1.8, 1.11, E.5, E.7 |
| [0013](0013-espaco-de-cor-e-formato-de-pixel.md) | Espaço de cor e formato de pixel | 3.2, 3.5 |
| [0014](0014-unidades-e-sistema-de-coordenadas.md) | Unidades e sistema de coordenadas | 3.0, 3.1, 3.6, F1.x |
| [0015](0015-contrato-do-quadro.md) | Contrato do quadro | 0B.4, 3.1, 3.3, F1.x |

## Formato

Cada ADR tem: Contexto, Decisão, Alternativas consideradas, Consequências, Evidência no Godot (`arquivo:linha`; Godot 4.8-dev, commit `c016f22009`) e Como validar.

## Ainda em aberto (precisam de spike antes de virar `Aceita`)

- ADR 0002 e 0009 (folha inline, limite de 80 caracteres): spike **S4**.
- ADR 0010: spike **S8** (macro `@Component`).
- ADR 0012: spike **S7** (transporte do live edit).
- ADR 0013: spike **S1** (aparência comparada à do Godot).
- ADR 0015: spike **S2** e os testes do 0B.4.
- O modelo de voz do áudio (spike **S9**) e a física (spike **S6**) viram as ADRs 0016 e 0017 ao serem decididos.
