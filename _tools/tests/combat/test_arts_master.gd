## ===== Real aircraft weapon, spell recipients, cancellation and finite geometry =====
extends SceneTree

var _checks: int = 0 ## Executed assertions.
var _failures: int = 0 ## Failed assertions.

## Begin after autoload setup.
func _initialize() -> void:
	_run.call_deferred()

## Keep a complete failure report for the production weapon.
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("ARTS_MASTER_FAIL " + label)

## Construct the shared actor rather than a test-only weapon substitute.
func _actor(room: Node2D, id: String, faction: String, point: Vector2) -> Node2D:
	var actor: Node2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
	actor.configure((load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config(id), faction, null, Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	return actor

## Verify actual playback, pre-release interruption, team damage, cover, range and cleanup.
func _run() -> void:
	await process_frame
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var drone: Node2D = _actor(room, "arts_master", "enemy", Vector2(180, 140))
	var support: Node2D = _actor(room, "support_placeholder", "support", Vector2(230, 140))
	var friendly: Node2D = _actor(room, "yaoguai", "enemy", Vector2(230, 140))
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(player)
	player.set_physics_process(false)
	player.current_hp = 10.0
	player.shield_cells = 0
	player.set("is_invincible", false)
	player.set("dev_invincible", false)
	var weapon: Node = drone.weapon
	_check(drone.is_air and drone.collision_mask == 0 and drone.actor_data.ranged and not drone.actor_data.can_mount, "shared aircraft flight and collision")
	_check(drone.actor_data.attack_range == 110.0 and drone.actor_data.attack_range < 130.0, "range shorter than ordinary Sarkaz caster")
	var frames: SpriteFrames = drone.actor_data.enemy_frames
	for animation: StringName in [&"move", &"attack", &"death"]:
		_check(frames.get_frame_count(animation) == 4, "four real frames " + animation)
	drone.perform_attack(support)
	var beam: Node2D = weapon.get("_beam") as Node2D
	_check(is_instance_valid(beam) and not bool(beam.call("is_released")), "weapon creates harmless warning")
	_check(drone.try_interrupt_basic_attack(), "interception cancels warning")
	_check(beam.is_queued_for_deletion() and drone._attack_left > 0.0, "interception keeps cooldown and removes hazard")
	await process_frame
	drone.perform_attack(support)
	beam = weapon.get("_beam") as Node2D
	await create_timer(0.75).timeout
	_check(is_instance_valid(beam) and bool(beam.call("is_released")) and weapon.busy(), "real animation reaches live finite sweep")
	_check(not drone.try_interrupt_basic_attack(), "live sweep cannot be intercepted")
	beam.set_physics_process(false)
	weapon.set_physics_process(false)
	beam.set("direction", Vector2.RIGHT)
	beam.call("_update_beam")
	var origin: Vector2 = beam.global_position
	player.global_position = origin + Vector2(40, 0)
	support.global_position = player.global_position
	friendly.global_position = player.global_position
	var before_support: float = support.current_hp
	var before_friendly: float = friendly.current_hp
	beam.call("_apply_hit")
	_check(player.current_hp < 10.0 and support.current_hp < before_support, "spell hits player and temporary support")
	_check(friendly.current_hp == before_friendly, "hostile aircraft cannot hurt its allies")
	support.config = support.config.duplicate()
	support.config.magic_resistance = 1.0
	before_support = support.current_hp
	beam.call("_apply_hit")
	_check(support.current_hp == before_support, "laser damage uses spell resistance")
	var colors: PackedColorArray = beam.get("palette")
	_check(colors[3].b > colors[3].r and colors[3].r > colors[3].g, "purple live beam palette")
	player.global_position = origin + Vector2(115, 0)
	player.current_hp = 10.0
	player.set("is_invincible", false)
	beam.call("_apply_hit")
	_check(player.current_hp == 10.0 and float(beam.call("ai_danger_at", player.global_position)) == 0.0, "damage and AI share 110px limit")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = origin + Vector2(24, 0)
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(8, 40)
	collider.shape = shape
	wall.add_child(collider)
	room.add_child(wall)
	await physics_frame
	beam.call("_update_beam")
	player.global_position = origin + Vector2(50, 0)
	beam.call("_apply_hit")
	_check((beam.get("_endpoint") as Vector2).length() < 24.0 and player.current_hp == 10.0, "wall clips real spell damage")
	_check(float(beam.call("ai_danger_at", player.global_position)) == 0.0, "AI danger respects wall")
	wall.queue_free()
	drone.global_position += Vector2(0, 8)
	beam.call("_update_beam")
	_check(beam.global_position.is_equal_approx(origin + Vector2(0, 8)), "moving aircraft keeps the muzzle origin attached")
	drone.set_meta(&"attack_suppressed", true)
	beam.call("_physics_process", 0.01)
	_check(beam.is_queued_for_deletion(), "silence removes live beam")
	weapon.call("_physics_process", 0.01)
	_check(not weapon.busy(), "weapon exits after silence")
	drone.remove_meta(&"attack_suppressed")
	await process_frame
	drone.perform_attack(support)
	beam = weapon.get("_beam") as Node2D
	drone.call("_die")
	_check(is_instance_valid(beam) and beam.is_queued_for_deletion(), "death cancels warning immediately")
	await create_timer(0.8).timeout
	room.queue_free()
	await process_frame
	await process_frame
	print("ARTS_MASTER checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
