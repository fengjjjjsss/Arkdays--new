## ===== Real-party regression for C039/C040/C042/C043 =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var manager: Node
var actors: Array = []

## Start after autoload readiness.
func _initialize() -> void:
	_run.call_deferred()

## Report every meaningful failed observation.
## Load an authored room, then freeze its actual actors for deterministic damage probes.
func enter(path: String) -> void:
	paused = false
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	var spawner: Node = current_scene.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set_process(false)
	for frame: int in range(12):
		await physics_frame
	current_scene.process_mode = Node.PROCESS_MODE_DISABLED
	manager = current_scene.get_node_or_null("MainlineSquad")
	actors = manager.get("members") if manager != null else [current_scene.get_node("Player")]
	if manager != null:
		manager.set("cinematic", false)

## Reset only damage windows, retaining genuine role defenses and resistances.
func prepare_damage(actor: Node) -> void:
	actor.set("shield_cells", 0.0)
	actor.set("current_hp", actor.call("get_max_health"))
	actor.set("is_invincible", false)
	actor.set("collectible_switch_protected", false)
	if actor.get("dodge_protection_left") != null:
		actor.set("dodge_protection_left", 0.0)

## Compare spell and physical damage on each real role with and without C042.
func arts_cases() -> void:
	for actor: Node in actors:
		gs.set("collectibles", {})
		prepare_damage(actor)
		var before: float = float(actor.get("current_hp"))
		actor.call("take_damage", 1.0, &"spell")
		var baseline: float = before - float(actor.get("current_hp"))
		gs.set("collectibles", {"C042": 1})
		prepare_damage(actor)
		before = float(actor.get("current_hp"))
		actor.call("take_damage", 1.0, &"spell")
		check(is_equal_approx(before - float(actor.get("current_hp")), baseline * 1.1), "C042 arts penalty " + str(actor.name))
		check(is_equal_approx(float(gs.call("skill_cooldown_multiplier", gs.call("role_of", actor))), 0.9), "C042 cooldown " + str(actor.name))
		gs.set("collectibles", {})
		prepare_damage(actor)
		before = float(actor.get("current_hp"))
		actor.call("take_damage", 1.0, &"direct")
		baseline = before - float(actor.get("current_hp"))
		gs.set("collectibles", {"C042": 1})
		prepare_damage(actor)
		before = float(actor.get("current_hp"))
		actor.call("take_damage", 1.0, &"direct")
		check(is_equal_approx(before - float(actor.get("current_hp")), baseline), "C042 physical unchanged " + str(actor.name))

## Drive genuine control selection and probe expiry, transfer, and independent hit invulnerability.
func watch_cases() -> void:
	gs.set("collectibles", {"C040": 1})
	check(is_zero_approx(float(manager.get("_pocket_watch_left"))), "initial selection grants no C040 window")
	manager.call("_select_member", 1)
	check(is_equal_approx(float(manager.get("_pocket_watch_left")), 0.6), "switch opens configured window")
	manager.call("_update_pocket_watch", 0.2)
	actors[1].set("is_invincible", true)
	actors[1].set("invincible_time_left", 0.8)
	manager.call("_select_member", 2)
	check(is_equal_approx(float(manager.get("_pocket_watch_left")), 0.4), "rapid switch does not extend window")
	check(not bool(actors[1].get("collectible_switch_protected")) and bool(actors[2].get("collectible_switch_protected")), "only new controller inherits remaining window")
	check(bool(actors[1].get("is_invincible")) and is_equal_approx(float(actors[1].get("invincible_time_left")), 0.8), "ordinary hit invulnerability preserved")
	actors[2].set("is_invincible", false)
	var hp: float = float(actors[2].get("current_hp"))
	actors[2].call("take_damage", 1.0, &"spell")
	check(is_equal_approx(float(actors[2].get("current_hp")), hp), "C040 blocks real incoming damage")
	manager.call("_update_pocket_watch", 0.4)
	check(not bool(actors[2].get("collectible_switch_protected")), "C040 expires")
	manager.call("_select_member", 0)
	check(is_equal_approx(float(manager.get("_pocket_watch_left")), 0.6), "later switch opens new window")

