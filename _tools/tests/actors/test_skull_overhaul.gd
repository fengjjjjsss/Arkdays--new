## ===== 碎骨效果重制：真实近战、法术榴弹、平台与道具共享 =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node = null
var gs: Node = null
var skull: Node = null

## 等待自动加载完成后建立正式三人测试场。
func _initialize() -> void:
	call_deferred("_run")

## 每项断言独立报告失败。
## 实际敌人冻结移动，独立复制配置隔离测试间法抗。
func dummy(point: Vector2, hp: float = 50.0, defense: float = 0.0, resistance: float = 0.0) -> Node:
	var enemy: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node
	enemy.config = enemy.config.duplicate() as EnemyConfig
	enemy.config.defense = defense
	enemy.config.magic_resistance = resistance
	enemy.config.touch_damage = 0.0
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.max_hp = int(ceilf(hp))
	enemy.current_hp = hp
	return enemy

## 测试直接授予合法系列的逐级效果。
func grant(series: String, level: int) -> void:
	for index: int in range(1, level + 1):
		gs.grant_effect("sk_%s_%d" % [series, index])

## 统计未排队销毁的真实危险体。
func live_count(group: StringName) -> int:
	var count: int = 0
	for node: Node in get_nodes_in_group(group):
		if not node.is_queued_for_deletion():
			count += 1
	return count

