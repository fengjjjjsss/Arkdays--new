## ===== Free-flight regression: cross solid cover, hover in the open, trade real bullets =====
extends SceneTree

var _checks: int = 0 ## Evaluated behavior assertions.
var _failures: int = 0 ## Failed behavior assertions.
var _room: Node2D ## Isolated world with authored wall and platform bodies.
var _player: Node2D ## Real player instance without automatic movement.

## 只提供演员读取字段的编队替身，用来把阵位钉在墙边。
class SlotUnit:
	extends Node2D
	var anchor_position: Vector2 = Vector2.ZERO
	var cover_position: Vector2 = Vector2(INF, INF)
	var _formation: String = "loose"
	var priority_target: WeakRef = null
	var template_id: String = ""
	var tactical_mode: String = ""
	var road_axis: Vector2 = Vector2.ZERO
	func holds_march_order() -> bool:
		return false

## Defer script loading until autoloads are available.
func _initialize() -> void:
	_run.call_deferred()

## Report behavior failures without aborting subsequent air roles.
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("FLIGHT_FAIL: " + label)

## Create solid cover on either the wall or platform layer.
func _wall(layer: int) -> StaticBody2D:
	var body: StaticBody2D = StaticBody2D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = Vector2(1000, 1000)
	var collision: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(64, 96)
	collision.shape = rectangle
	body.add_child(collision)
	_room.add_child(body)
	return body

## Step real motion over real physics ticks, retaining deterministic movement duration.
func _step(actor: Node2D, ticks: int) -> void:
	for frame: int in range(ticks):
		actor.call("_physics_process", 1.0 / 60.0)
		await physics_frame

## Real player projectile sweep must damage the exposed aircraft after it leaves cover.
func _shoot_aircraft(actor: Node2D, label: String) -> void:
	var bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.set("damage", 10.0)
	var side: float = 1.0 if actor.position.x >= 1000.0 else -1.0
	bullet.call("setup", Vector2(-side, 0))
	_room.add_child(bullet)
	bullet.set_physics_process(false)
	var aim: Vector2 = actor.global_position + (actor.get_meta(&"damage_volume_center", Vector2.ZERO) as Vector2)
	bullet.global_position = aim + Vector2(side * 60.0, 0)
	await physics_frame
	var before: float = float(actor.get("current_hp"))
	bullet.call("_sweep_segment", bullet.global_position, aim)
	_check(float(actor.get("current_hp")) < before, label + " real allied bullet can hit exposed aircraft")
	if is_instance_valid(bullet):
		bullet.queue_free()

## After leaving cover, a real weapon must emit bullets that survive their first flight segment.
func _shoot_outward(actor: Node2D, fourth: bool) -> void:
	var player_position: Vector2 = _player.global_position
	var side: float = 1.0 if actor.position.x >= 1000.0 else -1.0
	_player.global_position = actor.global_position + Vector2(side * 80.0, 0)
	if fourth:
		var weapon: Node = actor.get("weapon") as Node
		weapon.set("_shell_cd", 999.0)
		actor.call("perform_attack", _player)
		weapon.call("_animation_finished")
	else:
		actor.set("_aim", Vector2(side, 0))
		actor.call("_release_attack")
	var count: int = 0
	for child: Node in _room.get_children():
		var script: Script = child.get_script() as Script
		if script == null or script.resource_path not in ["res://scene/combat/ranged_bullet.gd", "res://scene/chapter4/chapter4_projectile.gd"] or child.is_queued_for_deletion():
			continue
		var bullet: Node2D = child as Node2D
		bullet.set_physics_process(false)
		var origin: Vector2 = bullet.global_position
		bullet.call("_physics_process", 0.1)
		_check(not bullet.is_queued_for_deletion() and bullet.global_position.distance_to(origin) > 5.0, "exposed aircraft bullet survives initial flight")
		count += 1
		bullet.queue_free()
	_check(count > 0, "exposed aircraft emits actual hostile bullets")
	_player.global_position = player_position
## 直升机受击盒不对称：阵位压在墙上且目标在对侧时，曾因净空判定随朝向镜像而每帧左右翻转。
func _helicopter_holds_facing(cover: StaticBody2D) -> void:
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var actor_script: Script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	for slot_x: float in [cover.position.x - 4.0, cover.position.x + 8.0]:
		for side: float in [-120.0, 120.0]:
			var unit: SlotUnit = SlotUnit.new()
			unit.anchor_position = Vector2(slot_x, 1000.0)
			_room.add_child(unit)
			_player.global_position = Vector2(slot_x + side, 1030.0)
			var actor: Node2D = actor_script.new() as Node2D
			actor.call("configure", catalog.actor_config("helicopter"), "enemy", unit, Vector2.ZERO)
			_room.add_child(actor)
			actor.position = Vector2(slot_x - 60.0, 1000.0)
			actor.set_physics_process(false)
			var weapon: Node = actor.get("weapon") as Node
			weapon.set_physics_process(false)
			var sprite: AnimatedSprite2D = actor.get("animated_sprite") as AnimatedSprite2D
			var flips: int = 0
			var last: bool = sprite.flip_h
			for tick: int in range(480):
				actor.call("_physics_process", 1.0 / 60.0)
				weapon.call("_physics_process", 1.0 / 60.0)
				if tick % 20 == 0:
					await physics_frame
				if tick >= 240 and sprite.flip_h != last:
					flips += 1
				last = sprite.flip_h
			_check(flips <= 4, "helicopter by a wall keeps its facing (slot %.0f side %.0f flips %d)" % [slot_x, side, flips])
			actor.queue_free()
			unit.queue_free()
			await process_frame

