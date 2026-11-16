## ===== 双Boss四格间距、分开索敌与互斥技能实际运行 =====
extends "res://_tools/tests/support/test_harness.gd"
class Target:
	extends Node2D
	var current_hp: float = 100.0
	var is_dead: bool = false
	var is_downed: bool = false
## 自动加载就绪后创建实际地图。
func _initialize() -> void:
	_run.call_deferred()
## 失败有准确标签及非零退出。
## 在真实地面和物理帧上验证行为，冻结无关编队时钟。
func _run() -> void:
	await process_frame
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var battle: Node = room.get_node("WaveSpawner")
	battle._current_wave_index = 6
	battle._load_wave()
	battle._planned.clear()
	var chen: Node2D = battle.bosses[0] as Node2D
	var hoshi: Node2D = battle.bosses[1] as Node2D
	check(battle.boss_rules.chen_hp == 250.0 and battle.boss_rules.hoshi_hp == 380.0 and battle.shared_hp == 320.0, "canonical individual and shared HP")
	for boss: Node2D in [chen, hoshi]:
		boss.call("finish_arrival")
		boss.set_physics_process(false)
		boss.set("_skill_left", {"restore":10000.0,"secondary":10000.0,"effect":10000.0})
		boss.set("_attack_left",10000.0)
	for member: Node in get_nodes_in_group(&"player") + get_nodes_in_group(&"chapter4_support"):
		member.remove_from_group(&"player")
		member.remove_from_group(&"chapter4_support")
	room.process_mode = Node.PROCESS_MODE_INHERIT
	battle.set_physics_process(false)
	battle.set_process(false)
	for actor: Node in get_nodes_in_group(&"player") + get_nodes_in_group(&"enemy") + get_nodes_in_group(&"chapter4_support"):
		actor.set_physics_process(false)
	await physics_frame
	await physics_frame
	var a: Target = Target.new()
	var b: Target = Target.new()
	room.add_child(a)
	room.add_child(b)
	a.add_to_group(&"player")
	b.add_to_group(&"player")
	a.global_position = Vector2(600,400)
	b.global_position = Vector2(680,400)
	chen.global_position = Vector2(560,400)
	hoshi.global_position = Vector2(585,400)
	var first: Node = chen.call("_pick_boss_target") as Node
	var second: Node = hoshi.call("_pick_boss_target") as Node
	check(first != second and first != null and second != null, "different targets when two alive")
	for frame: int in range(180):
		await physics_frame
		chen.call("_physics_process",1.0/60.0)
		hoshi.call("_physics_process",1.0/60.0)
	check(chen.global_position.distance_to(hoshi.global_position) >= 62.0, "actual physics attempts four tile separation")
	b.is_downed = true
	check(chen.call("_pick_boss_target") == a and hoshi.call("_pick_boss_target") == a, "single alive target remains attackable")
	var freed_id: int = a.get_instance_id()
	a.queue_free()
	await process_frame
	var fallback: Node = chen.call("_pick_boss_target") as Node
	check(fallback == null or (is_instance_valid(fallback) and fallback.get_instance_id() != freed_id), "freed target weak reservation excluded")
	hoshi.set("thorns_left",0.0)
	var shield: Node2D = battle.boss_spawn_effect(hoshi,"shield") as Node2D
	check(battle.boss_effect_active(hoshi,"shield"), "actual orbit shield active")
	check(shield != null and float(shield.get("lifetime")) == 8.0 and float(shield.get("hit_damage")) == 2.0, "real fourth-floor shield uses eight seconds and two base damage")
	hoshi.set("_skill_left", {"restore":10000.0,"secondary":0.0,"effect":0.0})
	hoshi.call("_tick_skills",0.01)
	check(hoshi.get("thorns_left") == 0.0, "active shield prevents thorns")
	battle.boss_cancel_skills(hoshi)
	await process_frame
	hoshi.set("_skill_left", {"restore":10000.0,"secondary":0.0,"effect":0.0})
	hoshi.call("_tick_skills",0.01)
	check(hoshi.get("thorns_left") == 5.0 and not battle.boss_effect_active(hoshi,"shield"), "simultaneous ready slots choose thorns only")
	battle.boss_spawn_effect(hoshi,"shield")
	check(not battle.boss_effect_active(hoshi,"shield"), "room also guards external shield activation")
	hoshi.set("thorns_left",0.0)
	hoshi.set("_skill_left", {"restore":10000.0,"secondary":16.0,"effect":0.0})
	hoshi.call("_tick_skills",0.01)
	check(battle.boss_effect_active(hoshi,"shield"), "waiting shield starts when thorns expire")
	battle.call("_update_boss_hud")
	var hud: CanvasLayer = battle.get("_boss_hud") as CanvasLayer
	var meters: Array = hud.get("_ultimate_bars") as Array
	check(meters.size() == 2 and is_equal_approx((meters[1] as ProgressBar).value, 1.0), "shared health has a separate full shield meter on cast")
	var live_shield: Node2D = (hoshi.get("_ultimate_effect") as WeakRef).get_ref() as Node2D
	live_shield.set("age", 4.0)
	battle.call("_update_boss_hud")
	check(is_equal_approx((meters[1] as ProgressBar).value, 0.25), "shield meter retracts according to active lifetime")
	var black: Node = (load("res://resources/enemies/common/enemy_heisuo.tscn") as PackedScene).instantiate()
	room.add_child(black)
	check(is_equal_approx(float(black.get("slash_radius")),76.8), "Heisuo slash radius reduced twenty percent")
	room.queue_free()
	await process_frame
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	OS.delay_msec(200)
	await create_timer(0.1).timeout
	print("BOSS_COORDINATION: checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
