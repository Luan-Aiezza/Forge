# Oráculo do Godot para a paridade de física

Os mesmos cenários (`scenarios.json`) rodam no Godot e no Forge; a diferença quadro a quadro mede a paridade.

1. **Forge:** `swift run -c release PhysicsSpike scenarios Docs/oracle/scenarios.json forge_results.json`
2. **Godot** (precisa do binário do Godot 4.x; **ainda não foi executado**, o script foi escrito sem ele):
   `godot --headless --path Docs/oracle -s godot_oracle.gd -- scenarios.json godot_results.json`
3. **Comparar:** `swift run PhysicsSpike compare godot_results.json forge_results.json`

Se `FORGE_GODOT_ORACLE=<godot_results.json>` estiver definida, o teste `GodotOracleComparisonTests` falha quando algum
cenário passa de 0,05 px de erro de posição ou muda `on_floor`/`on_wall`/`on_ceiling`.

Limites: o Godot decide a ordem dos candidatos de colisão pela BVH (o Forge usa a ordem de criação); empates de
profundidade podem escolher contatos diferentes. A plataforma móvel do Godot é um `StaticBody2D` com
`constant_linear_velocity` movido pelo script depois do personagem (o `AnimatableBody2D` com `sync_to_physics` integra
outra ordem).
