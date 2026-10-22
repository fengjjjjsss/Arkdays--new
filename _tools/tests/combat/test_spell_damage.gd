## ===== Spell damage, resistance, sources and role progression =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node ## Real run state.
var room: Node2D ## Isolated live arena.

## Defer until autoload initialization has completed.
func _initialize() -> void:
	call_deferred("_run")

## Count and report a violated contract.
## Load the real enemy scene with deterministic idle positioning.
func _enemy(key: String) -> Variant:
	var unit: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	unit.position = Vector2(1000.0, 1000.0)
	room.add_child(unit)
	unit.set_physics_process(false)
	return unit

## Reset only transient hit state between assertions.
func _fresh(actor: Variant, shield: float = 0.0) -> void:
	actor.current_hp = 3.0
	actor.shield_cells = shield
	actor.is_invincible = false
	actor.dev_invincible = false
	if actor.get("dodge_protection_left") != null:
		actor.dodge_protection_left = 0.0

## Exercise actual combat methods and the generated effect registry.
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	_check(CombatRules.damage_after_magic_resistance(0.5, 1.0) == 0.0, "no floor")
	_check(CombatRules.damage_after_magic_resistance(1.0, 0.75) == 0.25, "fractional remainder")
	var resistance_cases: Dictionary = {
		"enemy_basic": 0.0, "enemy_bomber_elite": 0.0, "enemy_reunion_soldier": 0.0,
		"enemy_reunion_caster": 1.0, "enemy_reunion_caster_elite": 1.0,
		"enemy_sarkaz_blade": 0.5, "enemy_sarkaz_greatsword": 0.5,
		"enemy_sarkaz_shieldman": 0.5, "enemy_sarkaz_archer": 0.5, "enemy_sarkaz_mortar": 0.5,
		"enemy_sarkaz_caster": 2.0, "enemy_sarkaz_caster_elite": 2.0,
		"enemy_boss": 0.5, "enemy_skullshatterer": 0.5, "enemy_sarkaz_centurion": 1.0,
	}
	for key: String in resistance_cases:
		var unit: Variant = _enemy(key)
		var resist: float = float(resistance_cases[key])
		_check(unit.get_magic_resistance() == resist, key + " resistance")
		unit.current_hp = 10.0
		unit._take_damage(resist + 0.25, null, &"spell", true, 0.0)
		if key != "enemy_sarkaz_centurion":
			_check(unit.current_hp == 9.75, key + " ignores armor but never resistance")
			unit._take_damage(resist, null, &"spell")
			_check(unit.current_hp == 9.75, key + " zero damage")
			if key == "enemy_boss":
				_check(unit.get("_dmg_window") == 0.25, "zero spell does not fuel Pompeii teleport")
	var roles: Array[String] = ["w", "kingslayer", "skull"]
	for role: String in roles:
		var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
		actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skull" else "res://scene/actors/squad_actor.gd"))
		actor.set("role_id", "skullshatterer" if role == "skull" else role)
		actor.position = Vector2.ZERO
		room.add_child(actor)
		actor.set_physics_process(false)
		var prefix: String = "sk" if role == "skull" else "ks" if role == "kingslayer" else "w"
		_check(bool(gs.call("grant_effect", prefix + "_defense_1")), role + " physical defense fixture")
		_fresh(actor)
		actor.take_damage(1.0, &"spell")
		_check(actor.current_hp == 2.0, role + " spell bypasses physical defense")
		for level: int in [1, 2, 3]:
			var series: String = prefix + "_magic_resistance"
			_check(bool(gs.call("grant_effect", series + "_" + str(level))), role + " grant resistance " + str(level))
			var expected: float = [0.5, 1.5, 2.5][level - 1]
			_check(actor.get_magic_resistance() == expected, role + " covering upgrade")
			_check(EffectCatalog.rarity(series, level) == level + 1, role + " rarity")
			_fresh(actor, 1.0)
			actor.status.apply_stealth(5.0)
			actor.take_damage(expected, &"spell")
			_check(actor.current_hp == 3.0 and actor.shield_cells == 1.0 and not actor.is_invincible and actor.status.is_stealthed(), role + " zero spell has no hit side effects")
			_fresh(actor, 0.25)
			actor.take_damage(expected + 0.5, &"spell")
			_check(actor.current_hp == 2.75 and actor.shield_cells == 0.0, role + " shield after resistance")
		gs.call("capture_room_checkpoint", 3.0, 0.0)
		gs.call("restore_room_checkpoint")
		_check(actor.get_magic_resistance() == 2.5, role + " retry preserves resistance")
		actor.free()
	gs.call("reset_run")
	var player: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	room.add_child(player)
	player.set_physics_process(false)
	_fresh(player)
	player.take_damage(0.5, &"spell")
	_check(player.current_hp == 2.5, "solo player spell path")
	var reflector: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	reflector.set_script(load("res://scene/actors/squad_actor.gd"))
	reflector.set("role_id", "kingslayer")
	room.add_child(reflector)
	reflector.set_physics_process(false)
	reflector._spawn_chain_bullet(Vector2.ZERO, null, &"spell")
	_check(room.get_child(room.get_child_count() - 1).get("damage_kind") == &"spell", "chain reflection preserves spell")
	reflector.free()
	_check(bool(gs.call("grant_effect", "w_defense_1")), "source hit armor fixture")
	for key: String in ["enemy_reunion_caster", "enemy_reunion_caster_elite"]:
		var caster: Variant = _enemy(key)
		caster._fire_spell()
		var bullet: Variant = caster.get_child(caster.get_child_count() - 1)
		var expected: float = 1.0 if caster.is_elite else 0.5
		_check(bullet.damage == expected and bullet.damage_kind == &"spell", key + " emitted spell")
		_fresh(player)
		bullet._on_body_entered(player)
		_check(player.current_hp == 3.0 - expected, key + " real projectile bypasses armor")
		bullet.reflect_setup(player, 2.0, false)
		_check(bullet.damage_kind == &"spell", key + " reflection preserves type")
		var resistant: Variant = _enemy("enemy_sarkaz_caster_elite")
		resistant.current_hp = 10.0
		bullet._on_body_entered(resistant)
		_check(resistant.current_hp == 10.0, key + " reflected spell still respects resistance")
	for key: String in ["enemy_sarkaz_caster", "enemy_sarkaz_caster_elite"]:
		var caster: Variant = _enemy(key)
		caster._start_laser(player)
		var laser: Variant = caster.get("_laser")
		_check(laser.damage == (1.5 if caster.is_elite else 1.0), key + " laser damage")
		laser.set_physics_process(false)
		player.global_position = caster.global_position + Vector2(60.0, 0.0)
		laser.direction = Vector2.RIGHT
		laser._update_beam()
		_fresh(player)
		laser._apply_hit()
		_check(player.current_hp == 3.0 - laser.damage, key + " real laser bypasses armor")
	player.global_position = Vector2.ZERO
	var hazard: Variant = load("res://scene/effects/centurion_hazard.gd").new()
	room.add_child(hazard)
	hazard.set_physics_process(false)
	for kind: String in ["pillar", "roaming_fire", "blade"]:
		hazard.configure(kind, Vector2.ZERO, Vector2.RIGHT, null)
		_check(hazard.damage_kind == (&"spell" if kind != "blade" else &"ranged"), kind + " type")
		_check(hazard.damage == (0.5 if kind == "pillar" else 1.0), kind + " damage")
	_fresh(player)
	hazard.configure("pillar", Vector2.ZERO, Vector2.RIGHT, null)
	hazard._apply_circle(20.0, false)
	_check(player.current_hp == 2.5, "real pillar hit")
	var boss: Variant = _enemy("enemy_sarkaz_centurion")
	boss.phase = 2
	boss.max_hp = 1000
	boss.current_hp = 350.25
	boss._take_damage(1.5, null, &"spell")
	_check(boss.current_hp == 350.0 and boss.phase == 3, "centurion threshold resolves resistance once")
	print("SPELL_RESULT: checks=%d failures=%d" % [checks, failures])
	await physics_frame
	await physics_frame
	room.queue_free()
	await process_frame
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await create_timer(0.4, true, false, true).timeout
	gs.call("reset_run")
	quit(1 if failures > 0 else 0)
