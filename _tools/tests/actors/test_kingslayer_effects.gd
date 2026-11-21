## ===== 弑君者效果链：暴击基线 / 狼牙 I~IV / 血盾 / 收刀 / 余势 / 擦弹 =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_kingslayer_effects.gd
##
## 说明：测试里用"强制暴击"（把 next_attack_crit_bonus 拉到 1.0，这正是绕袭/暗杀的机制）
## 来把随机性去掉，从而对狼牙 II/III/IV 做**确定性**断言；暴击基线本身用统计断言。
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node
var room: Node
var ks: Node


func _initialize() -> void:
	call_deferred("_run")


func _spawn_dummy(position: Vector2, hp: float) -> Node:
	var enemy: Node = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = position
	enemy.set("max_hp", int(maxf(hp, 1.0)))
	enemy.set("current_hp", hp)
	## 关掉**所有**（含嵌套）接触判定：假人常贴在弑君者身边做"穿敌/猎物"测试，
	## 接触伤害会打掉隐匿、甚至把弑君者打倒（自动复活会按快照恢复 dodge_charges，抹掉刚补的一格）。
	## 注意：**只关 Area 的 monitoring，不动敌人躯干的 CollisionShape2D**——后者还要给反射弹做命中目标。
	for area: Node in enemy.find_children("*", "Area2D", true, false):
		(area as Area2D).set_deferred("monitoring", false)
	return enemy


## 强制暴击地打一下（绕过随机，只验狼牙链）。
func _forced_crit_attack(enemy: Node) -> void:
	ks.set("next_attack_crit_bonus", 1.0)
	ks.call("_attack_enemy", enemy)


func _hp(enemy: Node) -> float:
	return float(enemy.get("current_hp"))