## 检查真实技能路径与组合条件，不依赖随机抽样。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.reset_run()
	## 刺阵II+、制高等级受危机门槛限制，按最高危机授予才能覆盖全部等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	gs.kingslayer_unlocked = true
	gs.skullshatterer_unlocked = true
	room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	for member: Node in room.get("members"):
		member.set_physics_process(false)
		(member as CollisionObject2D).collision_layer = 0
		if str(member.get("role_id")) == "skullshatterer":
			skull = member as Node
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	room.set_process(false)
	room.set_physics_process(false)
	check(skull != null, "正式测试场创建碎骨")
	if skull == null:
		quit(1)
		return
	skull.is_controlled = true
	skull.global_position = Vector2(100, 100)
	var baseline_damage: float = skull.get_attack_damage()
	grant("bayonet", 1)
	skull.set("_attack_elapsed", 0.1)
	check(not skull._gun_locked(), "刺阵I仅加范围，不限制同时枪弹")
	skull.set("_attack_elapsed", -1.0)
	grant("bayonet", 3)
	check(is_equal_approx(skull.get_attack_radius(), 67.2), "刺阵范围增加20%")
	check(is_equal_approx(skull.get_attack_damage(), baseline_damage + 1.0), "刺阵最终刺刀伤害增加1")
	skull.set("_attack_elapsed", 0.1)
	check(not skull._fire_bullets(Vector2.RIGHT), "刺刀动作禁同时开枪")
	skull.set("_attack_elapsed", -1.0)
	skull.grenade_charges = 0
	var victim: Node = dummy(Vector2(110, 100), 0.5)
	skull.call("_attack_enemy", victim)
	check(skull.grenade_charges == 1, "刺刀击杀充能1")
	victim = dummy(Vector2(110, 100), 0.5)
	skull.call("_attack_enemy", victim)
	check(skull.grenade_charges == 1, "3秒内第二次击杀不重复充能")
	grant("burning_blade", 3)
	victim = dummy(Vector2(120, 100), 50.0, 100.0, 1.0)
	var before: float = victim.current_hp
	skull.call("_attack_enemy", victim)
	check(is_equal_approx(before - victim.current_hp, skull.get_attack_damage() - 0.5), "灼刃忽略防御且忽略0.5法抗")
	grant("bone_slash", 3)
	skull.grenade_charges = 0
	victim.apply_defense_break(1)
	skull.call("_attack_enemy", victim)
	check(victim.defense_break_level() == 2, "空储备刺刀享有骨斩III破防升级")
	grant("mobility_gamma", 1)
	skull.mount_cooldown = 8.0
	skull.set("_gamma_left", 0.0)
	skull.call("_on_defense_break_applied")
	check(skull.mount_cooldown == 0.0, "机动伽马立即清登台CD")
	skull.mount_cooldown = 8.0
	skull.call("_on_defense_break_applied")
	check(skull.mount_cooldown == 8.0, "机动伽马2秒内不再次清CD")
	grant("molten_grenade", 2)
	skull.call("_spawn_grenade", Vector2(200, 100), Vector2.ZERO, true, 3.0)
	var grenade: Node = get_nodes_in_group(&"skull_grenade").back() as Node
	grenade.set_physics_process(false)
	check(grenade.damage_kind == &"spell" and is_equal_approx(grenade.blast_radius, 27.2), "熔弹法术且半径降低15%")
	victim = dummy(Vector2(200, 100), 50.0, 100.0, 1.0)
	grenade.call("_apply_explosion")
	check(is_equal_approx(victim.current_hp, 47.5), "熔弹忽略防御且忽略0.5法抗")
	grant("mount_gun", 1)
	skull.is_elevated = true
	check(is_equal_approx(skull.grenade_recharge_speed(), 0.85), "架枪台上充能速度-15%")
	check(is_equal_approx(skull.call("_get_effective_fire_interval"), 0.66 / 1.25), "架枪台上射速+25%")
	skull.is_elevated = false
	skull.set("_dismount_recharge_left", 3.0)
	check(is_equal_approx(skull.grenade_recharge_speed(), 1.25), "架枪下台充能速度+25%")
	var cfg: PickupConfig = PickupConfig.new()
	cfg.duration = 6.0
	cfg.move_speed_multiplier = 2.0
	cfg.temp_damage_bonus = 3
	cfg.shield_cells = 1
	var shared: PickupConfig = skull.make_shared_pickup(cfg)
	check(shared.duration == 6.0 and shared.move_speed_multiplier == 1.5, "广域数值增益减半且时长不变")
	check(shared.temp_damage_bonus == 1.5 and shared.shield_cells == 0.5, "广域伤害与护盾数值均减半")
	cfg.pierce_count = 1
	shared = skull.make_shared_pickup(cfg)
	check(shared.duration == 6.0 and shared.pierce_count == 1, "广域W穿透数量向上取整但时长不变")
	check(cfg.duration == 6.0 and cfg.temp_damage_bonus == 3, "广域不修改原配置")
	skull.call("_spawn_dud")
	var dud: Node = get_nodes_in_group(&"skull_dud").back() as Node2D
	dud.set_physics_process(false)
	check(dud.get("delay") == 2.0 and dud.get("friendly_damage") == 0.5, "军需未爆弹两秒且友伤0.5")
	dud.call("push_by_bayonet", Vector2.UP)
	check(dud.get("direction") == Vector2.UP and dud.get("friendly_damage") == 0.0, "军需II推动方向与取消友伤")
	victim = dummy(dud.global_position, 50.0, 100.0)
	dud.call("detonate")
	check(victim.current_hp == 48.0, "军需未爆弹造成2法伤")
	skull.call("_spawn_burning_ground", Vector2(300, 100))
	var field: Node = get_nodes_in_group(&"skull_burning_ground").back() as Node2D
	field.set_physics_process(false)
	victim = dummy(Vector2(300, 100), 50.0, 100.0)
	field.call("_apply_tick")
	check(victim.current_hp == 49.5, "灼刃火区固定0.5法伤")
	check(not skull.request_platform_toggle(), "火区存活期间禁止登台")
	field.call("_update_spread")
	victim.global_position = Vector2(350, 100)
	var fire_count: int = live_count(&"skull_burning_ground")
	field.call("_update_spread")
	check(live_count(&"skull_burning_ground") == fire_count + 1, "灼刃火区进入者离开时传播")
	field.call("_update_spread")
	check(live_count(&"skull_burning_ground") == fire_count + 1, "单敌不重复传播同一火区")
	skull.call("_spawn_burning_ground", Vector2(350, 100))
	var independent: Node = get_nodes_in_group(&"skull_burning_ground")[-1]
	independent.call("_update_spread")
	victim.global_position = Vector2(400, 100)
	fire_count = live_count(&"skull_burning_ground")
	independent.call("_update_spread")
	check(live_count(&"skull_burning_ground") == fire_count + 1, "独立刺刀火区允许同一敌人再次传播")
	grant("supply", 2)
	seed(1234)
	var duds_before: int = live_count(&"skull_dud")
	for index: int in range(50):
		skull.call("_on_pickup_collected")
	check(live_count(&"skull_dud") > duds_before, "军需通过道具拾取回调生成未爆弹")
	grant("wide", 2)
	for member: Node in room.get("members"):
		if str(member.get("role_id")) == "kingslayer":
			member.global_position = skull.global_position + Vector2(10, 0)
			var pierce: PickupConfig = load("res://resources/pickups/pickup_pierce.tres") as PickupConfig
			skull.call("_share_wide_pickup", pierce)
			check(is_equal_approx(float(member.get("attack_override_left")), 3.0), "广域弑君者突刺共享原6秒的一半，持续3秒")
			var previous: float = float(member.get("sprint_time_left"))
			var form: PickupConfig = PickupConfig.new()
			form.pickup_type = PickupConfig.PickupType.SPIRAL
			skull.call("_share_wide_pickup", form)
			check(is_equal_approx(float(member.get("sprint_time_left")), previous), "广域不共享形态强化")
			grant("wide", 4)
			member.set("attack_override_left", 0.0)
			skull.call("_share_wide_pickup", pierce)
			check(is_equal_approx(float(member.get("attack_override_left")), 6.0), "广域IV完整共享弑君者突刺6秒")
			form.duration = 4.0
			skull.call("_share_wide_pickup", form)
			check(float(member.get("sprint_time_left")) >= 4.0, "广域IV共享形态强化")
			grant("wide", 2)
	grant("high_ground", 2)
	skull.is_elevated = true
	skull.high_ground_left = 20.0
	check(not skull._fire_bullets(Vector2.RIGHT), "制高II压制状态禁枪")
	skull.is_elevated = false
	skull.call("_on_platform_dismount", Vector2(100, 100))
	check(skull.get("_suppression_left") == 2.0, "制高II下台保留2秒")
	grant("bone_slash", 4)
	var dead: Node = dummy(Vector2(400, 100), 0.5)
	dead.apply_defense_break(1)
	var baseline_count: int = live_count(&"skull_grenade")
	for index: int in range(5):
		var target: Node = dummy(Vector2(400 + index * 10, 100))
		target.apply_defense_break(1)
	skull.call("_chain_grenades_on_break_death", dead)
	check(live_count(&"skull_grenade") - baseline_count == 3, "骨斩IV每次至多向3敌发弹")
	skull.grenade_charges = 0
	skull.grenade_recharge = 0.0
	skull.set("_dismount_recharge_left", 0.0)
	skull.call("_update_grenade_recharge", 5.0)
	check(skull.grenade_charges == 0, "骨斩IV原5秒不足以恢复1格")
	skull.call("_update_grenade_recharge", 1.0)
	check(skull.grenade_charges == 1, "骨斩IV加1秒充能后6秒恢复1格")
	var hunting: Node = (load("res://scene/effects/hunt_ground.gd") as Script).new()
	hunting.set("enemy_move_bonus", 0.15)
	room.add_child(hunting)
	hunting.set_physics_process(false)
	hunting.global_position = Vector2(500, 100)
	victim = dummy(Vector2(500, 100))
	var original_speed: float = float(victim.call("_get_speed"))
	hunting.call("_physics_process", 0.01)
	check(is_equal_approx(float(victim.call("_get_speed")), original_speed * 1.15), "猎场II场内敌人移动速度+15%")
	victim.global_position = Vector2(600, 100)
	victim.call("_update_effect_states", 0.1)
	check(is_equal_approx(float(victim.call("_get_speed")), original_speed), "离开猎场后敌移速恢复")
	skull.status.apply_stun(1.0)
	check(not skull.request_platform_toggle() and not skull.request_grenade(), "短暂状态晕眩禁止登台与榴弹")
	skull.is_controlled = false
	skull.ai_move_input = Vector2.RIGHT
	var original_point: Vector2 = skull.global_position
	skull.call("_physics_process", 0.1)
	check(skull.global_position == original_point, "短暂状态晕眩禁止移动")
	print("SKULL_OVERHAUL_RESULT checks=%d failures=%d" % [checks, failures])
	room.queue_free()
	await process_frame
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	quit(0 if failures == 0 else 1)
