# ADR 0010 — Registro de componentes

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.3, 3.1, F2.05, E.4
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O inspetor, o desfazer, a animação, o live edit e o conversor precisam ler e escrever campos por nome. Swift não tem reflexão útil: `Mirror` só lê e `WritableKeyPath` não serializa nem lista campos.

## Decisão

Um macro **`@Component`** gera, para cada componente, um **`ComponentDescriptor`**:

- `name` (chave JSON), `version`, `aliases` (nomes antigos para migração);
- por campo, um **`FieldDescriptor`**: `name`, `valueType` (enum fechado: `float, int, bool, vec2, color, string, enum, rect, assetRef, entityRef, resourceRef…`), **valor padrão**, **dicas** (faixa, passo, enum, arquivo, multilinha), **`usage`** (persistido, só runtime, só editor, somente leitura), **subcampos** (`x/y`, `r/g/b/a`), marca **animável / interpolável / ângulo**, `get` e `set` tipados e type-erased;
- gancho **`didMutate`** (invalida cache de transform, resolução de trilhas etc.);
- `FieldPath` textual: `componente.campo.sub[índice]` (ex.: `sprite.tint.a`).

O registro oferece `get(entity, fieldPath)` e `set(entity, fieldPath, value)` sobre um tipo `FieldValue`. Componentes do usuário usam a mesma API. Componentes **desconhecidos são preservados sem perda** (JSON cru) e mostrados somente leitura.

## Alternativas consideradas

- **`Mirror` e protocolo manual:** sem dicas nem defaults.
- **JSON Schema como fonte:** valida, mas não dá `get`/`set` tipado.

## Consequências

É a etapa mais importante da Fase 1 (L). Sem ela a animação, o inspetor e o live edit viram retrabalho. O spike S8 valida o macro antes.

## Evidência no Godot

O Godot tem `PropertyInfo{type, hint, hint_string, usage}` (`core/object/property_info.h`: ~45 `PROPERTY_HINT_*` e ~30 `PROPERTY_USAGE_*`), valor padrão por classe (`PropertyUtils::get_property_default_value`, `packed_scene.cpp:1051`) e `set_indexed` com subcaminhos na animação (`scene/animation/animation_mixer.cpp`). Grupos e categorias entram como entradas fictícias na lista de propriedades.

## Como validar

S8: o macro gera descritor e `get`/`set` por `FieldPath`; inspetor e animação funcionam sobre ele.