## Compare actual normal attack cooldown and spin damage cadence, preserving animation hit timing.
func kingslayer_attack_speed_cases() -> void:
	var king: Node2D = actors[1] as Node2D
	var target: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	current_scene.add_child(target)
	target.set_physics_process(false)
	target.global_position = king.global_position + Vector2.RIGHT * 8.0
	target.set("current_hp", 100.0)
	king.set("is_controlled", true)
	king.set("manual_attack_input", Vector2.RIGHT)
	king.set("is_rescuing", false)
	king.set("sprint_time_left", 0.0)
	var base: float = float(king.get("melee_interval"))
	var spin_base: float = float(king.get("spin_hit_interval"))
	for id: String in ["", "C039", "C033"]:
		gs.set("collectibles", {} if id.is_empty() else {id: 1})
		gs.set("originium_ingots", 20)
		var rate: float = 1.15 if id == "C039" else 1.08 if id == "C033" else 1.0
		king.set("attack_override", 0)
		king.set("_attack_elapsed", -1.0)
		king.set("_attack_cooldown", 0.0)
		king.call("_update_melee", 0.0)
		check(is_equal_approx(float(king.get("_attack_cooldown")), base / rate), "real kingslayer normal cooldown " + id)
		check(is_equal_approx(float(king.call("get_attack_interval")), base / rate), "normal threat cadence " + id)
		king.call("_update_melee", 0.139)
		check(not bool(king.get("_attack_hit")), "normal hit stays after 0.139s " + id)
		king.call("_update_melee", 0.002)
		check(bool(king.get("_attack_hit")), "normal hit remains at 0.14s " + id)
		king.set("attack_override", 1)
		king.set("_spin_hit_left", 0.0)
		king.call("_update_melee", 0.0)
		check(is_equal_approx(float(king.get("_spin_hit_left")), spin_base / rate), "real kingslayer spin tick " + id)
		check(is_equal_approx(float(king.call("get_attack_interval")), spin_base / rate), "spin threat cadence " + id)
	king.set("attack_override", 0)
	target.free()

## Check actual initialization after carry restoration, safe rooms, and solo fallback.
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("collectibles", {"C043": 1})
	await enter("res://scene/chapter3/chapter3_quarry.tscn")
	check(actors.size() == 3, "three real recruited roles")
	for actor: Node in actors:
		check(is_equal_approx(float(actor.get("shield_cells")), 1.5 if str(actor.name) == "Skullshatterer" else 0.5), "C043 applied after restore " + str(actor.name))
	actors[0].call("apply_collectible_room_shields", actors)
	check(is_equal_approx(float(actors[0].get("shield_cells")), 0.5), "duplicate initialization does not stack")
	gs.call("restore_room_checkpoint")
	await enter("res://scene/chapter3/chapter3_quarry.tscn")
	check(is_equal_approx(float(actors[0].get("shield_cells")), 0.5), "same room reentry cannot farm C043")
	actors[0].set("shield_cells", float(gs.call("get_max_shield_cells", "w")) - 0.25)
	actors[1].set("shield_cells", 0.0)
	actors[1].call("force_down")
	manager.call("save_party")
	await enter("res://scene/chapter3/chapter3_sandridge.tscn")
	check(is_equal_approx(float(actors[0].get("shield_cells")), float(gs.call("get_max_shield_cells", "w"))), "C043 clamps carried shield to role capacity")
	check(bool(actors[1].get("is_downed")) and is_zero_approx(float(actors[1].get("shield_cells"))), "C043 skips carried downed role")
	actors[1].call("revive")
	manager.set("_pocket_watch_left", 0.0)
	manager.call("_select_member", 0)
	watch_cases()
	arts_cases()
	kingslayer_attack_speed_cases()
	gs.set("originium_ingots", 0)
	gs.set("collectibles", {"C039": 1})
	for actor: Node in actors:
		check(is_equal_approx(float(gs.call("get_damage_bonus", gs.call("role_of", actor))), -0.25), "C039 attack penalty shared")
		check(float(gs.call("get_fire_bonus", gs.call("role_of", actor))) > 0.0, "C039 attack speed shared")
	gs.call("reset_run")
	gs.set("collectibles", {"C043": 1})
	await enter("res://scene/floor2/floor2_reward1.tscn")
	for actor: Node in actors:
		check(is_zero_approx(float(actor.get("shield_cells"))), "safe room grants no shield")
	gs.call("reset_run")
	gs.set("collectibles", {"C043": 1})
	await enter("res://scene/chapter4/chapter4_shop_floor3.tscn")
	for actor: Node in actors:
		check(is_equal_approx(float(actor.get("shield_cells")), 1.0 if str(actor.name) == "Skullshatterer" else 0.0), "shop grants no C043 shield")
	gs.call("reset_run")
	gs.set("collectibles", {"C043": 1})
	await enter("res://scene/floor1/floor1_1.tscn")
	check(manager == null, "early room uses solo W")
	check(is_equal_approx(float(actors[0].get("shield_cells")), 0.5), "C043 solo restore path")
	arts_cases()
	gs.set("collectibles", {"C043": 1})
	actors[0].set("shield_cells", 0.5)
	gs.call("save_player_state", float(actors[0].get("current_hp")), 0.5)
	await enter("res://scene/floor1/floor1_2.tscn")
	check(is_equal_approx(float(actors[0].get("shield_cells")), 1.0), "solo half shield survives carry before room bonus")
	actors.clear()
	manager = null
	var closing_room: Node = current_scene
	current_scene = null
	closing_room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("COLLECTIBLE_PARTY: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)