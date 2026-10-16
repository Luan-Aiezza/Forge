# Revisão técnica: recursos, importação, formato de cena, texto, localização, dados e config

Área: RES, DAT, TXT, I18N, CORE-15, SCN-02. Godot 4.8-dev (commit c016f22009), Forge em Docs/.
Convenção: **[V]** = verificado lendo o código/XML do Godot (caminho:linha citado); **[I]** = inferência minha (não verificada no código do Godot; costuma ser sobre Apple/Core Text/Swift).
Caminhos do Godot são relativos a /Users/luan/Documents/GitHub/godot.

---

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**RES-05 (Pipeline de importação; "presets (ex.: 2D pixel)")** [V]
- Não existe preset "2D pixel". O importador de textura tem 3 presets: "2D/3D (Auto-Detect)", "2D", "3D" (`editor/import/resource_importer_texture.cpp:251-262`).
- Pixel art no Godot não é configuração de importação. Não há nenhuma opção de filtro nas opções do importador (lista em `resource_importer_texture.cpp:266-300`). O filtro vem de `rendering/textures/canvas_textures/default_texture_filter` (`core/config/project_settings.cpp:1866`; enum Nearest/Linear/Linear Mipmap/Nearest Mipmap; default 1 = Linear) e do `texture_filter` por CanvasItem. Para o Forge isso casa com o 3.4 "opções de amostragem": é uma config de projeto + override por sprite, não um preset de import.
- Defaults reais de 2D: `compress/mode` = Lossless (0; VRAM só no preset 3D), `mipmaps/generate` = false, `process/fix_alpha_border` = true (`:266,:278,:288`). `fix_alpha_border` e `premult_alpha` são opções que o catálogo ignora e que importam para o Metal com alpha pré-multiplicado (S1).
- O ciclo "import → .import → cache" (não descrito no catálogo) [V]: `foo.png.import` fica ao lado da fonte (versionado) com `[remap] importer, type, uid, path`, `[deps] source_file, dest_files`, `[params]` (`editor/file_system/editor_file_system.cpp:2940-3000`). O binário vai em `res://.godot/imported/<arquivo>-<md5 do CAMINHO>.ctex` (`core/io/resource_importer.cpp:541-543`), com um `.md5` (`source_md5`, `dest_md5`; `editor_file_system.cpp:697-745`). Reimporta se: md5 da fonte mudou, md5 dos destinos mudou, `importer_version` do importador subiu, ou o próprio `.import` mudou (`import_md5`, `:582-590`). Se o caminho muda, o cache muda de nome (reimporta), mas o UID continua porque mora no `.import`.

**RES-04 (UIDs: "AssetID")** [V]
- Imprecisão: o UID não é "um ID por asset" em um único lugar. Há três lugares: (a) cabeçalho `uid="uid://..."` em .tscn/.tres (`resource_format_text.cpp:1919-1925`); (b) `uid=` dentro do `.import` dos assets importados (`editor_file_system.cpp:2927-2929`); (c) arquivo lateral `<arquivo>.uid` para scripts/shaders e afins (`core/io/resource_loader.cpp:123,1430`).
- UID = inteiro de 63 bits, texto base-34 (`a-y0-8`, 'z' e '9' nunca usados por bug de compat; `core/io/resource_uid.cpp:38-50,65-80`). Recursos de texto recebem UID aleatório (`ResourceUID::create_id`, `:111-125`); assets importados recebem `create_id_for_path`, semeado por nome do projeto + caminho em minúsculas + md5 do arquivo (`:127-146`).
- O mapa UID→caminho é cache derivado: `.godot/uid_cache.bin` (`:187-200`), reconstruível por varredura (`scan_for_uid_on_startup`, `:189-196`). A referência guarda UID **e** caminho; se o UID não resolve, cai no caminho com aviso (`resource_format_text.cpp:478-505`). Esse "UID + caminho de reserva" é o mecanismo central de estabilidade; o catálogo só diz "referências estáveis a renomeações".
- A prioridade "P1" é inconsistente com o uso: a Fase 1 (prefabs, texturas) já precisa decidir isso (ver seção 3).

**RES-01 (`Asset` "referência com cache")** [V]
- O cache do Godot é **fraco**: `HashMap<String, Resource*>` (`core/io/resource.h:197-201`); o recurso sai do cache quando o último `Ref` morre (`resource.cpp:89-102`). Um "cache" forte no `AssetStore` não tem paridade e vaza memória. `ResourceLoader` tem 5 modos de cache (IGNORE, REUSE, REPLACE, IGNORE_DEEP, REPLACE_DEEP; `doc/classes/ResourceLoader.xml:175-187`).
- Falta `duplicate_deep(DeepDuplicateMode NONE/INTERNAL/ALL)` e as flags de propriedade `ALWAYS_DUPLICATE/NEVER_DUPLICATE` (`doc/classes/Resource.xml:72,195-203`). "`duplicate()`" sozinho hoje tem semântica de 3 níveis.
- `local_to_scene` existe (`resource_local_to_scene`), mas o método `setup_local_to_scene` está marcado deprecated no XML ("só deve ser chamado internamente"). [V]. A implicação para ECS (componentes são valores, então "compartilhado vs local" vira decisão de API) é [I].

**RES-02 (`load`, `preload`, `ResourceLoader`, `ResourceSaver`)** [V]
- `preload` é construção do GDScript (compilação), não do `ResourceLoader`; não tem equivalente útil em Swift.
- Faltam no detalhe: `load_threaded_request/get_status/get` com `ThreadLoadStatus`, `exists`, `has_cached`, `get_cached_ref`, `get_dependencies`, `get_resource_uid`, `list_directory` (necessário porque em build exportado não há listagem real de pasta), `add_resource_format_loader`. ResourceSaver: 7 flags (`RELATIVE_PATHS, BUNDLE_RESOURCES, CHANGE_PATH, OMIT_EDITOR_PROPERTIES, SAVE_BIG_ENDIAN, COMPRESS, REPLACE_SUBRESOURCE_PATHS`) e `set_uid`.

**RES-08 (Recarga a quente; "observador de arquivos")** [V]
- O Godot **não usa observador do SO**. O editor varre (mtime + md5) ao ganhar foco (`editor/editor_node.cpp:1100-1107`) e, opcionalmente, a cada 0,5 s (`:9013-9016`, setting `import_resources_when_unfocused`). O jogo em execução recebe a lista de arquivos pelo depurador (`scene/debugger/scene_debugger.cpp:382,733` `reload_cached_files`). Recarga de recurso é **in-place**: `Resource::reload_from_file` carrega com CACHE_MODE_IGNORE e faz `copy_from` (`core/io/resource.cpp:263-276`), preservando a identidade do objeto que outros já referenciam.
- Portanto FSEvents não é obrigatório para paridade; e "F5.07 recarga ao salvar" se sobrepõe à Fase 7 (ver seção 4).

**RES-07 (Dependências; "mover/renomear sem quebrar")** [V]
- Isso não é mágica em runtime: o editor reescreve os arquivos que dependem (`ResourceLoader::rename_dependencies`, `editor/file_system/dependency_editor.cpp:96-100`; implementado no formato texto) e o UID serve de rede de segurança. Para tornar `get_dependencies` barato, o .tscn põe todos os `[ext_resource]` no topo (ver seção 3). Fora do editor (git mv), só o UID salva.

