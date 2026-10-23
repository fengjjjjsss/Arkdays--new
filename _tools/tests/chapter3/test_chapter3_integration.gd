## ===== Chapter three real mainline integration: role storage, height and silence =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D
var _squad: Node
var _shots: Array[Node2D] = []

## Defer dynamic scene loading until autoloads are initialized.
func _initialize() -> void:
	_run.call_deferred()

## Retain every failed condition and return a truthful process status.
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("CH3_INTEGRATION_FAIL: " + label)

## Freeze projectile flight so silence assertions inspect already released ammunition.
func _observe(node: Node) -> void:
	if node is Node2D and node.get_script() != null:
		var path: String = node.get_script().resource_path
		if path in ["res://scene/combat/ranged_bullet.gd", "res://scene/combat/boss_bullet.gd"]:
			_shots.append(node as Node2D)
			node.set_physics_process(false)

## Actual authored mainline reward rooms install all three members and restored stocks.
func _load_room(path: String) -> void:
	_room = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	for index: int in range(5):
		await physics_frame
	_squad = _room.get_node("MainlineSquad")
	_squad.set("cinematic", false)
	_squad.set_physics_process(false)
	_squad.set_process(false)
	_room.set_physics_process(false)
	_room.set_process(false)
	for actor: Node in _squad.get("members"):
		actor.set_physics_process(false)
		actor.set("is_controlled", false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
		actor.set("dev_invincible", true)
	for ai: Node in _squad.get("_ais"):
		ai.set_physics_process(false)
		ai.set("enabled", false)

## Get roles by identity, never by a construction-order assumption.
func _role(id: String) -> Variant:
	for actor: Node in _squad.get("members"):
		if actor.get("role_id") == id:
			return actor
	return null

## Instantiate real configured enemies under the real room without autonomous attacks.
func _enemy(path: String, point: Vector2) -> Variant:
	var result: Variant = (load(path) as PackedScene).instantiate()
	_room.add_child(result)
	result.global_position = point
	result.set_physics_process(false)
	return result

## Count only living released projectiles, excluding queued cleanup.
func _shot_count() -> int:
	var count: int = 0
	for shot: Node2D in _shots:
		if is_instance_valid(shot) and not shot.is_queued_for_deletion():
			count += 1
	return count

## Verify the primary cross-module contracts with real actors, bodies and scripts.
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("skill_capacity_upgrade", true)
	var audio: Node = root.get_node("AudioManager")
	var pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var silent: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent)
	node_added.connect(_observe)
	await _load_room("res://scene/chapter3/chapter3_reward3a.tscn")
	_check(_squad.get("members").size() == 3, "authored chapter three installs real W, Kingslayer and Skull")
	var w: Variant = _role("w")
	var king: Variant = _role("kingslayer")
	var skull: Variant = _role("skullshatterer")
	_check(w != null and king != null and skull != null, "all three roles identified")
	if w == null or king == null or skull == null:
		await _finish(gs, audio, pool)
		return
	## 小丑盒子现在由"惊喜I"解锁（不再随进第二章自动开）：这里手动解锁以单独验证装备补充
	gs.set("w_bomb_unlocked", true)
	w.bomb_cells = 1
	w.bomb_recharge_left = 0.1
	w.call("_physics_process", 0.2)
	_check(w.bomb_cells == 2 and is_equal_approx(w.bomb_recharge_left, 6.0), "W normal role physics advances six-second equipment recharge")
	gs.set("w_bomb_unlocked", false)
	king.call("reset_member")
	skull.call("reset_member")
	_check(king.dodge_charges == 3 and skull.grenade_charges == 4, "shared capacity fills real King and Skull (Skull base +1) on reset")
	king.dodge_charges = 0
	king.recharge_elapsed = 0.0
	king.call("_update_recharge", 6.1)
	skull.grenade_charges = 0
	skull.grenade_recharge = 0.0
	skull.call("_update_grenade_recharge", 15.1)
	_check(king.dodge_charges == 3 and skull.grenade_charges == 3, "normal recharge reaches third stock without exceeding capacity")
	w.bomb_cells = 1
	w.bomb_recharge_left = 2.25
	king.dodge_charges = 1
	king.recharge_elapsed = 0.75
	skull.grenade_charges = 2
	skull.grenade_recharge = 1.25
	_squad.call("save_party")
	_room.queue_free()
	await process_frame
	await _load_room("res://scene/chapter3/chapter3_reward3b.tscn")
	w = _role("w")
	king = _role("kingslayer")
	skull = _role("skullshatterer")
	print("CH3_CARRY w=%d/%.3f king=%d/%.3f skull=%d/%.3f" % [w.bomb_cells, w.bomb_recharge_left, king.dodge_charges, king.recharge_elapsed, skull.grenade_charges, skull.grenade_recharge])
	# The real room becomes playable before the five-frame installation barrier ends.
	_check(w.bomb_cells == 1 and absf(w.bomb_recharge_left - 2.25) < 0.1, "real room transition preserves W stock and recharge within elapsed installation frames")
	_check(king.dodge_charges == 1 and absf(king.recharge_elapsed - 0.75) < 0.1, "real room transition preserves King third-capacity stock and partial charge")
	_check(skull.grenade_charges == 2 and absf(skull.grenade_recharge - 1.25) < 0.1, "real room transition preserves Skull stock and partial charge")
	var platform: Variant = (load("res://scene/tactical_platform.tscn") as PackedScene).instantiate()
	platform.platform_size = Vector2(32, 32)
	platform.position = Vector2(240, 160)
	_room.add_child(platform)
	var caster: Variant = _enemy("res://resources/enemies/sarkaz/enemy_sarkaz_caster.tscn", platform.global_position)
	_check(platform.call("try_mount_enemy", caster) and caster.on_platform, "hostile caster occupies authored-size high ground")
	skull.global_position = platform.global_position + Vector2(30, 0)
	skull.mount_cooldown = 0.0
	_check(not skull.call("request_platform_toggle"), "Skull cannot take occupied hostile platform")
	var drone: Variant = _enemy("res://resources/enemies/drone/enemy_drone_yaoguai.tscn", Vector2(260, 160))
	await process_frame
	await physics_frame
	_check(drone.is_air and (drone.collision_mask & 16) == 0, "deferred platform collision registration never adds ground mask to newly spawned drone")
	king.global_position = Vector2(220, 160)
	king._attack_dir = Vector2.RIGHT
	king.attack_override = 0
	var caster_hp: float = caster.current_hp
	var drone_hp: float = drone.current_hp
	_check(not king.call("can_attack_enemy", caster) and not king.call("can_attack_enemy", drone), "ordinary melee filters both platform enemy and drone")
	king.call("_resolve_slash")
	_check(is_equal_approx(caster.current_hp, caster_hp) and is_equal_approx(drone.current_hp, drone_hp), "ordinary real slash deals no height-invalid damage")
	king.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	_check(king.call("can_attack_enemy", drone) and not king.call("can_attack_enemy", caster), "empowered thrust grants anti-air while retaining platform exclusion")
	king.call("_resolve_thrust", 0.0, 0.32)
	_check(drone.current_hp < drone_hp and is_equal_approx(caster.current_hp, caster_hp), "actual empowered thrust damages visible drone and cannot damage caster high ground")
	caster.call("_take_damage", 1000.0, w)
	_check(platform.occupant == null, "hostile death immediately releases platform occupancy")
	_check(skull.call("request_platform_toggle") and skull.is_elevated, "Skull captures cleared hostile high ground through role ability")
	skull.call("reset_member")
	king.call("reset_member")
	for actor: Node2D in _squad.get("members"):
		actor.position = Vector2(352, 224)
		actor.set("dev_invincible", true)
	var old_caster: Variant = _enemy("res://resources/enemies/reunion/enemy_reunion_caster.tscn", Vector2(304, 224))
	var ranged: Variant = _enemy("res://resources/enemies/common/enemy_ranged.tscn", Vector2(304, 208))
	var rioter: Variant = _enemy("res://resources/enemies/reunion/enemy_reunion_rioter.tscn", Vector2(304, 240))
	var boss: Variant = _enemy("res://resources/enemies/common/enemy_boss.tscn", Vector2(288, 224))
	await physics_frame
	await physics_frame
	old_caster.call("_fire_spell")
	ranged.call("_begin_volley")
	ranged.call("_update_attack", 0.01)
	boss.call("_fire_triple_burst")
	rioter.call("_begin_smash")
	for shot: Node2D in _shots:
		if is_instance_valid(shot):
			shot.set_physics_process(false)
	var released: int = _shot_count()
	_check(released >= 7, "old caster, ranged and boss emit real ammunition before silence")
	old_caster._windup = 0.5
	old_caster._cooldown = 0.0
	ranged._attack_cooldown = 0.0
	boss._attack_timer = 0.0
	var field: Variant = (load("res://scene/effects/silence_field.gd") as Script).new()
	field.position = Vector2(304, 224)
	_room.add_child(field)
	field.set_physics_process(false)
	_check(old_caster.call("is_attack_suppressed") and ranged.call("is_attack_suppressed") and boss.call("is_attack_suppressed"), "real field reaches all three old enemy attack systems")
	old_caster.call("_physics_process", 0.6)
	ranged.call("_physics_process", 0.6)
	boss.call("_physics_process", 0.6)
	_check(is_zero_approx(old_caster._windup) and ranged._volley_remaining == 0 and boss._burst_shots_left == 0, "field cancels old caster windup, remaining ranged volley and boss chain")
	for hazard: Node in get_nodes_in_group(&"floor2_hazard"):
		hazard.call("_physics_process", 1.0)
		_check(hazard.is_queued_for_deletion(), "suppressed old melee telegraph cancels before damage")
	_check(_shot_count() == released, "silence preserves every already released enemy projectile")
	old_caster.call("_physics_process", 0.1)
	ranged.call("_physics_process", 0.1)
	boss.call("_physics_process", 0.1)
	_check(_shot_count() == released, "suppressed enemies cannot restart attacks on next tick")
	await _finish(gs, audio, pool)

## Stop and release audiovisual state so fixture shutdown reports only real errors.
func _finish(gs: Node, audio: Node, pool: Array[AudioStreamPlayer]) -> void:
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	gs.call("reset_run")
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	audio.set("_sfx_pool", pool)
	await create_timer(0.2).timeout
	print("CH3_INTEGRATION_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
