## ===== Actual actor movement against real warning/live caster laser =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0

## Run after autoloads initialize to avoid eager Player/GameState dependency compilation.
func _initialize() -> void:
	_run.call_deferred()

## Preserve every failure and return a failing process status.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CASTER_LASER_AI_FAIL " + label)

## Cover warning, firing, obstructed sideways exits and irrelevant far hazards for all roles.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var audio: Node = root.get_node("AudioManager")
	var silent_pool: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent_pool)
	for role: String in ["w", "kingslayer", "skullshatterer"]:
		for scenario: String in ["warning", "live", "wall", "far", "angled"]:
			await _case(role, scenario)
	await _solo_case()
	await _platform_case()
	await process_frame
	print("CASTER_LASER_AI_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

## Build actual bodies and AI scripts in an isolated open room, retaining real move_and_slide.
func _case(role: String, scenario: String) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skullshatterer" else "res://scene/actors/squad_actor.gd"))
	actor.set("role_id", role)
	actor.set("is_controlled", false)
	actor.position = Vector2(100, 100)
	room.add_child(actor)
	actor.shield_cells = 0
	var source: Variant = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	source.position = Vector2(20, 100)
	room.add_child(source)
	source.set_physics_process(false)
	source.remove_from_group(&"enemy")
	var wall: StaticBody2D = null
	if scenario == "wall":
		wall = StaticBody2D.new()
		wall.collision_layer = 1
		wall.position = Vector2(100, 80)
		var shape: CollisionShape2D = CollisionShape2D.new()
		var rectangle: RectangleShape2D = RectangleShape2D.new()
		rectangle.size = Vector2(100, 12)
		shape.shape = rectangle
		wall.add_child(shape)
		room.add_child(wall)
	if scenario == "far":
		actor.position = Vector2(200, 100)
	var laser: Variant = load("res://scene/chapter3/chapter3_caster_laser.gd").new()
	laser.source = source
	laser.target = actor
	## 激光转向 45°/s → 22.5°/s 后，25° 的偏角要 1.1 秒才扫到人，已经超出 AI 的危险预测窗口；
	## 偏角改小到 12°（≈0.53 秒扫到），场景仍然是"这条激光真的会打到我，必须让开"。
	laser.direction = Vector2.RIGHT.rotated(deg_to_rad(12)) if scenario == "angled" else Vector2.RIGHT
	laser._elapsed = 0.85 if scenario == "live" else 0.0
	laser._hit_left = 0.25
	room.add_child(laser)
	var brain: Node = load("res://scene/squad/squad_ai.gd" if role == "w" else "res://scene/squad/kingslayer_ai.gd" if role == "kingslayer" else "res://scene/squad/skull_ai.gd").new() as Node
	brain.set("target_body", actor)
	room.add_child(brain)
	await physics_frame
	await physics_frame
	var begin: Vector2 = actor.global_position
	var hp: float = actor.current_hp
	var first: Vector2 = actor.ai_move_input
	if scenario == "far":
		_check(first.is_zero_approx(), role + " outside 130 range remains still")
	else:
		_check(absf(first.y) > 0.6, role + " " + scenario + " immediate lateral movement")
	if scenario == "wall":
		_check(first.y > 0.0, role + " blocked upper corridor selects lower escape")
	for step: int in range(112):
		await physics_frame
	var moved: float = actor.global_position.distance_to(begin)
	if scenario == "far":
		_check(moved < 0.1 and actor.current_hp == hp, role + " safe range no unnecessary retreat")
	else:
		_check(absf(actor.global_position.y - begin.y) > 16.0, role + " " + scenario + " real body leaves beam line")
		_check(actor.current_hp == hp, role + " " + scenario + " avoids actual sweep damage")
	if scenario == "wall":
		_check(actor.global_position.y > 100.0, role + " wall bypass succeeds through real physics")
	print("CASTER_LASER_AI_CASE %s %s first=%s move=%.2f dy=%.2f hp=%.1f->%.1f" % [role, scenario, first, moved, actor.global_position.y - begin.y, hp, actor.current_hp])
	room.queue_free()
	await process_frame
	await physics_frame

## Single-player F1 controller shares the same actual escape selector.
func _solo_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.position = Vector2(100, 100)
	room.add_child(actor)
	var source: Variant = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	source.position = Vector2(20, 100)
	room.add_child(source)
	source.set_physics_process(false)
	source.remove_from_group(&"enemy")
	var laser: Variant = load("res://scene/chapter3/chapter3_caster_laser.gd").new()
	laser.source = source
	laser.target = actor
	room.add_child(laser)
	var brain: Node = load("res://scene/squad/ai_controller.gd").new() as Node
	brain.set("target_body", actor)
	room.add_child(brain)
	await physics_frame
	await physics_frame
	_check(absf(actor.ai_move_input.y) > 0.6, "solo controller breaks offensive/stuck lock for laser")
	for step: int in range(20):
		await physics_frame
	_check(absf(actor.global_position.y - 100.0) > 16.0, "solo real body escapes warning")
	room.queue_free()
	await process_frame

## Occupied fixed platforms are abandoned only if their actual exit is safer.
func _platform_case() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/skull_actor.gd"))
	actor.set("is_controlled", false)
	actor.position = Vector2(100, 124)
	room.add_child(actor)
	var platform: Variant = load("res://scene/world/tactical_platform.gd").new()
	platform.position = Vector2(100, 100)
	room.add_child(platform)
	await physics_frame
	_check(actor.request_platform_toggle(), "real skull mounts real platform")
	actor._transition_left = 0.0
	actor.mount_cooldown = 0.0
	var source: Variant = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	source.position = Vector2(20, 100)
	room.add_child(source)
	source.set_physics_process(false)
	var laser: Variant = load("res://scene/chapter3/chapter3_caster_laser.gd").new()
	laser.source = source
	laser.target = actor
	room.add_child(laser)
	var brain: Node = load("res://scene/squad/skull_ai.gd").new() as Node
	brain.set("target_body", actor)
	room.add_child(brain)
	for step: int in range(8):
		await physics_frame
	_check(not actor.is_elevated and actor.platform == null, "laser warning causes safe dismount")
	_check((actor.collision_mask & 16) != 0, "dismount preserves ground platform collision")
	room.queue_free()
	await process_frame