**RES-10 (compressão de textura)** [V] menor
- No Godot, 2D por padrão é **Lossless** (PNG/WebP dentro do .ctex, descomprimido em RGBA no carregamento); VRAM comprimida é default só no preset 3D (`resource_importer_texture.cpp:266`). Modos: Lossless, Lossy, VRAM Compressed, VRAM Uncompressed, Basis Universal. Variantes por plataforma vão em `path.<feature>=` no `.import` (`core/io/resource_importer.cpp:76-86`).

**RES-03 (`DataAsset` em `.forge.res.json`)** [V] de modelo
- No Godot `.tres` e `.tscn` são o **mesmo formato** com cabeçalhos diferentes (`[gd_resource ...]` vs `[gd_scene ...]`), e `PackedScene` é um `Resource` (`resource_format_text.cpp:1912-1920`). Extensões/schemas separados para cena e recurso (como o catálogo sugere) são uma escolha divergente; ver seção 3.

**DAT-02 (`ConfigFile`/`ProjectSettings` → `UserDefaults`/`forge.project.json`)** [V]
- `ConfigFile` é um arquivo INI em caminho arbitrário (seções/chaves, valores no sintaxe de Variant, com `load_encrypted*`; `core/io/config_file.cpp`, 339 linhas). `UserDefaults` é um plist em Library/Preferences, sem caminho controlável, nem versionamento. São coisas diferentes.
- `ProjectSettings` não é configuração do usuário: é `project.godot` (INI, `config_version=5`, `core/config/project_settings.h:164`), lido no boot, com defaults **omitidos** do arquivo, sobrescrita por tag de feature (`setting.ios=`; `project_settings.cpp:317-341,396-422`), `override.cfg` (`:716,771,795`) e versão binária `project.binary` (magic "ECFG", `:934`) no export.

**DAT-03 (JSON `stringify/parse`, `var_to_str`, `var_to_bytes` → `Codable`)** [V]
- `JSON.parse` do Godot lê **todo número como double** (`core/io/json.cpp:393`): inteiros acima de 2^53 perdem precisão. O `stringify` tem `sort_keys` default true e `full_precision` default false (`json.cpp:590,606`). `var_to_str` NÃO é JSON: é o VariantWriter (sintaxe `Vector2(1, 2)`, usada no .tscn). `Codable` não substitui `var_to_bytes` (binário com tag de tipo).

**TXT-01 (Label no mundo)** [V]
- `Label` é um `Control` (`scene/gui/label.h:36`), não um nó de mundo; o Godot 2D não tem "label no mundo" sem layout de Control (só `Label3D` em 3D). É só um mapeamento conceitual aceitável, mas não é "paridade".
- `line_spacing` NÃO é propriedade do Label: vem de `LabelSettings.line_spacing` ou da constante de tema (`scene/gui/label.cpp:434`).
- Faltam propriedades reais (`label.cpp:1623-1655`): `autowrap_trim_flags`, `justification_flags`, `paragraph_separator`, `ellipsis_char`, `uppercase`, `tab_stops`, `lines_skipped`, `resize_font_to_fit` (+ `minimum_font_size`/`maximum_font_size`), `visible_characters_behavior`, `text_direction`, `language`, `structured_text_bidi_override(+options)`, `vertical_alignment` com "Fill", `horizontal_alignment` com "Fill".

**TXT-02 (LabelSettings)** [V]
- Faltam `line_spacing`, `paragraph_spacing` e os **efeitos empilhados** `stacked_outline_*` / `stacked_shadow_*` (array de contornos/sombras; `scene/resources/label_settings.cpp:95-124`).

**TXT-03 (`visible_characters`, `visible_ratio`)** [V]
- Semântica depende de `visible_characters_behavior` (5 modos: antes/depois do shaping, glifos LTR/RTL/layout; `label.cpp:1648`; `servers/text/text_server.h:91-92` `VC_CHARS_BEFORE/AFTER_SHAPING`). Em texto com ligaduras/RTL, "caractere" não é "glifo". Precisa ser decidido quando se escolhe Core Text (CTRun dá glifos, não caracteres 1:1).