## Exercise both enemy implementations against solid walls and platform collision bodies.
func _run() -> void:
	await process_frame
	_room = Node2D.new()
	root.add_child(_room)
	current_scene = _room
	_player = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(_player)
	_player.position = Vector2(1110, 1000)
	_player.set("dev_invincible", true)
	_player.set_physics_process(false)
	var paths: Script = load("res://scene/combat/enemy_paths.gd") as Script
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var actor_script: Script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	for layer: int in [1, 16]:
		var wall: StaticBody2D = _wall(layer)
		await physics_frame
		await physics_frame
		for key: String in ["drone_baoling", "drone_weilong", "drone_yaoguai"]:
			var drone: Node2D = (load(paths.scene_path("enemy_" + key)) as PackedScene).instantiate() as Node2D
			_room.add_child(drone)
			drone.position = Vector2(1000, 1000)
			drone.set_physics_process(false)
			drone.set("_cooldown", 99.0)
			var flight: RefCounted = drone.get("_flight") as RefCounted
			_check(not flight.can_hover(drone, drone.global_position), key + " starts inside cover layer %d" % layer)
			_check(not bool(drone.call("_has_sight", _player.global_position)), key + " cannot wind up inside cover")
			await _step(drone, 120)
			_check(flight.can_hover(drone, drone.global_position), key + " leaves cover without world collisions")
			_check(drone.position.x > 1040.0, key + " crosses wall toward target")
			_check(int(drone.get("collision_mask")) == 0, key + " retains free flight")
			if key == "drone_weilong":
				_shoot_outward(drone, false)
			await _shoot_aircraft(drone, key)
			drone.queue_free()
			await process_frame
		for key: String in ["weilong", "yaoguai", "helicopter"]:
			var actor: Node2D = actor_script.new() as Node2D
			actor.call("configure", catalog.actor_config(key), "enemy", null, Vector2.ZERO)
			_room.add_child(actor)
			actor.position = Vector2(1000, 1000)
			actor.set_physics_process(false)
			actor.set("_attack_left", 99.0)
			(actor.get("weapon") as Node).set_physics_process(false)
			var flight: RefCounted = actor.get("_flight") as RefCounted
			_check(not bool(actor.call("_line_clear", _player.global_position)), key + " fourth-layer firing blocked while inside cover")
			await _step(actor, 180)
			_check(flight.can_hover(actor, actor.global_position), key + " fourth-layer aircraft escapes covered slot")
			_check(absf(actor.position.x - 1000.0) > 40.0, key + " fourth-layer aircraft continues to a clear stop")
			_check(int(actor.get("collision_mask")) == 0, key + " fourth-layer free flight preserved")
			if key != "yaoguai":
				_shoot_outward(actor, true)
			await _shoot_aircraft(actor, "fourth-layer " + key)
			actor.queue_free()
			await process_frame
		wall.queue_free()
		await physics_frame
	## A blocked destination must resolve to a clear stopping point, and idle aircraft must escape.
	var cover: StaticBody2D = _wall(1)
	await physics_frame
	await physics_frame
	var idle: Node2D = actor_script.new() as Node2D
	idle.call("configure", catalog.actor_config("yaoguai"), "enemy", null, Vector2.ZERO)
	_room.add_child(idle)
	idle.position = Vector2(930, 1000)
	idle.set_physics_process(false)
	var clearance: RefCounted = idle.get("_flight") as RefCounted
	var landing: Vector2 = clearance.movement_goal(idle, Vector2(1000, 1000))
	_check(clearance.can_hover(idle, landing), "covered formation endpoint becomes an open stopping point")
	idle.position = Vector2(1000, 1000)
	_player.remove_from_group(&"player")
	await _step(idle, 180)
	_check(clearance.can_hover(idle, idle.global_position), "aircraft without target or movement order leaves cover")
	_player.add_to_group(&"player")
	idle.queue_free()
	await process_frame
	await _helicopter_holds_facing(cover)
	cover.queue_free()
	_room.queue_free()
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null and audio.has_method("stop_bgm"):
		audio.call("stop_bgm")
	await process_frame
	await create_timer(3.6).timeout
	print("FLIGHT_CLEARANCE: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)