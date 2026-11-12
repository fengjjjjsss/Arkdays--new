## ===== Actual chapter three unit nodes: attacks, height, silence and release =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D
var _members: Array = []

## Start after autoload initialization.
func _initialize() -> void:
	call_deferred("_run")

## Report every failed behavior check and return a nonzero exit code.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER3_ENEMY_FAIL: " + label)

## Instantiate an actual generated enemy scene with physics stopped for explicit steps.
func _spawn(key: String) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.global_position = Vector2(184, 104)
	enemy.set_physics_process(false)
	return enemy

## Reset real damage protections before a controlled hit.
func _prepare_target(player: Node2D, position: Vector2) -> void:
	player.global_position = position
	player.set("current_hp", 10.0)
	player.set("shield_cells", 0)
	player.set("dev_invincible", false)
	player.set("is_invincible", false)
	player.set("dodge_protection_left", 0.0)
	player.set("is_downed", false)

## Count actual projectile children by script rather than duplicating attack logic.
func _projectile_count() -> int:
	var count: int = 0
	for child: Node in _room.get_children():
		var script: Script = child.get_script() as Script
		if script != null and script.resource_path in ["res://scene/combat/ranged_bullet.gd", "res://scene/chapter3/chapter3_mortar_shell.gd", "res://scene/chapter3/chapter3_caster_laser.gd"] and not child.is_queued_for_deletion():
			count += 1
	return count

## Exercise the actual squad actors and all nine generated units.
func _run() -> void:
	await process_frame
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_process(false)
	_room.set_physics_process(false)
	_members = _room.get("members")
	for actor: Node in _members:
		actor.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	var w: Node2D = _members[0] as Node2D
	var skull: Node2D = null
	for actor: Node in _members:
		if actor.get("role_id") == "skullshatterer":
			skull = actor as Node2D
	_check(skull != null, "actual elevated squad actor exists")
	for key: String in ["sarkaz_blade", "sarkaz_greatsword", "sarkaz_shieldman", "sarkaz_caster", "sarkaz_archer", "sarkaz_mortar", "drone_baoling", "drone_weilong", "drone_yaoguai"]:
		var unit: Node2D = _spawn("enemy_" + key)
		_check(unit.get("current_hp") == unit.get("config").get("max_hp"), key + " absolute HP")
		_check(unit.get("is_air") == key.begins_with("drone"), key + " air flag")
		_check(unit.call("can_receive_melee", w) == not bool(unit.get("is_air")), key + " ground melee gate")
		_check(unit.call("can_receive_melee", w, true), key + " empowered anti-air gate")
		unit.set("on_platform", true)
		_check(not unit.call("can_receive_melee", w, true), key + " high ground protects from ground melee")
		unit.set("on_platform", false)
		unit.queue_free()
	## 萨卡兹步兵的武器伤害只来自兵种资源的 weapon_damage。
	var attack_rows: Dictionary = {"sarkaz_blade": 1.0, "sarkaz_greatsword": 2.0, "sarkaz_shieldman": 1.0, "sarkaz_archer": 1.0, "sarkaz_caster": 1.0, "sarkaz_caster_elite": 1.5, "sarkaz_mortar": 2.0}
	for key: String in attack_rows:
		var armed: Node2D = _spawn("enemy_" + key)
		_check(is_equal_approx(float(armed.get("config").get("weapon_damage")), float(attack_rows[key])) and is_equal_approx(float(armed.call("_weapon_damage")), float(attack_rows[key])), key + " attack damage comes from its resource")
		armed.queue_free()
	await process_frame
	_prepare_target(w, Vector2(201, 104))
	var blade: Node2D = _spawn("enemy_sarkaz_blade")
	blade.set("_aim", Vector2.RIGHT)
	blade.call("_on_touch_body_entered", w)
	_check(w.get("current_hp") == 10.0, "new sword contact has no hidden damage")
	blade.call("_finish_attack")
	_check(float(w.get("current_hp")) < 10.0, "ordinary visible sword swing causes damage")
	_prepare_target(w, Vector2(201, 104))
	blade.set_meta(&"attack_suppressed", true)
	blade.call("_finish_attack")
	_check(w.get("current_hp") == 10.0, "silence blocks completed sword swing")
	blade.remove_meta(&"attack_suppressed")
	_prepare_target(skull, Vector2(201, 104))
	skull.set("is_elevated", true)
	w.global_position = Vector2(300, 160)
	blade.call("_finish_attack")
	_check(skull.get("current_hp") == 10.0, "sword cannot strike elevated skull")
	skull.set("is_elevated", false)
	blade.queue_free()
	await process_frame
	var drone: Node2D = _spawn("enemy_drone_baoling")
	_prepare_target(skull, Vector2(201, 104))
	skull.set("is_elevated", true)
	drone.set_meta(&"attack_suppressed", true)
	drone.call("_release_attack")
	_check(not bool(drone.get("is_dead")) and skull.get("current_hp") == 10.0, "silence cancels drone self-destruct")
	drone.remove_meta(&"attack_suppressed")
	drone.call("_release_attack")
	_check(bool(drone.get("is_dead")) and float(skull.get("current_hp")) < 10.0, "self-destruct damages elevated squad actor")
	_check(drone.get("collision_mask") == 0, "drone flies over walls and platform bodies")
	await create_timer(1.8).timeout
	_check(not is_instance_valid(drone), "dead drone releases and cannot keep wave alive")
	for key: String in ["enemy_sarkaz_caster", "enemy_sarkaz_archer", "enemy_sarkaz_mortar"]:
		var ranged: Node2D = _spawn(key)
		ranged.set("_aim", Vector2.RIGHT)
		ranged.set("_aim_position", Vector2(201, 104))
		var before: int = _projectile_count()
		ranged.set_meta(&"attack_suppressed", true)
		ranged.call("_finish_attack")
		_check(_projectile_count() == before, key + " silence prevents weapon release")
		ranged.remove_meta(&"attack_suppressed")
		ranged.call("_finish_attack")
		_check(_projectile_count() == before + 1, key + " real projectile release")
		if key.ends_with("mortar"):
			var shell: Node2D = _room.get_children()[-1] as Node2D
			_prepare_target(skull, Vector2(201, 104))
			skull.set("is_elevated", true)
			ranged.set_meta(&"attack_suppressed", true)
			shell.call("_physics_process", 0.1)
			_check(not shell.is_queued_for_deletion() and float(shell.get("_elapsed")) > 0.0, "released mortar continues through silence")
			shell.call("_detonate")
			_check(float(skull.get("current_hp")) < 10.0, "mortar splash hits elevated ally")
		ranged.queue_free()
	var weilong: Node2D = _spawn("enemy_drone_weilong")
	var before_weilong: int = _projectile_count()
	weilong.call("_release_attack")
	_check(_projectile_count() == before_weilong + 3, "weilong fires three-shot burst")
	weilong.set_meta(&"attack_suppressed", true)
	weilong.call("_release_attack")
	_check(_projectile_count() == before_weilong + 3, "silence prevents weilong bomb")
	weilong.remove_meta(&"attack_suppressed")
	weilong.call("_release_attack")
	_check(_projectile_count() == before_weilong + 4, "weilong alternates a warned bomb")
	weilong.queue_free()
	skull.set("is_elevated", false)
	_room.queue_free()
	await process_frame
	await create_timer(1.8).timeout
	await create_timer(1.8).timeout
	print("CHAPTER3_ENEMIES: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