**TXT-04 (Fontes)** [V]
- Formatos de fonte dinâmica: ttf, ttc, otf, otc, woff, woff2, pfb (`editor/import/resource_importer_dynamic_font.cpp:50-56`). O catálogo lista "TTF/OTF/WOFF".
- Bitmap: BMFont `.fnt`/`.font` (`resource_importer_bmfont.cpp:48-49`) **e** o importador "ImageFont" (grade de imagem + `character_ranges`, `columns`, `rows`, `kerning_pairs`; `resource_importer_imagefont.cpp:65-77`), que o catálogo não cita.
- "MSDF/SDF": só existe **MSDF** (msdfgen; `multichannel_signed_distance_field`, `msdf_pixel_range` default 8 no importador, `msdf_size` 48; `resource_importer_dynamic_font.cpp:121-123`; no server `msdf_range=14`, `text_server_adv.h:~290`). Não há SDF simples.
- Hinting: `None/Light/Normal` + variantes "exceto fontes pixel" (default 3 = "Light (Except Pixel Fonts)"; `:128`). Antialiasing: None/Gray/**LCD** com 4 layouts de subpixel (`text_server.h:52-63`). Subpixel positioning: Disabled/Auto/½ px/¼ px (`text_server.h:166-170`). Há ainda `oversampling`, `keep_rounding_remainders`, `force_autohinter`, `allow_system_fallback`, `modulate_color_glyphs`, `fixed_size` + `fixed_size_scale_mode` (Disabled/Integer/Fractional), `language_support`, `script_support`, `opentype_features`.
- Fonte do sistema: `SystemFont` existe (`font_names`, `font_weight`, `font_stretch`, `font_italic`; `font.cpp:3293-3296`). No macOS o Godot usa **Core Text só para enumerar/casar fontes** (`platform/macos/os_macos.mm:587,673-681`), e renderiza com FreeType+HarfBuzz. Não há referência de rasterização por Core Text no Godot.

**TXT-05 (Texto complexo → Core Text)** [V]
- O Godot tem 2 TextServers: `TextServerAdvanced` (HarfBuzz + ICU `ubidi_*` + iteradores de quebra + dados ICU embutidos; `modules/text_server_adv/text_server_adv.cpp`, 8503 linhas) e `TextServerFallback` (5419 linhas; só `SIMPLE_LAYOUT`, `FONT_BITMAP`, `FONT_DYNAMIC`, `FONT_MSDF`: sem bidi, sem shaping, sem fontes variáveis; `text_server_fb.cpp:71-86` vs `text_server_adv.cpp:338-358`). A paridade "árabe/hebraico/emoji" é do Advanced.
- Justificação tem flags (kashida, word bound, trim, skip last line...; `text_server.h:79-87`) e o Label as expõe.

**TXT-06 (RichText)** [V]
- Efeitos embutidos: `fade, shake, wave, tornado, rainbow` **e `pulse`** (`scene/gui/rich_text_label.h:94-99`). `[align]` não é tag solta: o alinhamento vem de `[left] [center] [right] [fill]` e da opção `align=` em `[p]`, `[img]`, `[table]`, `[cell]` (`rich_text_label.cpp:6105-6446`). Tags não citadas: `bgcolor, fgcolor, outline_color, outline_size, font, otf/opentype_features, lang, hint, dropcap, p, indent, ol/ul, table/cell, hr, char, lb/rb` e as de controle bidi (`lre, rlo, lri, fsi, ...`). Sinais: `meta_clicked`, `meta_hover_started`, `meta_hover_ended`.
- Tamanho: `rich_text_label.cpp` tem 8745 linhas (a maior unidade da área).

**TXT-07 (`draw_string`)** [V]
- `Font::draw_string` tem um cache LRU de `TextLine`/`TextParagraph` indexado por (texto, tamanho, largura, flags, direção, orientação) (`scene/resources/font.h:48-85`). Sem esse cache, "texto por código" re-shapeia todo quadro. Isso é requisito de desempenho para `ShapeDraw.text`.

**TXT-08 / I18N-01 (`tr()`, String Catalogs)** [V] para Godot, [I] para Apple
- [V] Godot: `Label` etc. traduzem automaticamente o texto (`Node.auto_translate_mode` INHERIT/ALWAYS/DISABLED; `scene/main/node.h:131-133`; `NOTIFICATION_TRANSLATION_CHANGED`, `label.cpp:797`). O catálogo só menciona `tr()`. CSV com colunas `?context`, `?plural`, linha `?pluralrule` (`resource_importer_csv_translation.cpp:96-167`); PO e MO binário (`core/io/translation_loader_po.cpp:47,362-363`); fallback de locale configurável (`internationalization/locale/fallback`, `translation_server.cpp:603`). Plural por fórmula `nplurals` por locale (`core/string/locales.h`).
- [I] `.xcstrings` é extraído em tempo de compilação pelo Xcode a partir de `String(localized:)`/`Text("...")` no código Swift; strings dentro de `.forge.json` (ex.: `Text.string`) NÃO são extraídas pelo Xcode. E a troca de idioma em runtime (I18N-02) não é nativa de `Bundle`. Precisa de extrator próprio e de uma camada de lookup própria.

**I18N-03 (remapeamento de recursos por idioma)** [V] correto. O Godot usa o setting `internationalization/locale/translation_remaps` (`core/io/resource_loader.cpp:1442-1480,1559-1575`) e recarrega os recursos remapeados ao mudar o locale (`reload_translation_remaps`, `:1542`). Nota: o recurso remapeado é marcado (`set_as_translation_remapped`) para recarga.

**I18N-06 (pseudo-localização)** [V] existe de fato: `internationalization/pseudolocalization/*` com acentos, vogais duplas, bidi falso, razão de expansão, prefixo/sufixo (`translation_server.cpp:604-611`). Prioridade P3 é plausível, mas é ferramenta de QA barata (S) e muito útil junto com TXT-05.

**CORE-15 (Configurações do projeto)** [V]
- Catálogo diz P1; o roadmap só entrega em F5.16 (Onda 5). Mas várias features anteriores dependem (seção 4).
- Lista real a cobrir: `display/window/stretch/{mode: disabled|canvas_items|viewport, aspect: ignore|keep|keep_width|keep_height|expand, scale, scale_mode: fractional|integer}` (`project_settings.cpp:1806-1809`), `physics/common/physics_ticks_per_second` (60), `max_physics_steps_per_frame` (8), `physics_jitter_fix` (0,5) (`main/main.cpp:2234-2236`), `layer_names/2d_physics/layer_N` (`scene/register_scene_types.cpp:1320`), input map em `input/*` (`project_settings.cpp:1680`), `rendering/textures/canvas_textures/default_texture_filter`. "Autoloads" não se aplica ao Forge (não há nós); o equivalente seriam recursos/sistemas globais.

**SCN-02 (Cena como arquivo)** [V]
- A descrição está correta em linhas gerais. Precisões: (1) o formato tem `format=3` ou `format=4` escolhido na hora de salvar: usa 3 (compat) a menos que o conteúdo exija 4 (`PackedVector4Array` ou `PackedByteArray` > 64 bytes; `resource_format_text.cpp:1698-1706,1919`); constante atual `FORMAT_VERSION = 4`, `FORMAT_VERSION_COMPAT = 3` (`resource_format_text.h:46,48`). (2) `load_steps` foi **removido do escritor**: o cabeçalho hoje é `[gd_scene format=3 uid="uid://..."]` (`:1917-1927`); o loader o ignora, e arquivos antigos de teste ainda o trazem (`modules/gdscript/tests/scripts/completion/get_node/get_node.tscn:1`). (3) Faltam no catálogo as seções `[editable path=...]`, `instance=`, `groups=[...]`, `index=`, `owner=`, `unique_id=` (ID estável do nó, versão exata de introdução não verificada) e `parent_id_path`/`owner_uid_path` (`resource_format_text.cpp:1735-1800,1860-1868`).

**Itens corretos (conferidos)**: RES-06 (res:// vs user://; PCK somente leitura), RES-09 (`EditorImportPlugin`), RES-11 (`modules/theora` existe), DAT-01/07/08/09 (APPLE), I18N-03/05.

---

## 2. ITENS FALTANDO

| Item (nome) | O que faz | Prior. sugerida | Fonte |
|---|---|---|---|
| Recursos ausentes/desconhecidos (`MissingResource`, `MissingNode`) | No editor, classe desconhecida vira placeholder que guarda as propriedades e as regrava no save (`META_MISSING_RESOURCES`); em runtime, dependência ausente falha a carga (`ERR_FILE_MISSING_DEPENDENCIES`) salvo `set_abort_on_missing_resources(false)`. Catálogo não tem; o plano 1.3/1.4 tem a ideia só para componentes. | P1 (Fase 1) | `core/io/missing_resource.cpp` (93), `scene/main/missing_node.cpp` (142), `resource_format_text.cpp:565-700,2059-2100`, `editor/editor_node.cpp:8543,8646`, `core/io/resource_loader.cpp:1677` |
| Arquivo `.uid` lateral e detecção de UID duplicado | UID para arquivos sem cabeçalho; ao copiar arquivo com UID, o editor sorteia novo (`Duplicate UID detected`) | P1 | `resource_loader.cpp:123,1430`; `editor_file_system.cpp:927,1399,3139` |
| IDs locais de sub-recursos e persistência deles | `sub_resource id="Tipo_xxxxx"`, `ext_resource id="N_xxxxx"`; o editor memoriza o ID por caminho (`get_id_for_path`) para que salvar de novo não gere diff; export não editor numera 1..N | P1 (desenho do formato) | `resource_format_text.cpp:1925-1960,2031-2050`; `core/io/resource.h:203` |
| Semente determinística de IDs em importadores | `Resource::seed_scene_unique_id(path.hash())` antes de salvar | P2 | `resource_format_text.cpp:1868` |
| Regra de omissão de valores padrão | Propriedade igual ao default não é gravada (`PropertyUtils::get_property_default_value`); objeto nulo não é gravado; evita diff e dá compat futura | P1 (desenho) | `resource_format_text.cpp:2105-2122` |
| Normalização numérica (`rtos_fix`) | `-0` vira `0`; float de 32 bits é impresso como float (sem dígitos lixo); notação científica que faz ida e volta exata | P1 (desenho) | `core/variant/variant_parser.cpp:1853-1872` |
| Carregador em threads com dependências | ext_resources são disparados em paralelo no início; `ResourceLoader::load_threaded_*`, `LoadToken`, modos de cache | P1 (3.4/F5.02) | `resource_loader.cpp` (1805 linhas), `resource_format_text.cpp:505-520` |
| `ResourceFormatLoader/Saver` | Pontos de extensão de formato (binário `.scn/.res` no export; `.remap` texto→binário) | P2 | `core/io/resource_loader.h:48`, `resource_format_binary.cpp` (2468), `resource_loader.cpp:1442-1530` |
| Formato binário de export | O Godot converte texto para binário no export; runtime não parseia .tscn | P1 (decisão) | `resource_format_binary.cpp`, `.remap` |
| Grupo de importação (`group_file`) | Vários fontes num só destino (atlas): reimporta o grupo inteiro | P1 para `forge atlas` | `core/io/resource_importer.cpp` (`get_option_group_file`), `editor_file_system.cpp:2610`, `editor/import/resource_importer_texture_atlas.cpp:84-97` |
| Importador de atlas do Godot (Region/Mesh2D, trim de alfa) | Empacota PNGs num `atlas_file`; gera AtlasTexture por fonte; modo Mesh2D usa polígono do alfa e empacota formas (`EditorAtlasPacker::chart_pack`) | P2 (3.4 só precisa de retângulos) | `resource_importer_texture_atlas.cpp` (406), `editor_atlas_packer.cpp` (249) |
| Importador SVG | `base_scale`, `saturation`, `color_map`, `fix_alpha_border`, `premult_alpha` | P2 | `editor/import/resource_importer_svg.cpp:70-75`, `modules/svg/image_loader_svg.cpp` |
| `DPITexture` (vetorial a qualquer escala) | Textura SVG rerrasterizada conforme oversampling do viewport | P2 | `scene/resources/dpi_texture.cpp` (418) |
| ImageFont, BMFont e DynamicFont importers | Ver TXT-04 | P1 (BMFont), P2 | `resource_importer_imagefont.cpp` (383), `resource_importer_bmfont.cpp` (113), `resource_importer_dynamic_font.cpp` (300) |
| Defaults de importação por projeto | `importer_defaults/<importer>` no project.godot aplica presets por tipo | P2 | `editor_file_system.cpp:2914-2921` |
| `importer_version` / `valid=false` | Forçar reimportação quando o importador muda; marcar import inválido | P1 (RES-05) | `editor_file_system.cpp:646,686,2948` |
| Escrita atômica | `FileAccess::set_backup_save`: grava em arquivo temporário e renomeia | P1 (SaveStore, cena, config) | `core/io/file_access.h:270`, `drivers/unix/file_access_unix.cpp:118-218` |
| Resource packs (PCK) / patches / mods | `ProjectSettings.load_resource_pack`, `PCKPacker`, `FileAccessPack/Patched` | P3 (DLC/mod); relevante para visionOS/App Store? [I] | `core/io/pck_packer.cpp`, `file_access_pack.cpp` (750), `doc/classes/ProjectSettings.xml:169` |
| `override.cfg` e overrides por feature | `setting.ios=...` por plataforma/depuração | P2 (útil para Apple: macOS vs iOS vs tvOS) | `project_settings.cpp:317-341,396-422,716-851` |
| `config_version` e `config/features` do projeto | Versão do formato de projeto e do engine que o criou, para migração | P1 (CORE-15) | `project_settings.h:164`, `project_settings.cpp:979-1000` |
| `TranslationDomain` | Domínios de tradução separados (editor vs projeto) | P3 | `core/string/translation_domain.cpp` (556) |
| `OptimizedTranslation` | Tradução comprimida/hasheada para export | P3 | `core/string/translation.h`, `optimized_translation.cpp` |
| Extração de strings traduzíveis de cenas (POT) | `EditorTranslationParserPlugin` varre cenas/scripts | P1 (I18N-01) | `editor/translations/editor_translation_parser.cpp` |
| `TextLine` / `TextParagraph` como recursos | API de layout reutilizável (medir, quebrar, hit-test, alinhar); base do `draw_string` | P1 | `scene/resources/text_line.cpp` (507), `text_paragraph.cpp` (1183) |
| Medição de texto | `Font.get_string_size`, `get_multiline_string_size`, `get_wordwrap_string_size`, `get_ascent/descent/height` | P1 (3.9: HUD/caixas de diálogo) | `scene/resources/font.cpp`, `doc/classes/Font.xml` |
| `FontVariation` | `variation_opentype`, `embolden`, `transform` (skew), `spacing_glyph/space/top/bottom`, `baseline_offset`, `face_index` | P2 | `font.cpp:2937-2955` |
| Cadeia de fallback por fonte + por idioma/script | `Font.fallbacks`, `allow_system_fallback`, `language_support`, `script_support` | P1 (I18N-04) | `font.cpp:108`, `resource_importer_dynamic_font.cpp:133-143` |
| Sistema de oversampling de fonte | Fator por viewport (ex. `content_scale_factor` / escala de retina), cache separado por nível ref-contado | P1 (3.9) | `text_server_adv.h:~268-280`, `text_server_adv.cpp:4254-4290`, `scene/main/viewport.h:252-254` |
| Contorno/sombra de texto como rasterização própria | Contorno via `FT_Stroker`; sombra = segundo desenho | P1 (TXT-02) | `text_server_adv.cpp:1517-1523` |
| Bidi estruturado | `structured_text_bidi_override` (URI, arquivo, e-mail, lista, custom) | P3 | `label.cpp:1654`, `text_server.h` |
| Glifos coloridos (emoji) e `modulate_color_glyphs` | Glifos RGBA ignoram a cor do texto por padrão | P1 (emoji) | `text_server_adv.cpp:4319-4322` |
| `Translation` plural/`tr_n` com regras por locale e `?pluralrule` | Ver I18N | P1 | `resource_importer_csv_translation.cpp:150`, `locales.h` |
| Formatação de números por locale | `TranslationServer.format_number/parse_number/get_percent_sign` | APPLE (Foundation) | `translation_server.cpp:747-749` |
| `ResourcePreloader` | Nó que pré-carrega sub-recursos por nome | P3 (sem equivalente útil em ECS) | `doc/classes/ResourcePreloader.xml` |
| `Placeholder*` (`PlaceholderTexture2D`, etc.) | Recurso substituto quando o original falta (ex.: builds servidor) | P3 | `scene/resources/placeholder_textures.cpp` |
| JSON como recurso | `.json` carregado como `JSON` Resource com `data` | P3 | `core/io/json_resource_format.cpp` |
| `ConfigFile` criptografado | `load_encrypted(_pass)`/`save_encrypted` | P2 (DAT-06) | `core/io/config_file.cpp`, `file_access_encrypted.cpp` (325) |

---

## 3. LIÇÕES DE ARQUITETURA

### 3.1 O que o .tscn/.tres ensina para o .forge.json

**Estrutura** [V]:
```
[gd_scene format=3 uid="uid://..."]            <- cabeçalho de 1 linha
[ext_resource type="Texture2D" uid="uid://..." path="res://a.png" id="1_abc12"]   <- TODOS no topo
[sub_resource type="Gradient" id="Gradient_x9k2p"]   <- sub-recursos embutidos, em ordem de dependência
offsets = PackedFloat32Array(0, 1)
[node name="Root" type="Node2D"]                <- nós em pré-ordem; props 1 por linha
[node name="Sprite" type="Sprite2D" parent="."]
texture = ExtResource("1_abc12")
[connection ...]  [editable path="..."]
```
- **Uma propriedade por linha, cabeçalhos de seção de 1 linha.** É o motivo do bom diff no git e do bom merge: mudar 1 propriedade toca 1 linha; adicionar nó adiciona um bloco contíguo. Um JSON com indentação padrão expande `[0,0]` em 4 linhas; para preservar a propriedade "1 campo = 1 linha" o escritor do Forge precisa ter regra de "folha inline" (vetores/cores numa linha). O exemplo do PLANO (`"transform": {"position":[0,0],...}` em 1 linha) sugere isso, mas a regra não está escrita nos itens 1.1/1.2.
- **Ordem das propriedades = ordem de declaração da classe, não alfabética** (`for pi in property_list`, `resource_format_text.cpp:2060-2110`). O PLANO escolhe "chaves ordenadas" (alfabética). Alfabética é determinística sem depender do código, mas joga `name`/`type` no meio de tudo; e reordenar campos no Swift não muda o arquivo (vantagem). Decisão a registrar: ordem canônica = alfabética (simples) ou ordem do registro de componentes (legível). [I] sobre o trade-off.
- **Omissão de defaults** (`:2105-2122`): o que é igual ao default não é gravado. Dá diff mínimo e compat para frente (campo novo com default não quebra arquivos antigos nem gera diff). O exemplo do PLANO grava `"scale":[1,1]`, `"rotation":0` explícitos. Decidir antes da Fase 1: default omitido ou explícito (afeta 1.2, 1.3, 1.7 e o `forge fmt`).
- **Números** (`variant_parser.cpp:1853-1872`): `-0` vira `0` ("para não irritar o git"), floats de 32 bits são impressos como floats (sem lixo de double), notação que faz ida e volta exata. O PLANO diz "números com precisão fixa": precisão fixa é **lossy** ou gera lixo; o certo é "menor representação que faz ida e volta exata, em Float32 quando o campo é Float, sem `-0`, sem NaN/Inf". O item S4 deve testar isso. [V] para o Godot; a sugestão de usar o `description` do `Float` do Swift (que já é shortest-round-trip) é [I].
- **Números grandes/IDs**: o JSON do Godot só tem double (`json.cpp:393`). UIDs de 63 bits ou IDs grandes devem ir como **string** no .forge.json; jq/JS/Python vão corromper inteiros > 2^53. [V]+[I].

**IDs e identidade** [V]:
- Cada recurso externo tem `uid` **e** `path`; carregar prefere o UID e cai no caminho se o UID não resolve (`resource_format_text.cpp:478-505`).
- `id` local (`1_abc12`, `Gradient_x9k2p`): o prefixo numérico de ext_resource mantém a ordem (para carga paralela); o sufixo aleatório de 5 caracteres (`resource.cpp:133-165`) é "único o bastante". Para não gerar diff ao salvar, o editor guarda o ID por caminho (`ResourceCache::resource_path_cache`, `resource.h:203`; usado em `resource_format_text.cpp:1925-1960`). Sem isso cada salvamento mudaria todos os IDs. Lição: IDs locais precisam ser **persistidos pelo modelo** (o Forge já quer IDs estáveis de entidade, bom) e nunca recalculados ao salvar.
- Nós (versões recentes): identidade por **caminho** (`parent="Enemy/Weapon"`), com `unique_id` inteiro aleatório e `parent_id_path`/`owner_uid_path` como rede de recuperação quando o caminho muda (`packed_scene.cpp:1168-1192,1455-1479,2010-2060`). Ou seja: sobrescritas em instâncias são indexadas por caminho de nome e o Godot teve que adicionar IDs depois para sobreviver a renomeações. O Forge já começa com IDs estáveis (correto); a lição é que o **prefixo de instância** do PLANO precisa ser por ID, nunca por nome/índice, e que `overrides` precisam dizer o que acontece se o alvo sumiu (erro? aviso + preservar?).
- **Sub-recursos embutidos vs externos**: o Godot permite os dois no mesmo arquivo e trata ambos com a mesma sintaxe de referência (`SubResource("id")` vs `ExtResource("id")`). Sub-recursos têm `path = "cena.tscn::id"` como caminho virtual (`resource_format_text.cpp:2050-2052`). Um recurso embutido vira "built-in" (`is_built_in`). Permite "Make Unique" e "Save As…" (promover para arquivo). [V]
- **Mesmo container para cena e recurso**: `[gd_scene]` e `[gd_resource]` só diferem no cabeçalho; PackedScene é Resource. Isso simplifica loader, cache, UID, dependências. O catálogo propõe `.forge.json` e `.forge.res.json` separados.

**Versão** [V]: `format=3|4` escolhido por conteúdo (mínimo necessário, `use_compat`), loader rejeita `fmt > FORMAT_VERSION` (`resource_format_text.cpp:1314,1348`). Vantagem: projetos abertos em versões diferentes do engine não geram diff de cabeçalho. O PLANO 1.7 só tem `version: 1` global; vale considerar "gravar a menor versão que expressa o conteúdo" [I]. `project.godot` tem `config_version` separado (5), e `config/features` guarda a versão do engine.

**Cena inválida / recurso ausente** [V]:
- Em runtime, por padrão, dependência ausente **aborta** a carga (`abort_on_missing_resource = true`, `resource_loader.h:164`; `resource_format_text.cpp:146-166`).
- No editor, `set_abort_on_missing_resources(false)` e `set_create_missing_resources_if_class_unavailable(true)` (`editor_node.cpp:8543,8646`): classes desconhecidas viram `MissingResource`/`MissingNode` que **guardam** as propriedades (`__missing_resources__`) e as regravam no save, sem perder dados. `notify_dependency_error` avisa a UI.
- Lição para 1.3/1.4/7.4: "preservar o desconhecido sem perda" só é garantido se o parser mantém o JSON cru do componente/propriedade desconhecido e o devolve no save; e precisa haver dois modos de carga (estrito para jogo exportado, tolerante para editor). O plano 1.3 já quer isso para componentes; falta para referências de asset ausentes (textura que sumiu) e para prefab ausente (1.5 diz "erro claro"; no editor deve virar placeholder preservando os overrides).

**Como o Godot facilita a carga** [V]: ext_resources no topo permitem (a) `get_dependencies` só lendo o cabeçalho (`resource_format_text.cpp:1003`), (b) disparar as cargas em paralelo antes de parsear o resto (`:505-520`), (c) `rename_dependencies` reescrevendo só o topo. Recomendação: o .forge.json deveria ter um bloco `assets`/`dependencies` no início (chave ordenada que o deixe no topo) [I].

**Formato texto vs binário no export** [V]: o Godot converte texto para binário na exportação (`resource_format_binary.cpp`, 2468 linhas; `.remap`). O runtime não parseia .tscn em produção. O Forge tem Gate 3 com 10 mil sprites e carga de cena; parsear JSON grande via `JSONDecoder` do Foundation pode ser caro [I]. Decisão a registrar: usar o JSON em runtime no MVP (OK) e deixar um formato empacotado para o plugin 8.2 ("forge pack").

### 3.2 Pipeline de importação do Godot (para RES-05 e 3.4)
[V] Fluxo: fonte (`a.png`) → `EditorFileSystem` detecta (mtime/md5) → `ResourceImporter.import()` escreve `.godot/imported/a.png-<md5caminho>.ctex` → escreve `a.png.import` (uid, type, path, params, `importer_version`) + `.md5` → loader de runtime abre `a.png` e o `ResourceFormatImporter` redireciona ao `.ctex` lendo `[remap]` do `.import` (`core/io/resource_importer.cpp:44-150`). O `[remap]` deve vir primeiro no arquivo "por desempenho" (`editor_file_system.cpp:2946`). Importadores declaram `get_format_version`, `get_priority`, `get_import_order`, `can_import_threaded`. `.godot/` fica fora do git; `.import` e `.uid` entram no git.
- Consequência para Fase 1/3.4: **o que a cena guarda é o caminho/UID da fonte** (`a.png`), nunca do artefato. Trocar o formato de cache nunca altera o .tscn. O Forge deve ter o mesmo contrato: `"texture": "hero.png"` (fonte), cache de atlas/compressão em diretório derivado e ignorado pelo git.
- Onde fica a configuração por asset (filtro? alfa pré-multiplicado? fatia de spritesheet? pivô)? No Godot: num arquivo lateral `.import` por asset. No Forge não existe equivalente planejado (3.4 cita "opções de amostragem" sem dizer onde moram). Decidir antes da 3.4: sidecar por asset (`hero.png.forgeimport`) vs. config no componente. O sidecar também é o lugar natural do UID para PNG/áudio.
- Interação com Metal/`fix_alpha_border`: ver RES-05.
- A separação "importador" (fonte → artefato, em build/editor) vs "loader" (artefato → runtime) é o que permite que RES-09 (importadores de terceiros: Aseprite, Tiled, LDtk) funcionem sem tocar no runtime.

### 3.3 O que o Forge precisa decidir ANTES da Fase 1
1. **Referência a asset na cena: só caminho, só UID, ou os dois?** Hoje: `"texture":"hero.png"` e `"prefab":"Enemy.forge.json"` (só caminho; relativo a quê? ao arquivo ou à raiz do projeto?). RES-04/F5.06 (Onda 5) transformaria tudo depois: migrar todas as cenas (1.7) e todos os `overrides` e os ids prefixados por caminho de instância (1.5). Recomendação forte: definir **desde o v1** o tipo de referência `{ "uid": "...", "path": "..." }` (ou string `uid://…` + caminho de reserva), mesmo que a 1ª implementação só resolva por caminho. [I] como recomendação; o modelo é [V].
2. **UID estável de recurso desde o v1?** Sim: a Fase 1 inclui prefabs, e prefab referencia outra cena. Sem UID, renomear `Enemy.forge.json` quebra todas as cenas que o instanciam; o Godot resolve com UID + reescrita em `rename_dependencies`.
3. **O schema separa cena de recurso?** O Godot usa 1 container com cabeçalhos diferentes. O catálogo propõe `.forge.json` e `.forge.res.json` (RES-03). Decidir se há 1 envelope `{ "kind": "scene"|"resource", "version":…, "uid":… }` ou 2 schemas. Envelope único reduz o trabalho de loader/cache/UID/dependências e permite que prefab = cena (como já é).
4. **Existem sub-recursos embutidos?** O Godot usa `sub_resource` muito (Gradient, Curve, SpriteFrames, TileSet, shapes de colisão, LabelSettings). No ECS do Forge componentes são valores, então "recurso compartilhado" só aparece para: materiais, fontes, SpriteFrames, TileSet, curvas, colisão compartilhada. Como RES-04 e F2.03/F2.05/F5.10/F4.x (`SpriteFrames`, `AnimationClip`, `Tileset`, `Curve`, `Gradient`) precisam de "objeto com dados complexos referenciado por várias entidades", o schema v1 precisa dizer se dá para embutir (`"shapes": {"s1": {...}}` com id local) ou se sempre é arquivo externo. Se nada for decidido, as Ondas 2-5 forçam v2 do schema. Isso é uma **dependência da Fase 1 que hoje só aparece na Onda 5 (RES-04)**.
5. **IDs locais**: formato, persistência (nunca recalcular), unicidade por arquivo, e como o ID de entidade dentro de prefab é derivado.
6. **Defaults omitidos ou explícitos**, **ordem das chaves**, **regra de folha inline**, **formato de número** (ver 3.1).
7. **Versão**: global vs mínima necessária; política de `version` futura (1.7 já cobre o erro explicativo).
8. **Modo de carga tolerante vs estrito** e o que `Validator` (1.4) devolve para asset ausente: a validação `entities[3].sprite.texture` exige um resolvedor de assets (raiz do projeto), que hoje só nasce na 3.4. Como `forge validate` (1.10) roda sem Metal, precisa de um `AssetResolver` em `ForgeCore/ForgeScene` já na Fase 1.
9. **Raiz do projeto / `res://`**: definir o esquema de caminhos (relativos à raiz do projeto, separador `/`, sem `..`) antes de 1.1; o Godot normaliza por `localize_path` (`project_settings.cpp`); SwiftPM `Bundle.module` com `.process` pode achatar ou renomear recursos [I], então o `AssetStore` (3.4) precisa de um mapeamento explícito caminho-de-projeto → URL no bundle.

### 3.4 Como o texto é renderizado no Godot (impacto em 3.9 e em Core Text)
[V] Pilha: `Label` → `TextParagraph`/`TextLine` (shaping cacheado) → `TextServer` (`shaped_text_*`) → por glifo `font_draw_glyph` → um quad texturizado por glifo no canvas (`text_server_adv.cpp:4254-4360`).
- **Cache de glifos**: por `(fonte, tamanho×64×oversampling, índice de glifo)`; o índice de glifo carrega bits extras: deslocamento subpixel em X (bits 27-28: 0..3 quartos de pixel; ou metades), e layout LCD (bits 24-26) (`:4294-4321`). Atlas por fonte/tamanho com texturas de 256..1024 px (MSDF até 2048), **shelf packing** (`ShelfPackTexture`, `find_texture_pos_for_glyph`, `:828-870`), formato RGBA8 para glifos coloridos, outro formato para gray; textura é enviada à GPU preguiçosamente ao primeiro desenho (`dirty`, `:4326-4345`). Com posição de pixel inteira (`scale == 1`) o Godot faz `floor()` da posição do glifo (`:4376-4379`).
- **Oversampling** (`servers/text/text_server.h:463-467`, `viewport.xml:385-388`): nível (múltiplos de 1/64) vem do viewport (`content_scale_factor`, override, stretch de SubViewport), **não do zoom da Câmera2D**; cada nível tem cache próprio ref-contado (`text_server_adv.h:~268`). Resultado: texto sob zoom de câmera no Godot fica borrado ou pixelado, a não ser que a fonte seja MSDF. Para o Forge (câmera com zoom é comum), decidir se o fator vem de `escala do display × zoom` (requer re-rasterizar quando o zoom muda, com histerese para não thrashar) ou se usa MSDF para texto de mundo. [V] para o Godot; a sugestão é [I].
- **MSDF**: rasteriza o contorno FreeType com `msdfgen` num tamanho-fonte fixo (`msdf_size` 48, range 8..14 px), desenha com shader próprio (`draw_msdf_rect_region`); ignora oversampling, antialiasing e subpixel (`:4276-4278`, `:4351-4356`). Contorno em MSDF é feito pelo shader; em bitmap, por `FT_Stroker` (`:1517-1523`).
- **Hinting/subpixel/LCD**: via FreeType (`FT_LOAD_TARGET_LIGHT/NORMAL`, `FT_RENDER_MODE_LCD`, `:1325-1404`).
- **Shaping**: HarfBuzz (`hb_*`), bidi: ICU `ubidi_*`, quebra de linha: iteradores ICU; fallback de fonte por cluster.
- **Cache de layout**: `Font` guarda LRU de `TextLine`/`TextParagraph` por (texto, tamanho, largura, flags…) (`font.h:48-85`). `Label` reaproveita um `TextParagraph` e só refaz quando "sujo".

**Impacto em 3.9 / escolha Core Text vs atlas próprio** [I, exceto quando indicado]:
- O catálogo opõe "Core Text + atlas" de forma correta como arquitetura: Core Text faz shaping/bidi/quebra (CTTypesetter, CTLine/CTRun) e o Forge faz atlas + cache. Isso elimina HarfBuzz+ICU (~MB de dados; `modules/text_server_adv/icu_data`, `thirdparty/icu4c`, `harfbuzz`) [V existência]. É compatível com o plano.
- O que o Core Text **não** entrega e o Forge terá de escrever (equivalentes ao Godot): atlas com empacotamento e invalidação; chave de cache com deslocamento subpixel e escala; oversampling/retina/zoom; contorno e sombra (CT não gera contorno de glifo preenchido; dá para `CTFontCreatePathForGlyph` + traçado); autowrap "arbitrary" e "word-smart"; ellipsis/trim/`text_overrun_behavior` (7 modos, `text_server.h:124-130`); `visible_characters` por glifo; justificação; tabulações; `line_spacing/paragraph_spacing`; emoji (glifos sbix têm bitmaps, não contornos: só rasterizam via CGContext).
- MSDF (TXT-04 P1 "SDF") exige contornos de glifo: `CTFontCreatePathForGlyph` dá `CGPath` → precisa de uma lib tipo msdfgen (C++, cabe num alvo SwiftPM); emoji e fontes bitmap não têm contorno.
- **Determinismo/testes**: rasterização do Core Text depende de versão do macOS, suavização de fonte e configuração de usuário; golden images de texto (0B.5, 3.5) podem variar entre runners de CI. O Godot evita isso trazendo FreeType embutido. Decisão: testes de texto com tolerância ou com fonte bitmap/MSDF controlada.
- **Risco de prazo**: 3.9 está descrito como "atlas de glifos, alinhamento, quebra de linha simples" (1 linha, sem estimativa própria), mas o próprio PLANO manda cortá-la do MVP se atrasar. Sem texto de mundo, o jogo de demonstração (4.1) só tem HUD em SwiftUI; dano flutuante, nomes sobre personagens e legendas no mundo ficam de fora. Spike S3 (0B.6) deve medir: custo de memória do atlas, glifos por segundo rasterizados, qualidade com `kCTFontOrientation`, suavização e Retina, emoji, e um caso de zoom.
- A pergunta "I18N-04 fallback por idioma" [I]: Core Text já tem lista em cascata por idioma (`CTFontCopyDefaultCascadeListForLanguages`), então o fallback é em grande parte automático.

---

## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA

**PLANO.md**
- **Fase 1 (1.1-1.10): falta decisão de referência de asset/UID.** Ver 3.3. O item 1.5 (prefab por caminho de arquivo, ID prefixado por caminho de instância) e o exemplo `"texture":"hero.png"` fixam o modelo sem UID. RES-04 (F5.06) vem na Onda 5 e exige "renomear sem quebrar": isso será uma migração v1→v2 em todas as cenas. Mover a *decisão de schema* (não a implementação completa) para antes de 1.1.
- **1.3 Registro de componentes vs sub-recursos**: nenhum item cobre "componente que referencia dados compartilhados" (ver 3.3 item 4). F2.03, F2.05, F5.10 e F4.x dependem disso.
- **1.4 Validador** (`entities[3].sprite.texture`): validar existência de asset requer resolvedor de caminho de projeto. O `AssetStore` só nasce na 3.4 (depois da Fase 3 começar). Incluir `AssetResolver` mínimo (sem Metal) em `ForgeScene` na Fase 1.
- **1.10 `forge validate`/`forge fmt`**: o `fmt` precisa das regras de omissão de default e inline. Ver 3.1.
- **3.4 (Texturas, atlas e assets)** cobre RES-01/02/05/06 em "1 a 5 dias" (regra do PLANO), mas junta: cache fraco, carga assíncrona, caminhos, atlas + CLI de empacotamento, amostragem. RES-05 (pipeline: sidecar, cache derivado, invalidação por hash, versão do importador) não tem etapa própria antes da F5.08 ("S"). O pipeline de import é pré-requisito do `forge atlas` (um importador em grupo, como `group_file` do Godot). Separar 3.4 em: 3.4a `AssetStore` + resolvedor; 3.4b pipeline de importação (sidecar/cache/hash); 3.4c atlas.
- **3.4 vs 3.7 vs 1.8**: 3.7 "carregar .forge.json inteiro" depende de 3.4 e 1.8; 3.4 não lista dependência em 1.x (resolvedor de referência).
- **3.9 (Texto)** fica depois do S3 (0B.6) e não depende explicitamente de 3.4 (fontes são assets; atlas de glifos usa a mesma infra de textura dinâmica). Também omite a dependência de CORE-15 (fator de escala/oversampling vem de stretch) e de 3.6 (zoom da câmera define qualidade). Sem I18N definido (chave vs literal) o componente `Text` do v1 pode precisar de mudança de schema (`"text": "..."` vs `"textKey"`), o que é mudança de schema pós-Gate 1.
- **Fase 2 (conversor .sks)**: `SKLabelNode` (fonte por nome, tamanho) é importado em 2.4 (`label`) para o componente `Text`, que só existe na 3.9. 2.4 deve emitir o schema de `Text` definido na Fase 1 ou o importador precisa guardar como componente desconhecido preservado. `SKTexture` por nome de atlas → referência de asset (mesma decisão de UID/caminho).
- **CORE-15 em 3.3/3.6/3.11**: passo fixo (3.3), políticas de aspecto/viewport (3.6: equivalente a `stretch/mode|aspect|scale_mode`) e remapeamento de ações (3.11) precisam de um arquivo de configuração do projeto. O PLANO nunca cria `forge.project.json` no MVP.

**ROADMAP_POS_MVP.md**
- **F5.16 (CORE-15, `forge.project.json`) na Onda 5, mas F1.09 (Onda 1) depende de "nomes de camadas no forge.project.json"**. Também F1.01 (ticks de física), 3.6, 3.11, SCN-14 (cena principal, F5.01). Mover F5.16 para antes da Onda 1 (ou para a Fase 3 junto de 3.3), tamanho S/M.
- **F5.06 (`DataAsset` + `AssetID`, RES-03/04): Onda 5, M, depende de 1.3.** É pré-requisito estrutural de F2.03/F2.05 (SpriteFrames/AnimationClip como assets referenciáveis), F5.10 (TileSet), F9.06 e de qualquer prefab seguro. Deve ser antes da Onda 2 ou absorvido na Fase 1 (a parte de UID). Estimativa M é baixa (ver seção 5).
- **F5.07 (dependências + recarga) vs Fase 7**: 7.1 escolhe o transporte (socket vs observador) e 7.2-7.3 aplicam diff ao `World`. F5.07 "recarga ao salvar" é a mesma necessidade em outro lugar. O Godot separa: varredura/reimportação é do sistema de arquivos; aplicar no jogo é do depurador remoto (ver RES-08). Unificar: F5.07 = verificador de dependências + reimportação; recarga no jogo = Fase 7.
- **F5.08 (protocolo de importadores) é Onda 5, mas F2.04 (importador Aseprite, Onda 2) e F5.13 (Tiled/LDtk) são importadores**, e F6.04 (importação de áudio) e F10.05 dependem dele. F2.04 só depende de F2.03. Mover F5.08 (e o pipeline RES-05) para antes de F2.04.
- **F5.09 (`SaveStore` e configurações, DAT-04/02)**: depende de 1.7, mas "configurações" (DAT-02) sem CORE-15 (F5.16) ficam no ar; e a escrita atômica (ver seção 2) não é mencionada. F7.11 (iCloud) depende de F5.09, correto.
- **F5.02 (carga assíncrona)** depende de F5.01, mas o essencial é o carregador assíncrono do `AssetStore` (3.4) e do grafo de dependências (ext_resources em paralelo, como no Godot); F5.01 não é pré-requisito do carregador.
- **F5.14 (cenas herdadas, SCN-04)** depende de 1.5. Se `overrides` já cobre "base + sobrescritas", F5.14 vira quase documentação; se não cobrir sobrescrita em nós aninhados (editable children, SCN-05), precisa ser definido em 1.5. [I]
- **F9.01-F9.07**: dependem de 3.9 (MVP, cortável) e não listam dependência em CORE-15, em F5.06/F5.08 (fontes bitmap/SDF entram pelo pipeline de importação; F9.02) nem no sistema de UID. F9.02 (bitmap+SDF) deveria depender de F5.08 (importador) e F9.05 (strings) de uma decisão de extração em cenas (não existe no roadmap). **F9.07 (TXT-07) depende de F1.19 (DebugDraw)**, mas `draw_string` é API pública de desenho e depende de 3.9, não de depuração. F9.05 "String Catalogs" falta a etapa de extração/lookup próprio (ver TXT-08/I18N-01).
- **F10.04/F10.05 (vídeo/compressão)**: F10.05 depende de F5.08 (ok). F10.04 depende de 3.4 (ok).

---

## 5. ESFORÇO

Linhas (`wc -l`) nos arquivos do Godot [V]:

| Área | Arquivo | Linhas |
|---|---|---|
| Formato texto | `scene/resources/resource_format_text.cpp` | 2239 |
| | `core/variant/variant_parser.cpp` | 2398 |
| | `scene/resources/packed_scene.cpp` | 2694 |
| | `core/io/resource_format_binary.cpp` | 2468 |
| Recursos | `core/io/resource.cpp` 899; `resource_loader.cpp` 1805; `resource_saver.cpp` 294; `resource_uid.cpp` 465; `resource_importer.cpp` 610; `missing_resource.cpp` 93; `scene/main/missing_node.cpp` 142 | ~4300 |
| Pipeline de import (editor) | `editor/file_system/editor_file_system.cpp` 3815; `editor/import/resource_importer_texture.cpp` 1126; `..._texture_atlas.cpp` 406; `editor_atlas_packer.cpp` 249; `..._dynamic_font.cpp` 300; `..._imagefont.cpp` 383; `..._bmfont.cpp` 113; `..._svg.cpp` 111; `..._csv_translation.cpp` 272 | ~6800 |
| Arquivos/dados | `file_access.cpp` 1123; `json.cpp` 1524; `config_file.cpp` 339; `project_settings.cpp` 1922 | ~4900 |
| Texto (servidor) | `servers/text/text_server.cpp` 2452; `text_server_extension.cpp` 1851; `modules/text_server_adv/text_server_adv.cpp` 8503; `modules/text_server_fb/text_server_fb.cpp` 5419 | ~18200 |
| Texto (recursos/UI) | `scene/resources/font.cpp` 3802; `text_line.cpp` 507; `text_paragraph.cpp` 1183; `label_settings.cpp` 399; `scene/gui/label.cpp` 1690; `scene/gui/rich_text_label.cpp` 8745 | ~16300 |
| Tradução | `core/string/translation.cpp` 287; `translation_domain.cpp` 556; `translation_server.cpp` 787; `core/io/translation_loader_po.cpp` 375; CSV importer 272 | ~2300 |
| Dependências de terceiros (não contadas) | HarfBuzz, ICU, FreeType, msdfgen, ThorVG em `thirdparty/` | n/d |

Contexto: o Godot usa ~2.4k linhas só para o `VariantParser` e ~8.5k só para o servidor de texto avançado. O Forge substitui boa parte com Codable/Core Text/Foundation, mas a quantidade de **comportamento** (casos de borda) é o que custa.

**Onde o Forge subestimou** (tamanho do roadmap: S ≤ 3 d, M ≤ 1 sem, L 2-3 sem, XL > 3 sem) — estimativa minha [I], com a evidência acima:

| Item | Estimado | Sugerido | Justificativa |
|---|---|---|---|
| PLANO 1.3 (registro + metadados + preservar desconhecido) | 1-5 d | M-L | Precisa cobrir o ciclo de MissingResource (guardar, regravar) e inspetor |
| PLANO 1.5 (prefabs + overrides + ciclos + runtime + IDs prefixados) | 1-5 d | L | `packed_scene.cpp` (2694) + instance/editable/inherit/id_path; é o coração da Fase 1 |
| PLANO 1.2 (escritor determinístico) | 1-5 d | M | Regras de inline, defaults, número, ordem (seção 3.1) |
| PLANO 3.4 | 1-5 d | L-XL (dividir) | AssetStore + pipeline de import + atlas + amostragem; Godot: ~6,8k linhas só no pipeline |
| PLANO 3.9 (atlas de glifos, alinhamento, quebra simples) | 1-5 d | L (XL com TXT-04 completo) | Atlas + oversampling + contorno/sombra + fallback + overrun/ellipsis + medição |
| F5.06 (`DataAsset` + `AssetID`) | M | L | UID + rename_dependencies + cache fraco + formato de recurso + migração de cenas |
| F5.07 (verificador + recarga) | M | L | Grafo de dependências + reescrita + reload in-place |
| F5.08 (protocolo de importadores) | S | M-L | É o pipeline de importação inteiro (hash, cache, sidecar, versão do importador, grupos) |
| F5.09 (`SaveStore`) | M | M | OK se incluir escrita atômica e migração |
| F5.16 (config do projeto) | M | S-M, mas mover de lugar | Simples; dependência cria risco, não tamanho |
| F9.02 (bitmap + SDF) | M | L | BMFont M; MSDF exige contornos (`CGPath`) + msdfgen + shader + atlas de 2048 |
| F9.03 (bidi/quebra/justificação) | M | M-L | CT ajuda, mas `visible_characters`, justificação, trim/ellipsis e autowrap são próprios |
| F9.04 (RichText) | L | XL | `rich_text_label.cpp` 8745 linhas; BBCode + ~30 tags + efeitos + tabelas + meta |
| F9.05 (String Catalogs + troca em runtime) | M | L | Extração própria de .forge.json, lookup runtime, plural (CLDR), contexto |
| F9.06 (remap por idioma) | S | S-M | Precisa de recarga de recursos remapeados ao trocar o locale |
| Resumo da Onda 9: "4-5 semanas" | 4-5 sem | 8-12 sem | Soma dos ajustes acima |
| Resumo da Onda 5: "10-12 sem" | | +3-5 sem | F5.06-F5.08 subestimados |
| Fase 1 "≈ 3 semanas" | 3 sem | 4-6 sem | 1.2, 1.3, 1.5, decisão de UID/sub-recursos |

**O que foi VERIFICADO vs. INFERIDO** (resumo): toda afirmação sobre comportamento do Godot cita arquivo:linha ou XML e foi lida nesta sessão. Marcadas [I]: tudo sobre Apple (Core Text, String Catalogs, SwiftPM Bundle, FSEvents), desempenho de `JSONDecoder`, as estimativas de esforço e as recomendações de desenho do .forge.json. Não li: `font.cpp` por completo, `rich_text_label.cpp` (só a lista de tags), a camada de UI do editor de import, nem rodei o Godot.
