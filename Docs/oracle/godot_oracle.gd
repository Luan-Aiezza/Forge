# Oráculo do Godot para a paridade de física do Forge (S6 / etapa 0B.8). **NÃO TESTADO**: foi escrito sem o Godot à mão.
# Uso (Godot 4.x, a partir desta pasta):
#   godot --headless --path . -s godot_oracle.gd -- scenarios.json godot_results.json
# Depois: swift run PhysicsSpike compare godot_results.json forge_results.json
extends SceneTree

var scenarios: Array = []
var gravity := 980.0
var current := 0
var frame := 0
var character: CharacterBody2D
var moving: Array = []       # [{body, velocity}]
var inputs: Array = []
var vx := 0.0
var samples: Array = []
var results := {}
var out_path := "godot_results.json"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var scenarios_path: String = args[0] if args.size() > 0 else "scenarios.json"
	out_path = args[1] if args.size() > 1 else out_path
	var root = JSON.parse_string(FileAccess.get_file_as_string(scenarios_path))
	gravity = root.get("gravity", 980.0)
	Engine.physics_ticks_per_second = int(root.get("physics_ticks_per_second", 60))
	scenarios = root["scenarios"]
	_start_scenario()

func _make_shape(d: Dictionary) -> Shape2D:
	match d["type"]:
		"rect":
			var r := RectangleShape2D.new()
			r.size = Vector2(d["half"][0], d["half"][1]) * 2.0
			return r
		"circle":
			var c := CircleShape2D.new()
			c.radius = d["radius"]
			return c
		"capsule":
			var k := CapsuleShape2D.new()
			k.radius = d["radius"]
			k.height = d["height"]
			return k
	return null

func _start_scenario() -> void:
	for child in root.get_children():
		child.queue_free()
	moving.clear()
	samples = []
	frame = 0
	vx = 0.0
	var s: Dictionary = scenarios[current]
	inputs = s.get("inputs", [])
	for b in s["bodies"]:
		var body := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		cs.shape = _make_shape(b["shape"])
		if b.get("one_way", false):
			cs.one_way_collision = true
			cs.one_way_collision_margin = b.get("one_way_margin", 1.0)
		body.add_child(cs)
		body.position = Vector2(b["position"][0], b["position"][1])
		body.rotation = deg_to_rad(b.get("rotation_degrees", 0.0))
		if b["kind"] == "moving":
			var v := Vector2(b["velocity"][0], b["velocity"][1])
			body.constant_linear_velocity = v
			moving.append({"body": body, "velocity": v})
		root.add_child(body)
	var c: Dictionary = s["character"]
	character = CharacterBody2D.new()
	var ccs := CollisionShape2D.new()
	ccs.shape = _make_shape(c["shape"])
	character.add_child(ccs)
	character.position = Vector2(c["position"][0], c["position"][1])
	var p: Dictionary = c.get("params", {})
	if p.has("floor_constant_speed"): character.floor_constant_speed = p["floor_constant_speed"]
	if p.has("floor_stop_on_slope"): character.floor_stop_on_slope = p["floor_stop_on_slope"]
	if p.has("floor_block_on_wall"): character.floor_block_on_wall = p["floor_block_on_wall"]
	if p.has("slide_on_ceiling"): character.slide_on_ceiling = p["slide_on_ceiling"]
	if p.has("floor_snap_length"): character.floor_snap_length = p["floor_snap_length"]
	if p.has("max_slides"): character.max_slides = int(p["max_slides"])
	root.add_child(character)

func _physics_process(delta: float) -> bool:
	var s: Dictionary = scenarios[current]
	for i in inputs:
		if int(i["frame"]) == frame:
			if i.has("vx"): vx = i["vx"]
			if i.has("jump"): character.velocity.y = i["jump"]
	character.velocity.x = vx
	character.velocity.y += gravity * delta
	character.move_and_slide()
	for m in moving:
		m["body"].position += m["velocity"] * delta
	samples.append({
		"position": [character.position.x, character.position.y],
		"velocity": [character.velocity.x, character.velocity.y],
		"on_floor": character.is_on_floor(), "on_wall": character.is_on_wall(), "on_ceiling": character.is_on_ceiling(),
		"floor_normal": [character.get_floor_normal().x, character.get_floor_normal().y],
	})
	frame += 1
	if frame >= int(s["frames"]):
		results[s["name"]] = samples
		current += 1
		if current >= scenarios.size():
			var f := FileAccess.open(out_path, FileAccess.WRITE)
			f.store_string(JSON.stringify({"frames": results}, "  "))
			f.close()
			return true      # encerra
		_start_scenario()
	return false
