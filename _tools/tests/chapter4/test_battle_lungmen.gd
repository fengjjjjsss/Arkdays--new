## ===== 战斗模式龙门合击与黑蓑技能回归 =====
extends "res://_tools/tests/support/test_harness.gd"

## 延迟至自动加载完成。
func _initialize() -> void:
	call_deferred("_run")

## 使用真实敌人场景，推进物理时钟。
func _run() -> void:
	await process_frame
	root.get_node("GameState").set("run_mode", "battle")
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var victim: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	victim.set_script(load("res://_tools/tests/chapter4/lungmen_victim.gd"))
	room.add_child(victim)
	victim.position = Vector2(260, 100)
	var chen: Variant = (load(EnemyPaths.scene_path("enemy_chen")) as PackedScene).instantiate()
	var hoshi: Variant = (load(EnemyPaths.scene_path("enemy_hoshiguma")) as PackedScene).instantiate()
	for unit: Variant in [chen, hoshi]:
		room.add_child(unit)
		unit.set_physics_process(false)
		unit.configure_boss(room, 2)
		unit.finish_arrival()
		unit.position = Vector2(80, 100)
	chen.position.x -= 24.0
	hoshi.thorns_left = 2.0
	check(not chen.try_pair_strike(hoshi), "no joint while thorns")
	hoshi.receive_boss_damage(2.0, victim)
	hoshi.receive_boss_damage(2.0, victim)
	check(victim.hits.size() == 1, "thorns per attacker cooldown")
	hoshi.thorns_left = 0.0
	victim.hits.clear()
	check(chen.try_pair_strike(hoshi), "pair starts")
	var skill: Variant = chen.strike
	check(skill == hoshi.strike and skill.damage_scale(chen, victim) == 0.1, "front cover")
	check(skill.ai_danger_at(victim.position, Vector2.ZERO, 0.4) > 0.0, "lane warning")
	for i: int in range(150):
		skill.advance(1.0 / 60.0)
	check(skill.stage == "jump" and victim.hits == [1.5], "single push and vault")
	for i: int in range(22):
		skill.advance(1.0 / 60.0)
	var locked: Vector2 = skill.aim
	victim.position.y += 16.0
	for i: int in range(35):
		skill.advance(1.0 / 60.0)
	check(skill.stage == "impact" and chen.position.distance_to(locked) < 0.1, "landing stays locked")
	check(victim.hits == [1.5, 4.0], "center does not stack")
	victim.position = chen.position + Vector2(32, 0)
	for i: int in range(30):
		skill.advance(1.0 / 60.0)
	check(victim.hits == [1.5, 4.0, 2.0], "one rift hit")
	check(skill.stage == "recover" and skill.duration == 2.5, "shared recovery")
	hoshi._cancel_swing()
	check(chen.strike == null and hoshi.strike == null and not chen.has_meta(&"battle_busy"), "interrupt releases both")
	victim.position = chen.position + Vector2(80, 0)
	chen.receive_boss_damage(3.0, victim)
	chen.receive_boss_damage(3.0, victim)
	check(chen.strike.stage == "parry" and chen.strike.damage_scale(chen, victim) == 0.0, "counter window")
	chen._cancel_swing()
	victim.hits.clear()
	chen._begin_tech("combo", victim)
	for i: int in range(180):
		chen.strike.advance(1.0 / 60.0)
	check(chen.strike.cut == 2 and chen.strike.stage == "recover", "two dashes and final sweep")
	chen._cancel_swing()
	var boss: Variant = (load(EnemyPaths.scene_path("enemy_heisuo")) as PackedScene).instantiate()
	room.add_child(boss)
	boss.set_physics_process(false)
	boss.start_battle()
	boss._begin_mirror(victim)
	check(boss._clones.size() == 3 and boss.action == &"mirror", "four silhouettes including true body")
	boss._take_damage(5.0, victim)
	check(boss._clones.is_empty() and is_equal_approx(boss.status.stun_time_left, 2.0), "true body cancels clones")
	boss.status.update(2.1)
	boss._begin_mirror(victim)
	boss._physics_process(2.51)
	check(boss.action == &"converge", "mirror timeout sends four thrusts")
	victim.hits.clear()
	for clone: Node2D in boss._clones:
		clone.call("_physics_process", 0.5)
	check(victim.hits.size() == 1, "converging clones share one hit")
	boss._cancel_attacks()
	boss._begin_hunt(victim)
	for index: int in range(2):
		boss._physics_process(0.31)
		check(boss.action == &"hunt" and boss.ai_danger_at(victim.position, Vector2.ZERO, 0.1) > 0.0, "cut warning")
		victim.position += Vector2(130, 130)
		boss._physics_process(0.71)
	check(boss.action == &"recover" and boss._action_duration == 2.0 and not boss.is_in_group(&"battle_warning"), "two dodges punish")
	boss.current_hp = 50.0
	boss._leave_echo()
	boss._leave_echo()
	boss._leave_echo()
	check(boss._silent() and boss._echoes.size() == 2 and boss._echoes[0].damage_override == 1.0, "silent phase echo cap")
	boss._cancel_attacks()
	victim.hits.clear()
	boss.current_hp = 150.0
	boss._begin_hunt(victim)
	for i: int in range(3):
		boss._physics_process(0.31)
		boss._physics_process(0.71)
	check(victim.hits == [2.0, 2.0, 3.0], "three cuts on marked target")
	await _fifth(room, victim)
	room.queue_free()
	await process_frame
	await process_frame
	await _real_room()
	print("BATTLE_LUNGMEN checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 第五层原属性与荆棘时间独立，集团指令期间让出个人技。
func _fifth(room: Node2D, victim: Node2D) -> void:
	var actor: Variant = (load(EnemyPaths.scene_path("enemy_hoshiguma")) as PackedScene).instantiate()
	actor.set_script(load("res://resources/enemies/common/chapter5_lungmen_boss.gd"))
	actor.boss_role = "hoshiguma"
	actor.config = load("res://resources/config/chapter5_boss_catalog.gd").boss_config("enemy_hoshiguma")
	room.add_child(actor)
	actor.set_physics_process(false)
	actor.configure_boss(room, 2)
	actor.finish_arrival()
	actor.position = victim.position - Vector2(86, 0)
	actor.set_meta(&"battle_formation", true)
	actor._tech_left = 0.0
	actor._skill_left.secondary = 0.0
	actor._physics_process(0.05)
	check(actor.strike == null and actor.thorns_left == 0.0, "formation blocks new personals")
	actor.remove_meta(&"battle_formation")
	actor._physics_process(0.05)
	check(actor.strike.kind == "shield" and actor.config.move_speed == 40.0, "fifth shield rush with authored speed")
	actor._cancel_swing()
	actor._tick_skills(0.05)
	check(actor.thorns_left == 5.0, "fifth thorns duration unchanged")
	await process_frame

## 真实房间直接加载两个首领波，检查补给与跨阈值间隔。
func _real_room() -> void:
	var room: Node2D = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate()
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var battle: Variant = room.get_node("WaveSpawner")
	battle._current_wave_index = 3
	battle._load_wave()
	var hoshi: Variant = battle.bosses[0]
	hoshi.finish_arrival()
	check(hoshi.config.max_hp == 350, "battle chapter four base health")
	var shield: Variant = battle.boss_spawn_effect(hoshi, "shield")
	check(shield.lifetime == 6.0, "shortened spinning shield")
	battle.boss_cancel_skills(hoshi)
	hoshi.force_phase_two()
	hoshi.transition_left = 0.0
	hoshi._skill_left.secondary = 0.0
	hoshi._tick_skills(0.01)
	check(hoshi.thorns_left == 4.0, "shortened chapter four thorns")
	hoshi.queue_free()
	battle.bosses.clear()
	await process_frame
	battle._current_wave_index = 6
	battle._load_wave()
	var drops: Array[String] = []
	for node: Node in room.get_children():
		if node.get_script() == load("res://scene/items/pickup.gd"):
			drops.append(node.get("config").resource_path.get_file())
	check(drops.count("pickup_ally_heal.tres") == 1 and drops.count("pickup_ally_shield.tres") == 1, "one of each before the final pair")
	var chen: Variant = battle.bosses[0]
	hoshi = battle.bosses[1]
	chen.finish_arrival()
	hoshi.finish_arrival()
	battle.shared_hp = battle.shared_max_hp() * 0.71
	battle._tick_pair(0.1)
	check(chen.strike == null, "above first threshold")
	battle.shared_hp = battle.shared_max_hp() * 0.69
	battle._tick_pair(0.1)
	check(chen.strike != null and battle._pair_count == 1, "first threshold")
	chen._cancel_swing()
	battle.shared_hp = battle.shared_max_hp() * 0.25
	battle._tick_pair(19.9)
	check(chen.strike == null, "minimum twenty seconds")
	battle._tick_pair(0.11)
	check(chen.strike != null and battle._pair_count == 2, "second threshold")
	chen._cancel_swing()
	battle._tick_pair(21.0)
	check(chen.strike == null, "no extra casts")
	room.queue_free()
	await process_frame
	await process_frame
	await release_test_audio(self)