## 造一发真实的敌方子弹（`ranged_bullet.tscn`），用于防反测试。
func _spawn_bullet(position: Vector2, direction: Vector2) -> Node:
	var bullet: Node = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate()
	room.add_child(bullet)
	bullet.global_position = position
	bullet.call("setup", direction, 1.0)
	return bullet


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor2/floor2_reward1.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	var squad: Node = room.get_node_or_null("MainlineSquad")
	squad.set_process(false)
	squad.set_physics_process(false)
	var dialogue: Node = squad.get("_dialogue")
	if dialogue != null:
		dialogue.set_process(false)
		for index: int in range(12):
			if not bool(dialogue.call("is_playing")):
				break
			dialogue.call("_process", 30.0)
	squad.set("cinematic", false)
	## 手动结束对白演算后解除房间冻结，真实子弹才能执行物理飞行。
	room.process_mode = Node.PROCESS_MODE_INHERIT
	## AI 也必须停：弑君者的 AI 会为了「突进一刀」调用 request_dodge()，
	## 而它会**消耗刚补回来的那一格**（假人只有 1 HP ⇒ 电脑判定可以冲上去收割）。
	## 不关掉的话，"击杀猎物补一格"的断言会随 AI 决策时机（负载/帧序）随机失败。
	for ai: Node in squad.get("_ais"):
		ai.set_physics_process(false)
		ai.set_process(false)
	var party: Array = squad.get("members")
	ks = party[1]
	ks.set_physics_process(false)
	## 把队员移出 Player 层：假人贴脸时不再触发敌方接触伤害（否则会把弑君者打倒，
	## 自动复活会按快照恢复 dodge_charges，让"击杀补一格"的断言偶发失败）。
	## 反射弹的命中判定用的是敌人自己的 EnemyBody 层，所以不受影响。
	for member: Node in party:
		(member as CollisionObject2D).collision_layer = 0
	ks.set("execution_chain_hop_seconds", 0.0) ## 回归按同步结算断言，逐跳时序另有专测
	_check(str(gs.call("role_of", ks)) == "kingslayer", "取到弑君者")

	# 1. 暴击基线：弑君者 5%，W 与碎骨 0%（统计 2000 次）
	var ks_crits: int = 0
	for index: int in range(2000):
		if CombatRules.roll_crit("kingslayer"):
			ks_crits += 1
	_check(ks_crits > 40 and ks_crits < 160, "弑君者暴击率约 5%%（2000 次中 %d 次）" % ks_crits)
	var w_crits: int = 0
	for index: int in range(500):
		if CombatRules.roll_crit("w"):
			w_crits += 1
	_check(w_crits == 0, "W 没有基础暴击")
	_check(is_equal_approx(CombatRules.crit_damage("kingslayer"), 1.15), "暴击伤害 1.15×")

	# 2. 狼牙I：对破防目标的暴击率加成写在数据里，并且攻击路径真的读它
	_check(bool(gs.call("grant_effect", "ks_wolf_fang_1")), "授予狼牙I")
	var vs_break: float = float(gs.call("get_role_series_stat", "kingslayer", "wolf_fang", "crit_chance_vs_break"))
	_check(vs_break > 0.0, "狼牙I 给对破防目标 +%.2f 暴击率" % vs_break)
	_check(is_equal_approx(CombatRules.crit_chance("kingslayer", vs_break), 0.3),
		"基础 5%% + 狼牙I %.2f = 30%%" % vs_break)

	# 3. 狼牙II：暴击命中使目标破防 +1
	_check(bool(gs.call("grant_effect", "ks_wolf_fang_2")), "授予狼牙II")
	var dummy_a: Node = _spawn_dummy(ks.global_position + Vector2(20.0, 0.0), 50.0)
	_forced_crit_attack(dummy_a)
	_check(int(dummy_a.call("defense_break_level")) == 1, "狼牙II：暴击命中把破防推到 1 级（实际 %d）"
		% int(dummy_a.call("defense_break_level")))
	var crit_damage: float = 2.0 * 1.15
	_check(is_equal_approx(50.0 - _hp(dummy_a), crit_damage), "暴击伤害 = 2×1.15 = %.2f（实际 %.2f）"
		% [crit_damage, 50.0 - _hp(dummy_a)])

	# 4. 狼牙III：破防到 4 级时发动处决（按破防等级 × 暴击伤害）
	_check(bool(gs.call("grant_effect", "ks_wolf_fang_3")), "授予狼牙III")
	var dummy_b: Node = _spawn_dummy(ks.global_position + Vector2(20.0, 0.0), 50.0)
	dummy_b.call("apply_defense_break", 3)
	var before_b: float = _hp(dummy_b)
	_forced_crit_attack(dummy_b)
	var execution: float = 2.0 * 4.0 * 1.15
	_check(is_equal_approx(before_b - _hp(dummy_b), crit_damage + execution),
		"狼牙III：普通暴击 %.2f + 处决 %.2f = %.2f（实际掉血 %.2f）"
		% [crit_damage, execution, crit_damage + execution, before_b - _hp(dummy_b)])
	_check(not bool(dummy_b.get("is_dead")), "血够厚的目标不会当场死（用于观察伤害）")

	# 5. 狼牙IV：处决击杀后瞬移到最近的敌人并造成75%原始处决伤害
	_check(bool(gs.call("grant_effect", "ks_wolf_fang_4")), "授予狼牙IV")
	## 先清掉前两步的残血目标，保证"最近的敌人"只有下面这个远敌，断言才唯一
	dummy_a.queue_free()
	dummy_b.queue_free()
	await process_frame
	var victim: Node = _spawn_dummy(ks.global_position + Vector2(24.0, 0.0), 11.0)
	victim.call("apply_defense_break", 3)
	var far_enemy: Node = _spawn_dummy(ks.global_position + Vector2(120.0, 0.0), 50.0)
	var before_far: float = _hp(far_enemy)
	_forced_crit_attack(victim)
	await process_frame
	_check(bool(victim.get("is_dead")), "处决击杀掉血薄的猎物")
	_check(is_equal_approx(before_far - _hp(far_enemy), execution * 0.75),
		"狼牙IV：连击把75%%原始处决伤害 %.2f 打到最近的敌人（实际 %.2f）" % [execution * 0.75, before_far - _hp(far_enemy)])
	_check((ks as Node2D).global_position.distance_to((far_enemy as Node2D).global_position) < 1.0,
		"狼牙IV：瞬移到距离最近的敌人身上")

	# 6. 血盾 / 收刀 / 余势（都走击杀事件总线，延迟一帧回调）
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "ks_blood_shield")), "授予血盾")
	gs.set("crisis_level", CrisisLevel.default_level())
	_check(bool(gs.call("grant_effect", "ks_sheath")), "授予收刀")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "ks_momentum")), "授予余势")
	gs.set("crisis_level", CrisisLevel.default_level())
	ks.set("shield_cells", 0.0)
	ks.set("kill_speed_left", 0.0)
	ks.set("next_dodge_scale", 1.0)
	var prey: Node = _spawn_dummy(ks.global_position + Vector2(20.0, 0.0), 2.0)
	_forced_crit_attack(prey)
	await process_frame
	await process_frame
	_check(bool(prey.get("is_dead")), "暴击击杀成功")
	_check(is_equal_approx(float(ks.get("shield_cells")), 1.0), "血盾：暴击击杀获得 1 点护盾（实际 %.1f）"
		% float(ks.get("shield_cells")))
	_check(float(ks.get("kill_speed_left")) > 0.0 and float(ks.call("kill_speed_multiplier")) > 1.0,
		"收刀：击杀后移速提高（×%.2f）" % float(ks.call("kill_speed_multiplier")))
	_check(float(ks.get("next_dodge_scale")) > 1.0, "余势：暴击击杀后下一次翻滚距离增加（×%.2f）"
		% float(ks.get("next_dodge_scale")))

	# 7. 擦弹：翻滚余雾期间挨打算一次成功躲避，下一格翻滚充能减免
	_check(bool(gs.call("grant_effect", "ks_grace")), "授予擦弹")
	ks.set("dodge_cd_discount_left", 0.0)
	ks.set("current_hp", 3.0)
	ks.set("dodge_protection_left", 0.4)
	ks.call("take_damage", 1.0)
	_check(is_equal_approx(float(ks.get("current_hp")), 3.0), "翻滚余雾期间不受伤")
	_check(float(ks.get("dodge_cd_discount_left")) > 0.0, "擦弹：记录一次成功躲避（减免 %.2f 秒）"
		% float(ks.get("dodge_cd_discount_left")))
	## 充能确实变快：把进度推到"原时长 - 减免"之上，应当立刻补回一格
	ks.set("dodge_protection_left", 0.0)
	ks.set("dodge_charges", 0)
	ks.set("recharge_elapsed", 1.6)
	var granted_before: int = int(ks.get("dodge_charges"))
	ks.call("_update_recharge", 0.01)
	_check(int(ks.get("dodge_charges")) > granted_before,
		"擦弹：2.0 秒的充能在减免后于 1.61 秒完成（实际 %d 格）" % int(ks.get("dodge_charges")))
	ks.set("dodge_cd_discount_left", 0.0)

	# 8. 每角色隔离：W 身上不会出现弑君者的狼牙
	_check(int(gs.call("get_effect_level", "w", "ks_wolf_fang")) == 0, "W 不受弑君者词条影响")

	# ================= 第二批：绕袭 / 踏敌 / 追猎 / 暗杀 / 乘危 / 孤注 / 挑衅 =================
	for stray: Node in get_nodes_in_group(&"enemy"):
		stray.queue_free()
	await process_frame

	# 9. 绕袭：成功躲避 → 下一次攻击的暴击与暴伤提高；III 让被翻滚穿过的敌人晕眩
	_check(bool(gs.call("grant_effect", "ks_raid_1")), "授予绕袭I")
	ks.set("next_attack_crit_bonus", 0.0)
	ks.set("next_attack_crit_damage_bonus", 0.0)
	ks.call("_on_dodge_success")
	_check(float(ks.get("next_attack_crit_bonus")) >= 0.2, "绕袭I：躲避后下次暴击 +%.2f"
		% float(ks.get("next_attack_crit_bonus")))
	_check(bool(gs.call("grant_effect", "ks_raid_2")), "授予绕袭II")
	ks.set("next_attack_crit_bonus", 0.0)
	ks.set("next_attack_crit_damage_bonus", 0.0)
	ks.call("_on_dodge_success")
	_check(float(ks.get("next_attack_crit_damage_bonus")) >= 0.15, "绕袭II：同时提高暴击伤害 +%.2f"
		% float(ks.get("next_attack_crit_damage_bonus")))
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "ks_raid_3")), "授予绕袭III")
	gs.set("crisis_level", CrisisLevel.default_level())
	ks.set("next_attack_crit_bonus", 0.0)
	var rolled: Node = _spawn_dummy(ks.global_position + Vector2(8.0, 0.0), 50.0)
	ks.call("_check_roll_through")
	_check(bool(rolled.call("is_stunned")), "绕袭III：被翻滚穿过的敌人晕眩")
	_check(float(ks.get("next_attack_crit_bonus")) >= 0.3, "绕袭III：进一步提高下次暴击 +%.2f"
		% float(ks.get("next_attack_crit_bonus")))

	# 10. 踏敌：翻滚穿过敌人时轻微击退
	_check(bool(gs.call("grant_effect", "ks_tread")), "授予踏敌")
	ks.set("_roll_through_ids", {})
	ks.call("_check_roll_through")
	_check((rolled.get("_knockback_velocity") as Vector2).length() > 0.0, "踏敌：穿过时被击退")

	# 11. 追猎：翻滚穿过 → 标记猎物；击杀猎物 → 结束翻滚冷却 + 续标 + 隐匿
	_check(bool(gs.call("grant_effect", "ks_hunt_1")), "授予追猎I")
	ks.set("_roll_through_ids", {})
	ks.call("_check_roll_through")
	_check(bool(rolled.get_meta(&"prey", false)) and int(ks.get("prey_id")) == rolled.get_instance_id(),
		"追猎I：翻滚穿过的敌人成为猎物")
	# 追猎I 的"击杀猎物立即结束翻滚冷却"，在补上 II/III 之前先单独验一次
	ks.set("dodge_charges", 0)
	ks.set("recharge_elapsed", 0.0)
	var prey_a: Node = _spawn_dummy(ks.global_position + Vector2(14.0, 0.0), 1.0)
	prey_a.set_meta(&"prey", true)
	ks.set("prey_id", prey_a.get_instance_id())
	ks.set("kill_speed_left", 0.0)
	_forced_crit_attack(prey_a)
	await process_frame
	await process_frame
	_check(bool(prey_a.get("is_dead")), "猎物被击杀")
	## 击杀总线是"延迟调用"，落点可能比一帧更晚（负载高时）：等它兑现再断言
	var refunded: bool = false
	for wait_step: int in range(8):
		if int(ks.get("dodge_charges")) >= 1:
			refunded = true
			break
		await process_frame
	_check(refunded, "追猎I：击杀猎物立即结束翻滚冷却（现有 %d 格｜收刀 %.2f｜prey_meta=%s｜已死=%s）"
		% [int(ks.get("dodge_charges")), float(ks.get("kill_speed_left")),
			str(prey_a.get_meta(&"prey", false)), str(prey_a.get("is_dead"))])
	_check(bool(gs.call("grant_effect", "ks_hunt_2")), "授予追猎II")
	_check(bool(gs.call("grant_effect", "ks_hunt_3")), "授予追猎III")
	var prey_b: Node = _spawn_dummy(ks.global_position + Vector2(10.0, 0.0), 1.0)
	rolled.queue_free() ## 清掉更近的目标，让"最近的敌人"唯一指向下面这个后继者
	await process_frame
	var successor: Node = _spawn_dummy(ks.global_position + Vector2(30.0, 0.0), 50.0)
	prey_b.set_meta(&"prey", true)
	ks.set("prey_id", prey_b.get_instance_id())
	ks.call("apply_stealth", 0.0)
	_forced_crit_attack(prey_b)
	await process_frame
	await process_frame
	await process_frame
	_check(int(gs.call("get_effect_level", "kingslayer", "ks_hunt")) >= 3, "诊断：追猎等级 ≥3")
	_check(bool(ks.call("is_stealthed")), "追猎III：击杀猎物后获得隐匿")
	_check(bool(successor.get_meta(&"prey", false)), "追猎II：最近的敌人自动成为新猎物")
	## 隐匿期间翻滚穿过敌人 → 隐匿延长
	ks.set("_roll_through_ids", {})
	var before_stealth: float = float((ks.get("status") as ActorStatus).stealth_time_left)
	ks.call("_on_roll_through", successor)
	_check(float((ks.get("status") as ActorStatus).stealth_time_left) > before_stealth,
		"追猎III：隐匿期间翻滚穿敌延长隐匿（%.2f → %.2f）"
		% [before_stealth, float((ks.get("status") as ActorStatus).stealth_time_left)])

	# 12. 暗杀：隐匿状态下攻击 +1，并且提高暴击率与暴击伤害
	_check(bool(gs.call("grant_effect", "ks_assassin_1")), "授予暗杀I")
	_check(bool(gs.call("grant_effect", "ks_assassin_2")), "授予暗杀II")
	ks.call("apply_stealth", 5.0)
	var assassin_target: Node = _spawn_dummy(ks.global_position + Vector2(12.0, 0.0), 50.0)
	ks.set("next_attack_crit_bonus", 0.0)
	ks.set("next_attack_crit_damage_bonus", 0.0)
	ks.set("next_attack_crit_bonus", 1.0) ## 强制暴击
	ks.call("_attack_enemy", assassin_target)
	var stealth_hit: float = 50.0 - _hp(assassin_target)
	_check(is_equal_approx(stealth_hit, (2.0 + 1.0) * (1.15 + 0.25)),
		"暗杀：隐匿下 (2+1)×(1.15+0.25) = %.2f（实际 %.2f）" % [(2.0 + 1.0) * (1.15 + 0.25), stealth_hit])

	# 13. 乘危贝塔：暴击击中破防状态的敌人 → 晕眩 0.5 秒
	_check(bool(gs.call("grant_effect", "ks_exploit_beta")), "授予乘危贝塔")
	var broken: Node = _spawn_dummy(ks.global_position + Vector2(12.0, 0.0), 50.0)
	broken.call("apply_defense_break", 2)
	ks.call("apply_stealth", 0.0)
	ks.set("next_attack_crit_bonus", 1.0)
	ks.call("_attack_enemy", broken)
	_check(bool(broken.call("is_stunned")), "乘危贝塔：暴击破防目标使其晕眩")
	_check(is_equal_approx(float((broken.get("status") as ActorStatus).stun_time_left), 0.5),
		"乘危贝塔：晕眩 0.5 秒（实际 %.2f）" % float((broken.get("status") as ActorStatus).stun_time_left))

	# 14. 乘危阿尔法：暴击击杀晕眩敌人 → 刷新附近其他晕眩敌人的晕眩时间
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(bool(gs.call("grant_effect", "ks_exploit_alpha")), "授予乘危阿尔法")
	gs.set("crisis_level", CrisisLevel.default_level())
	var victim_b: Node = _spawn_dummy(ks.global_position + Vector2(12.0, 0.0), 1.0)
	var neighbour: Node = _spawn_dummy(ks.global_position + Vector2(40.0, 0.0), 50.0)
	victim_b.call("apply_stun", 2.0)
	neighbour.call("apply_stun", 2.0)
	(neighbour.get("status") as ActorStatus).update(1.2) ## 让它只剩 0.8 秒
	_check(is_equal_approx(float((neighbour.get("status") as ActorStatus).stun_time_left), 0.8),
		"前置：附近敌人的晕眩只剩 0.8 秒")
	ks.set("next_attack_crit_bonus", 1.0)
	ks.call("_attack_enemy", victim_b)
	await process_frame
	await process_frame
	_check(bool(victim_b.get("is_dead")), "晕眩的敌人被暴击击杀")
	_check(is_zero_approx(float((neighbour.get("status") as ActorStatus).stun_time_left)) or float((neighbour.get("status") as ActorStatus).stun_time_left) > 1.5,
		"乘危阿尔法：附近晕眩敌人被刷新到约2秒或立即解除（实际 %.2f）"
		% float((neighbour.get("status") as ActorStatus).stun_time_left))

	# 15. 孤注：生命值 ≤1 时翻滚无敌与位移大幅增加
	_check(bool(gs.call("grant_effect", "ks_last_stand")), "授予孤注")
	ks.set("next_dodge_scale", 1.0)
	ks.set("dodge_time_left", 0.0)
	ks.set("dodge_charges", 3)
	ks.set("current_hp", 1.0)
	var dodged: bool = bool(ks.call("request_dodge", Vector2.RIGHT))
	_check(dodged, "低血时能翻滚")
	_check(float(ks.get("next_dodge_scale")) > 1.0 and float(ks.get("dodge_protection_left")) > 0.4,
		"孤注：位移 ×%.2f、无敌 %.2f 秒" % [float(ks.get("next_dodge_scale")), float(ks.get("dodge_protection_left"))])

	# 16. 挑衅：成功躲避后附近敌人优先攻击弑君者
	_check(bool(gs.call("grant_effect", "ks_provoke")), "授予挑衅")
	var taunted: Node = _spawn_dummy(ks.global_position + Vector2(60.0, 0.0), 50.0)
	taunted.set("_target_switch_left", 0.0)
	taunted.set("_combat_target", null)
	ks.call("_on_dodge_success")
	_check(taunted.get("_combat_target") == ks and float(taunted.get("_target_switch_left")) > 0.0,
		"挑衅：附近敌人被引向弑君者")

	# ================= 特效口径（用户 2026-10-06）：叉标记 / 0.5 秒残影 / 红色十字斩 =================
	var effects: Node = ks.get("_effects")
	_check(effects != null, "弑君者挂了刀光/残影特效层")

	# 17. 追猎标记：猎物身上有一个用月牙交叉摆成的「叉」，换目标会清掉旧的
	for stray2: Node in get_nodes_in_group(&"enemy"):
		stray2.queue_free()
	await process_frame
	var marked: Node = _spawn_dummy(ks.global_position + Vector2(10.0, 0.0), 50.0)
	ks.call("_mark_prey", marked)
	var mark: Node = marked.get_node_or_null("PreyMark")
	_check(mark != null, "追猎标记：猎物身上挂了 PreyMark")
	_check(mark.is_in_group(&"prey_mark"), "PreyMark 在 prey_mark 组里（可供视觉回归扫描）")
	_check(int(mark.get("z_index")) > 0, "PreyMark 画在敌人身体之上（z=%d）" % int(mark.get("z_index")))
	var other: Node = _spawn_dummy(ks.global_position + Vector2(30.0, 0.0), 50.0)
	ks.call("_mark_prey", other)
	await process_frame
	_check(marked.get_node_or_null("PreyMark") == null, "换猎物后旧标记被清掉")
	_check(other.get_node_or_null("PreyMark") != null, "新猎物带上标记")

	# 18. 瞬移残影：狼牙IV 连击瞬移时，原地留 0.5 秒残影
	for stray3: Node in get_nodes_in_group(&"enemy"):
		stray3.queue_free()
	await process_frame
	(effects.get("_trails") as Array).clear()
	var jump_victim: Node = _spawn_dummy(ks.global_position + Vector2(20.0, 0.0), 11.0)
	jump_victim.call("apply_defense_break", 3)
	var jump_target: Node = _spawn_dummy(ks.global_position + Vector2(90.0, 0.0), 50.0)
	## 残影记录的是身体精灵的世界坐标（可能与角色原点有脚底偏移），所以按精灵取原点
	var origin: Vector2 = (ks.get("body_sprite") as Node2D).global_position
	_forced_crit_attack(jump_victim)
	await process_frame
	_check(int(effects.call("afterimage_count")) > 0, "瞬移：原地留下残影")
	var trails: Array = effects.get("_trails") as Array
	if not trails.is_empty():
		_check(is_equal_approx(float((trails[0] as Dictionary).get("lifetime", 0.0)), 0.5),
			"瞬移残影寿命 0.5 秒（实际 %.2f）" % float((trails[0] as Dictionary).get("lifetime", 0.0)))
		_check(((trails[0] as Dictionary).get("position") as Vector2).distance_to(origin) < 1.0,
			"残影留在瞬移前的原点")
	## 0.5 秒后残影自己消失
	effects.call("_process", 0.6)
	_check(int(effects.call("afterimage_count")) == 0, "残影 0.5 秒后消失")

	# 19. 处决十字斩：红色、交叉、先后两次（复用强化态月牙）
	var cross_victim: Node = _spawn_dummy(ks.global_position + Vector2(16.0, 0.0), 50.0)
	cross_victim.call("apply_defense_break", 3)
	_forced_crit_attack(cross_victim)
	_check(float(effects.call("execution_elapsed")) >= 0.0, "处决时播放十字斩")
	_check(int(effects.call("execution_stroke_count")) == 1, "十字斩第一刀先出")
	effects.call("_process", 0.09)
	_check(int(effects.call("execution_stroke_count")) == 2, "第二刀随后交叉补上（先后两次）")
	_check((effects.call("execution_center") as Vector2).distance_to((cross_victim as Node2D).global_position) < 1.0,
		"十字斩画在目标身上，不留在角色原地")
	var palette: Dictionary = effects.call("execution_palette") as Dictionary
	_check((palette.get("core", Color.BLACK) as Color).is_equal_approx(Color(1.0, 0.22, 0.28)),
		"十字斩用强化态红色核心（%s）" % str(palette.get("core", Color.BLACK)))
	_check((palette.get("edge", Color.BLACK) as Color).is_equal_approx(Color(0.8, 0.04, 0.09)),
		"十字斩用强化态红色描边")
	effects.call("_process", 0.3)
	_check(float(effects.call("execution_elapsed")) < 0.0, "十字斩播放结束自动收尾")

	# ================= 防反：斩击抵消 / 反射 / 连锁 =================
	## 先清空场地：防反全部按"最近的敌人"判定，残留的假人会抢走目标
	for stray_e: Node in get_nodes_in_group(&"enemy"):
		stray_e.queue_free()
	for stray4: Node in get_nodes_in_group(&"enemy_bullet"):
		stray4.queue_free()
	await process_frame

	## 负对照：没有防反时，斩击窗口内的敌弹不会被抵消
	var plain_bullet: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("_attack_elapsed", 0.15)
	ks.call("_update_bullet_deflect")
	_check(is_instance_valid(plain_bullet) and not plain_bullet.is_queued_for_deletion(),
		"没有防反时斩击不会抵消敌弹")
	plain_bullet.queue_free()
	await process_frame

	## 防反I：抵消
	_check(bool(gs.call("grant_effect", "ks_counter_1")), "授予防反I")
	var cancelled: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("_attack_elapsed", 0.15)
	ks.call("_update_bullet_deflect")
	_check(cancelled.is_queued_for_deletion(), "防反I：斩击抵消敌方子弹")
	## 刀圈（扳机过载／状态强化）持续挥刀：没有普通斩击计时也全程可抵消
	var spin_bullet: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("attack_override", 1) ## AttackOverride.SPIN
	ks.set("_attack_elapsed", -1.0)
	ks.call("_update_bullet_deflect")
	_check(spin_bullet.is_queued_for_deletion(), "防反I：刀圈期间同样抵消敌方子弹")
	## 突刺（穿甲弹）从起刺开始计入反弹窗口
	var thrust_bullet: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("attack_override", 2) ## AttackOverride.THRUST
	ks.set("_attack_elapsed", 0.06)
	ks.call("_update_bullet_deflect")
	_check(thrust_bullet.is_queued_for_deletion(), "防反I：突刺起刺即可抵消敌方子弹")
	ks.set("attack_override", 0) ## AttackOverride.NORMAL
	ks.set("_attack_elapsed", -1.0)

	## 防反II：被抵消的子弹改为反射（反向、改打敌人）
	_check(bool(gs.call("grant_effect", "ks_counter_2")), "授予防反II")
	var reflected_bullet: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("_attack_elapsed", 0.15)
	ks.call("_update_bullet_deflect")
	_check(not reflected_bullet.is_queued_for_deletion() and bool(reflected_bullet.get("reflected")),
		"防反II：子弹没有被消掉，而是被反射")
	_check(int(reflected_bullet.get("collision_mask")) == 4, "反射弹改打敌人躯干（mask=4）")
	_check((reflected_bullet.get("direction") as Vector2).x > 0.0, "反射方向与原方向相反（现在朝右）")
	_check(float(reflected_bullet.get("reflect_damage")) > 0.0, "反射弹带着弑君者的攻击力")
	reflected_bullet.queue_free()
	await process_frame

	## 防反III：反射弹命中后，向最近的敌人再射一发
	_check(bool(gs.call("grant_effect", "ks_counter_3")), "授予防反III")
	var chain_first: Node = _spawn_dummy(ks.global_position + Vector2(120.0, 0.0), 50.0)
	var chain_second: Node = _spawn_dummy(ks.global_position + Vector2(-120.0, 0.0), 50.0)
	var incoming: Node = _spawn_bullet(ks.global_position + Vector2(18.0, 0.0), Vector2.LEFT)
	ks.set("_attack_elapsed", 0.15)
	ks.call("_update_bullet_deflect")
	## III 级会优先朝最近的敌人反射
	var aim: Vector2 = (incoming.get("direction") as Vector2)
	var toward_first: bool = ((chain_first as Node2D).global_position - (ks as Node2D).global_position).normalized().dot(aim) > 0.5
	_check(incoming.get("reflected") and toward_first, "防反III：反射优先指向最近的敌人")
	## 模拟这发反射弹命中第一个敌人 → 应该再生成一发飞向另一个敌人
	var bullets_before: int = get_nodes_in_group(&"enemy_bullet").size()
	ks.call("on_reflected_bullet_hit", (chain_first as Node2D).global_position, chain_first)
	await process_frame
	await process_frame
	var bullets_after: int = get_nodes_in_group(&"enemy_bullet").size()
	_check(bullets_after > bullets_before, "防反III：命中后连锁再发射（%d → %d 发）" % [bullets_before, bullets_after])
	incoming.queue_free()
	for extra: Node in get_nodes_in_group(&"enemy_bullet"):
		extra.queue_free()
	await process_frame

	## 防反III：周围没有其他敌人时，反射弹改成朝弑君者射回来
	for lone_clear: Node in get_nodes_in_group(&"enemy"):
		lone_clear.queue_free()
	for bullet_clear: Node in get_nodes_in_group(&"enemy_bullet"):
		bullet_clear.queue_free()
	await process_frame
	var lone: Node = _spawn_dummy(ks.global_position + Vector2(90.0, 0.0), 50.0)
	ks.call("on_reflected_bullet_hit", (lone as Node2D).global_position, lone)
	await process_frame
	await process_frame
	var returning: Node = null
	for node: Node in get_nodes_in_group(&"enemy_bullet"):
		returning = node
	_check(returning != null, "乒乓：没有其他敌人时生成一发回弹")
	if returning != null:
		_check(not bool(returning.get("reflected")) and int(returning.get("collision_mask")) == 2,
			"回弹重新成为敌方子弹（打弑君者，可以被再次反射）")
		_check(((ks as Node2D).global_position - (returning as Node2D).global_position).normalized().dot(
			returning.get("direction") as Vector2) > 0.5, "回弹方向指向弑君者")

	## 反射弹真的能打死敌人（掩码 + 伤害 + 归因一起验证）
	for leftover: Node in get_nodes_in_group(&"enemy_bullet"):
		leftover.queue_free()
	for leftover_enemy: Node in get_nodes_in_group(&"enemy"):
		leftover_enemy.queue_free()
	await process_frame
	var victim_target: Node = _spawn_dummy(ks.global_position + Vector2(30.0, 0.0), 50.0)
	var killer_bullet: Node = _spawn_bullet(ks.global_position + Vector2(12.0, 0.0), Vector2.RIGHT)
	ks.set("_attack_elapsed", 0.15)
	(killer_bullet as Node).set("speed", 120.0)
	ks.call("_update_bullet_deflect")
	_check(bool(killer_bullet.get("reflected")), "真实命中用例先确认子弹已成功反射")
	var hp_before: float = _hp(victim_target)
	for step: int in range(12):
		await physics_frame
		if _hp(victim_target) < hp_before:
			break
	_check(_hp(victim_target) < hp_before, "反射弹命中敌人并造成伤害（%.1f → %.1f）"
		% [hp_before, _hp(victim_target)])

	# ================= K04：防反只豁免真能防反的弹 =================
	## 审计事实：防反 I、起刀 elapsed=0.10、左 15px 纵偏 4px 的正式 BossBullet → AI 不交闪避，
	## 真实防反没删掉这发弹，弑君者 HP 4→3。判据必须与执行层同源（RangedBullet + 敌对飞行 + 真实刀距）。
	for strays: Node in get_nodes_in_group(&"enemy_bullet"):
		strays.queue_free()
	for stray_boss: Node in get_nodes_in_group(&"boss_bullet"):
		stray_boss.queue_free()
	for stray_t: Node in get_nodes_in_group(&"enemy"):
		stray_t.queue_free()
	await process_frame
	var ks_ai: Node = null
	for ai: Node in squad.get("_ais"):
		if ai.get("target_body") == ks:
			ks_ai = ai
	_check(ks_ai != null, "K04：找得到弑君者的托管实例")
	ks.call("reset_member")
	ks_ai.call("reset_brain")
	ks_ai.call("_prepare", 1.0 / 60.0)
	_check(float(ks.call("_ks_stat", "counter", "deflect_level")) >= 1.0, "K04 夹具前提：本局执有防反")
	var boss_bullet: Node2D = (load("res://scene/boss_bullet.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(boss_bullet)
	boss_bullet.set_physics_process(false)
	boss_bullet.set_process(false)
	boss_bullet.global_position = (ks as Node2D).global_position + Vector2(-15.0, 4.0)
	boss_bullet.set("direction", Vector2.RIGHT)
	boss_bullet.set("speed", 120.0)
	ks.set("_attack_elapsed", 0.10)
	ks.set("_attack_hit", true)
	await physics_frame
	_check(not bool(ks.call("can_deflect_projectile", boss_bullet)), "K04：Boss 弹不在可防反清单里")
	_check((ks_ai.call("_safe_dodge_direction", Vector2(0.0, -1.0)) as Vector2) != Vector2.ZERO,
		"K04 夹具前提：此处存在可用翻滚落点")
	_check(bool(ks_ai.call("_try_emergency_dodge")), "K04：不可防反的 Boss 弹照常交闪避（审计里因此掉血）")
	boss_bullet.queue_free()
	await process_frame
	await physics_frame
	## 同一几何换成真实 RangedBullet：防反吃得下 → 不交闪避，而且真的被吃掉。
	ks.call("reset_member")
	ks_ai.call("reset_brain")
	ks_ai.call("_prepare", 1.0 / 60.0)
	## 清掉前几段用例残留的实体弹：本段要验证的是"场上唯一的来弹可被防反时不交闪避"，
	## 残留的敌弹会额外产生危险，把断言变成"是否还有别的弹"的副作用测试。
	for stray_bullet: Node in get_nodes_in_group(&"enemy_bullet"):
		stray_bullet.queue_free()
	await process_frame
	await physics_frame
	var ranged: Node2D = _spawn_bullet((ks as Node2D).global_position + Vector2(-15.0, 4.0), Vector2.RIGHT)
	ranged.set_physics_process(false)
	ranged.set("speed", 120.0)
	ks.set("_attack_elapsed", 0.10)
	ks.set("_attack_hit", true)
	await physics_frame
	_check(bool(ks.call("can_deflect_projectile", ranged)), "K04：同条件 RangedBullet 在刀距与斩击窗口内可防反")
	_check(not bool(ks_ai.call("_try_emergency_dodge")),
		"K04：能防反的来弹不交闪避（保留原有收益）[lev=%.0f elapsed=%.2f charges=%d protec=%.2f cache=%d]" % [
			float(ks.call("_ks_stat", "counter", "deflect_level")), float(ks.get("_attack_elapsed")),
			int(ks.get("dodge_charges")), float(ks.get("dodge_protection_left")),
			(ks_ai.get("_projectile_cache") as Array).size()])
	ks.call("_update_bullet_deflect")
	_check(not is_instance_valid(ranged) or ranged.is_queued_for_deletion() or bool(ranged.get("reflected")),
		"K04：这一发确实被防反吃掉（抵消或反射）[valid=%s reflected=%s mask=%d reach=%.1f dist=%.1f in_group=%s]" % [
			str(is_instance_valid(ranged)),
			str(ranged.get("reflected")) if is_instance_valid(ranged) else "n/a",
			int(ranged.get("collision_mask")) if is_instance_valid(ranged) else -1,
			float(ks.call("get_attack_radius")),
			(ks as Node2D).global_position.distance_to((ranged as Node2D).global_position) if is_instance_valid(ranged) else -1.0,
			str(ranged.is_in_group(&"enemy_bullet")) if is_instance_valid(ranged) else "n/a"])
	if is_instance_valid(ranged) and not ranged.is_queued_for_deletion():
		ranged.queue_free()
	await process_frame

	gs.call("reset_run")
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("KS_EFFECTS_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
