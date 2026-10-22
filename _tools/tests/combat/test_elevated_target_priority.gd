## ===== Elevated allies remain targetable with reduced enemy selection priority =====
extends SceneTree

class TargetOrder:
	extends Node2D
	var priority_target: WeakRef = null ## Only the production selector's formation preference is supplied.

var _checks: int = 0 ## Evaluated assertions.
var _failures: int = 0 ## Failed assertions.
var _room: Node2D ## Isolated live actors, without autonomous combat.
var _ground: Node2D ## Real W at ground level.
var _high: Node2D ## Real playable Skullshatterer with elevated state.
var _paths: Script ## Production enemy resource path resolver.
var _catalog: Script ## Production fourth-floor actor configuration catalog.
var _actor_script: Script ## Fourth-floor enemy/support implementation.

## Load actors after the real autoload state exists.
func _initialize() -> void:
	_run.call_deferred()

## Preserve failure details while finishing all variants.
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("ELEVATED_TARGET_FAIL: " + label)

## Instantiate actual enemy scenes through their canonical path mapping.
func _spawn(key: String) -> Node2D:
	var actor: Node2D = (load(_paths.scene_path(key)) as PackedScene).instantiate() as Node2D
	_room.add_child(actor)
	actor.position = Vector2(1000, 1000)
	actor.set_physics_process(false)
	return actor

## Reset only target selection state; preserve attack locks except when explicitly tested.
func _select(actor: Node2D) -> Node2D:
	actor.set("_combat_target", null)
	actor.set("_target_switch_left", 0.0)
	return actor.call("_find_player") as Node2D

## Supply live ally state and positions without invoking attack or navigation code.
func _positions(high_distance: float, ground_distance: float) -> void:
	_high.set("is_elevated", true)
	_high.set_meta(&"on_platform", false)
	_high.set("current_hp", 10.0)
	_ground.set("current_hp", 10.0)
	_ground.position = Vector2(1000 + ground_distance, 1000)
	_high.position = Vector2(1000 + high_distance, 1000)

## Configure a real fourth-floor actor, then disable autonomous movement and weapon progression.
func _fourth(kind: String, faction: String, order: Node2D = null) -> Node2D:
	var actor: Node2D = _actor_script.new() as Node2D
	actor.call("configure", _catalog.actor_config(kind), faction, order, Vector2.ZERO)
	_room.add_child(actor)
	actor.position = Vector2(1000, 1000)
	actor.set_physics_process(false)
	(actor.get("weapon") as Node).set_physics_process(false)
	return actor

## Check distance scoring, positive threat scoring, physical acquisition bounds and faction scope.
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	_paths = load("res://scene/combat/enemy_paths.gd") as Script
	_catalog = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	_actor_script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	_room = Node2D.new()
	root.add_child(_room)
	current_scene = _room
	_ground = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(_ground)
	_ground.set_physics_process(false)
	_high = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	_high.set_script(load("res://scene/actors/skull_actor.gd"))
	_high.set("role_id", "skullshatterer")
	_room.add_child(_high)
	_high.set_physics_process(false)
	for key: String in ["enemy_basic", "enemy_ranged", "enemy_reunion_soldier", "enemy_reunion_caster", "enemy_sarkaz_archer", "enemy_sarkaz_mortar", "enemy_drone_weilong"]:
		var enemy: Node2D = _spawn(key)
		_positions(20, 50)
		_check(_select(enemy) == _ground, key + " ground at 50 outranks elevated at 20")
		_high.set("is_elevated", false)
		_high.set_meta(&"on_platform", true)
		_check(_select(enemy) == _ground, key + " generic platform metadata also lowers priority")
		_high.remove_meta(&"on_platform")
		_check(_select(enemy) == _high, key + " dismounted nearer ally regains normal priority")
		_positions(10, 100)
		_check(_select(enemy) == _high, key + " much closer elevated ally remains selectable")
		_ground.set("current_hp", 0.0)
		_check(_select(enemy) == _high, key + " only living elevated ally remains selectable")
		_positions(20, 50)
		_high.set("is_elevated", false)
		_check(_select(enemy) == _high, key + " initially chooses nearer ground ally")
		_high.set("is_elevated", true)
		_check(enemy.call("_find_player") == _high, key + " elevation does not break existing target lock")
		enemy.set("_target_switch_left", 0.0)
		_check(enemy.call("_find_player") == _ground, key + " next ordinary retarget applies elevation penalty")
		enemy.queue_free()
		await process_frame
	for key: String in ["enemy_boss", "enemy_skullshatterer"]:
		var boss: Node2D = _spawn(key)
		_positions(50, 50)
		var events: Array = boss.get("_threat_events")
		events.clear()
		events.append({"source":weakref(_ground), "amount":100.0, "left":2.0})
		events.append({"source":weakref(_high), "amount":120.0, "left":2.0})
		_check(_select(boss) == _ground, key + " elevated threat retains 60 percent")
		events[1]["amount"] = 300.0
		_check(_select(boss) == _high, key + " high enough elevated threat can still win")
		_ground.set("current_hp", 0.0)
		_check(_select(boss) == _high, key + " single living elevated ally is not immune")
		boss.queue_free()
		await process_frame
	for key: String in ["rhodes_sniper", "police_ranged", "weilong", "helicopter"]:
		var order: TargetOrder = TargetOrder.new()
		_room.add_child(order)
		var actor: Node2D = _fourth(key, "enemy", order)
		_positions(20, 50)
		_check(actor.call("choose_target") == _ground, key + " fourth-floor ground target priority")
		order.priority_target = weakref(_high)
		_check(actor.call("choose_target") == _ground, key + " elevated formation preference cannot bypass penalty")
		_positions(10, 100)
		_check(actor.call("choose_target") == _high, key + " elevated formation preference remains usable nearby")
		order.priority_target = null
		var radius: float = float((actor.get("actor_data") as Resource).get("acquisition_range"))
		_high.position = Vector2(1000 + radius * 0.95, 1000)
		_ground.set("current_hp", 0.0)
		_check(actor.call("choose_target") == _high, key + " penalty preserves physical acquisition range")
		_high.position.x = 1000 + radius + 1.0
		_check(actor.call("choose_target") == null, key + " physical acquisition range remains enforced")
		actor.queue_free()
		order.queue_free()
		await process_frame
	## Friendly support retains its existing priority against elevated enemy soldiers.
	_ground.set("current_hp", 0.0)
	_high.set("current_hp", 0.0)
	var support: Node2D = _fourth("rhodes_sniper", "support")
	var high_hostile: Node2D = _fourth("rhodes_sniper", "enemy")
	var ground_hostile: Node2D = _fourth("rhodes_sniper", "enemy")
	high_hostile.position.x += 20.0
	high_hostile.set("on_platform", true)
	ground_hostile.position.x += 50.0
	_check(support.call("choose_target") == high_hostile, "friendly ranged support receives no enemy-only elevation penalty")
	_room.queue_free()
	for voice: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(voice as AudioStreamPlayer).stop()
		(voice as AudioStreamPlayer).stream = null
	await process_frame
	await create_timer(3.6).timeout
	print("ELEVATED_TARGET_PRIORITY: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)