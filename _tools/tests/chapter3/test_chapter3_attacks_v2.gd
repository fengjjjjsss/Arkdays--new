## ===== Actual actors verify finite sweeps and ordinary blast feedback =====
extends SceneTree

var _room: Node2D
var _checks: int = 0
var _failures: int = 0

## Begin after autoload setup.
func _initialize() -> void:
	call_deferred("_run")

## Record failures with a bounded process result.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("ATTACK_V2_FAIL: " + label)

## Real generated units with deterministic manual physics ticks.
func _spawn(key: String) -> Node2D:
	var unit: Node2D = (load(EnemyPaths.scene_path("enemy_" + key)) as PackedScene).instantiate() as Node2D
	_room.add_child(unit)
	unit.global_position = Vector2(184, 104)
	unit.set_physics_process(false)
	return unit

## Reset actual player defenses before checking a damage beat.
func _prepare(player: Node2D, position: Vector2) -> void:
	player.global_position = position
	player.set("current_hp", 10.0)
	player.set("shield_cells", 0)
	player.set("dev_invincible", false)
	player.set("is_invincible", false)
	player.set("dodge_protection_left", 0.0)
	player.set("is_downed", false)

## Verify telegraph, tracking cap, range, walls, cadence and cancellation.
func _run() -> void:
	await process_frame
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_process(false)
	_room.set_physics_process(false)
	var members: Array = _room.get("members")
	for actor: Node in members:
		actor.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	var w: Node2D = members[0] as Node2D
	var skull: Node2D = members[2] as Node2D
	_prepare(w, Vector2(201, 104))
	_prepare(skull, Vector2(201, 104))
	skull.set("is_elevated", true)
	var caster: Node2D = _spawn("sarkaz_caster")
	caster.set("_aim", Vector2.RIGHT)
	caster.call("_start_laser", w)
	var laser: Node2D = caster.get("_laser") as Node2D
	laser.set_physics_process(false)
	_check(is_equal_approx(float(laser.get("reach")), 130.0) and is_equal_approx(float(caster.call("_attack_range")), 130.0), "beam and attack acquisition shorten by 35 percent")
	_check(is_equal_approx(rad_to_deg((laser.get("direction") as Vector2).angle()), 25.0), "initial 25 degree aim offset")
	laser.call("_physics_process", 0.6)
	_check(float(w.get("current_hp")) == 10.0 and float(skull.get("current_hp")) == 10.0, "warning has no damage")
	_check(caster.call("_target_action_locked"), "warning locks owner target")
	laser.set("direction", Vector2.RIGHT)
	laser.call("_physics_process", 0.11)
	_check(float(w.get("current_hp")) < 10.0 and float(skull.get("current_hp")) < 10.0, "beam hits every live ally including platform actor")
	_prepare(w, Vector2(201, 104))
	laser.call("_physics_process", 0.01)
	_check(float(w.get("current_hp")) == 10.0, "damage cadence prevents every frame hits")
	_prepare(w, Vector2(324, 104))
	laser.set("direction", Vector2.RIGHT)
	laser.call("_update_beam")
	laser.call("_apply_hit")
	_check(float(w.get("current_hp")) == 10.0, "130 pixel range excludes distant actor")
	_check(float(laser.call("ai_danger_at", w.global_position, Vector2.ZERO, 0.4)) == 0.0, "AI prediction excludes shortened range")
	_prepare(w, Vector2(184, 200))
	laser.set("direction", Vector2.RIGHT)
	laser.call("_physics_process", 0.1)
	_check(absf((laser.get("direction") as Vector2).angle()) <= deg_to_rad(4.51), "tracking limited to 45 degrees per second")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(224, 104)
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(8, 40)
	shape.shape = rectangle
	wall.add_child(shape)
	_room.add_child(wall)
	await physics_frame
	_prepare(w, Vector2(264, 104))
	laser.set("direction", Vector2.RIGHT)
	laser.call("_update_beam")
	laser.call("_apply_hit")
	_check((laser.get("_endpoint") as Vector2).length() < 40.0 and float(w.get("current_hp")) == 10.0, "world wall truncates beam and protects ally")
	_check(float(laser.call("ai_danger_at", w.global_position, Vector2.ZERO, 0.4)) == 0.0, "AI prediction respects wall clipping")
	wall.queue_free()
	caster.set_meta(&"attack_suppressed", true)
	laser.call("_physics_process", 0.01)
	_check(laser.is_queued_for_deletion(), "silence cancels active beam")
	await process_frame
	caster.remove_meta(&"attack_suppressed")
	caster.call("_start_laser", w)
	laser = caster.get("_laser") as Node2D
	laser.set_physics_process(false)
	caster.call("_die")
	_check(laser.is_queued_for_deletion(), "death removes warning immediately")
	var mortar: Node2D = _spawn("sarkaz_mortar")
	_prepare(w, Vector2(201, 104))
	mortar.call("_launch_shell", w.global_position)
	var shell: Node2D = _room.get_children()[-1] as Node2D
	shell.set_physics_process(false)
	var before_fx: int = get_nodes_in_group(&"chapter3_blast_fx").size()
	shell.call("_detonate")
	_check(get_nodes_in_group(&"chapter3_blast_fx").size() == before_fx + 1 and float(w.get("current_hp")) < 10.0, "mortar landing creates actual ordinary explosion")
	var interval_caster: Node2D = _spawn("sarkaz_caster")
	_prepare(w, Vector2(260, 104))
	interval_caster.set("_cooldown", 0.0)
	interval_caster.call("_physics_process", 0.01)
	_check(is_equal_approx(float(interval_caster.get("_cooldown")), 5.0), "caster attack interval doubles to five seconds")
	interval_caster.set_meta(&"attack_suppressed", true)
	interval_caster.call("_physics_process", 0.01)
	var harmless: Node2D = _spawn("drone_yaoguai")
	_prepare(w, Vector2(201, 104))
	var before_children: int = _room.get_child_count()
	harmless.call("_release_attack")
	harmless.call("_on_touch_body_entered", w)
	harmless.call("_physics_process", 0.1)
	_check(float(w.get("current_hp")) == 10.0 and _room.get_child_count() == before_children and float(harmless.get("_windup")) == 0.0, "yaoguai flight has no weapon or contact attack")
	_check((harmless.get("velocity") as Vector2).length() > 0.0, "yaoguai continues flying distraction")
	var drone: Node2D = _spawn("drone_baoling")
	_prepare(w, Vector2(201, 104))
	before_fx = get_nodes_in_group(&"chapter3_blast_fx").size()
	drone.call("_release_attack")
	_check(get_nodes_in_group(&"chapter3_blast_fx").size() == before_fx + 1 and float(w.get("current_hp")) == 8.0, "warned self destruct adds visual with one damage event")
	var killed: Node2D = _spawn("drone_baoling")
	_prepare(w, Vector2(201, 104))
	before_fx = get_nodes_in_group(&"chapter3_blast_fx").size()
	killed.call("_die")
	_check(get_nodes_in_group(&"chapter3_blast_fx").size() == before_fx and float(w.get("current_hp")) == 10.0, "shooting down drone does not add an explosion attack")
	await create_timer(1.8).timeout
	_room.queue_free()
	await process_frame
	print("CHAPTER3_ATTACKS_V2_PASS: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
