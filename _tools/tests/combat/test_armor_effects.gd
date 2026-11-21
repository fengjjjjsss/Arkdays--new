## ===== 尖锋、行刑与穿心：真实伤害入口和防御转移回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node ## 独立本局状态，不加载玩家档案。
var arena: Node2D ## 静止测试场。
var actor: Variant ## 弑君者真实角色。
var skull: Variant ## 碎骨真实角色。

## 等待自动加载后执行。
func _initialize() -> void:
	_run.call_deferred()

## 逐级授予真实配置，检查前置与覆盖升级。
func _grant(series: String, maximum: int, role: String = "kingslayer") -> void:
	for level: int in range(int(gs.call("get_effect_level", role, series)) + 1, maximum + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(level))), "授予 " + series + str(level))

## 创建静止真实角色。
func _actor(role: String) -> Variant:
	var member: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	member.set_script(load("res://scene/actors/skull_actor.gd" if role == "skull" else "res://scene/actors/squad_actor.gd"))
	member.role_id = "skullshatterer" if role == "skull" else role
	arena.add_child(member)
	member.set_physics_process(false)
	member.collision_layer = 0
	return member

## 保留正式受伤入口，关闭敌人行动与随机拾取。
func _enemy(defense: float, resistance: float = 0.0, key: String = "enemy_basic") -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	enemy.position = Vector2(1000.0 + arena.get_child_count() * 50.0, 1000.0)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = defense
	enemy.config.magic_resistance = resistance
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	return enemy

## 直接注入已完成暴击倍率的原始刀伤，观察真实扣血。
func _hit(enemy: Variant, amount: float, crit: bool, execution: bool = false) -> float:
	var before: float = enemy.current_hp
	actor._deal_melee_damage(enemy, amount, crit, execution)
	return before - float(enemy.current_hp)

## 建立真实门战单位，复用兵种配置和阵营入口。
func _gate_actor(team: String) -> Variant:
	var enemy: Variant = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new()
	var data: Variant = (load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config("rhodes_melee").duplicate()
	data.defense = 2.0
	enemy.configure(data, team, null, Vector2.ZERO)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	return enemy

## 无界面真伤、物防和法抗路径，包含升级代价与房间生命周期。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = _actor("kingslayer")
	actor.set("execution_chain_hop_seconds", 0.0) ## 回归按同步结算断言，逐跳时序另有专测
	skull = _actor("skull")
	_check(EffectCatalog.rarity("ks_sharp_edge", 1) == 1 and EffectCatalog.rarity("ks_sharp_edge", 2) == 3, "尖锋稀有度1/3")
	_check(EffectCatalog.rarity("ks_execution", 1) == 3, "行刑稀有度3")
	_check(EffectCatalog.rarity("sk_heartpiercer", 1) == 2, "穿心稀有度2")
	_grant("ks_sharp_edge", 1)
	var enemy: Variant = _enemy(2.0)
	_check(is_equal_approx(_hit(enemy, 4.0, false), 2.0), "尖锋I非暴击照常扣防")
	_check(is_equal_approx(_hit(enemy, 4.0, true), 2.5), "尖锋I暴击忽略0.5防御")
	var receipt: int = enemy.damage_receipt_serial
	_check(is_zero_approx(_hit(enemy, 1.99, true)) and enemy.damage_receipt_serial == receipt, "尖锋I低于防御为零且不记命中")
	_check(is_equal_approx(_hit(enemy, 2.0, true), 0.5), "等于防御不归零")
	_check(is_equal_approx(_hit(enemy, 1.0, false), 0.5), "非暴击仍保留半点保底")
	_grant("ks_sharp_edge", 2)
	var defense_base: float = actor.get_defense()
	_check(is_zero_approx(_hit(enemy, 1.0, true)) and is_zero_approx(actor.stolen_defense_bonus), "尖锋II继承低伤归零且不能空偷")
	_check(is_equal_approx(_hit(enemy, 4.0, true), 2.0), "尖锋II替换穿甲，本击先按原防御扣血")
	_check(is_equal_approx(actor.stolen_defense_bonus, 0.5) and is_equal_approx(enemy.get_defense(), 1.5), "成功暴击转移0.5防御")
	_check(is_equal_approx(actor.get_defense(), defense_base + 0.5), "角色实际防御包含偷取")
	_hit(enemy, 4.0, true)
	_hit(enemy, 4.0, true)
	_check(is_equal_approx(actor.stolen_defense_bonus, 1.5) and is_equal_approx(enemy.get_defense(), 0.5), "多次暴击累计上限1.5")
	_hit(enemy, 4.0, true)
	_check(is_equal_approx(actor.stolen_defense_bonus, 1.5) and is_equal_approx(enemy.get_defense(), 0.5), "到上限不继续扣目标防御")
	var carried: Dictionary = actor.capture_role_state()
	actor.restore_role_state(carried)
	_check(is_zero_approx(actor.stolen_defense_bonus), "换房角色状态不携带偷取防御")
	var thin: Variant = _enemy(0.2)
	_hit(thin, 4.0, true)
	_check(is_equal_approx(actor.stolen_defense_bonus, 0.2) and is_zero_approx(thin.get_defense()), "低防目标只转移实际剩余量")
	actor.reset_member()
	_check(is_zero_approx(actor.stolen_defense_bonus), "测试重置清空本房间防御")
	var zero: Variant = _enemy(0.0)
	_hit(zero, 4.0, true)
	_check(is_zero_approx(actor.stolen_defense_bonus), "零防目标不凭空产出防御")
	var friendly: Variant = _gate_actor("friendly")
	_check(is_zero_approx(_hit(friendly, 4.0, true)) and is_zero_approx(actor.stolen_defense_bonus), "友方支援拒绝命中和偷取")
	var soldier: Variant = _gate_actor("enemy")
	_hit(soldier, 4.0, true)
	_check(is_equal_approx(soldier.get_defense(), 1.5), "门战兵种防御覆盖也受偷取")
	var hoshi: Variant = _enemy(2.5, 1.5, "enemy_hoshiguma")
	var before_immune: float = actor.stolen_defense_bonus
	_check(is_zero_approx(_hit(hoshi, 4.0, true)) and is_equal_approx(actor.stolen_defense_bonus, before_immune), "未激活Boss免疫时不偷防御")
	hoshi.thorns_left = 5.0
	_check(is_equal_approx(hoshi.steal_defense(0.5), 0.5) and is_equal_approx(hoshi.get_defense(), 3.0), "星熊荆棘加防后统一扣除偷取")
	hoshi.thorns_left = 0.0
	_check(is_equal_approx(hoshi.get_defense(), 2.0), "荆棘结束不会清除已偷防御")
	var old_skull: Variant = _enemy(0.0, 0.5, "enemy_skullshatterer")
	old_skull._boss_phase = 1
	_check(is_equal_approx(old_skull.get_defense(), 1.0), "碎骨Boss二阶段固定防御")
	old_skull.steal_defense(0.5)
	_check(is_equal_approx(old_skull.get_defense(), 0.5), "碎骨Boss阶段防御也受偷取")
	_grant("ks_wolf_fang", 3)
	_grant("ks_execution", 1)
	_grant("ks_blood_blade", 1)
	actor.form_buff_time_left = 10.0
	var armored: Variant = _enemy(50.0, 50.0)
	_check(is_equal_approx(_hit(armored, 2.0, true, true), 2.0), "行刑真伤优先于尖锋低伤归零与血刃转法术")
	_check(armored.last_damage_kind == &"true", "处决保留真实伤害类型")
	_check(is_zero_approx(_hit(armored, 2.0, true, false)), "普通暴击不受行刑真伤加成")
	var threshold_target: Variant = _enemy(50.0, 50.0)
	threshold_target.add_defense_break(4)
	var expected_execution: float = actor.get_attack_damage() * 4.0 * CombatRules.crit_damage("kingslayer", gs.call("get_crit_damage_bonus", "kingslayer"))
	actor._try_execution(threshold_target)
	_check(is_equal_approx(threshold_target.current_hp, 1000.0 - expected_execution), "真实狼牙III处决入口按层数结算真伤")
	_grant("ks_wolf_fang", 4)
	for node: Node in get_nodes_in_group(&"enemy"):
		node.free()
	var origin: Variant = _enemy(0.0)
	origin.is_dead = true
	var chained: Variant = _enemy(50.0, 50.0)
	actor._chain_execution(origin, 10.0)
	_check(is_equal_approx(chained.current_hp, 992.5), "连锁处决同样造成7.5真伤")
	_check(chained.last_damage_kind == &"true", "连锁处决继承行刑类型")
	gs.call("reset_run")
	actor.reset_member()
	_grant("sk_heartpiercer", 1, "skull")
	var resistant: Variant = _enemy(3.0, 5.0)
	resistant.take_spell_damage(4.0, skull)
	_check(is_equal_approx(resistant.current_hp, 1000.0), "未破防目标照常扣法抗")
	resistant.add_defense_break(1)
	resistant.take_spell_damage(4.0, skull)
	_check(is_equal_approx(resistant.current_hp, 996.0), "破防目标忽略全部法抗")
	resistant._take_damage(4.0, skull)
	_check(is_equal_approx(resistant.current_hp, 994.0), "穿心物理攻击仍扣剩余物防")
	resistant.take_spell_damage(4.0, actor)
	_check(is_equal_approx(resistant.current_hp, 994.0), "弑君者来源不共享碎骨穿心")
	gs.set("collectibles", {"C066": 1})
	gs.set("squad_controlled_role", "skull")
	_check(bool((load("res://scene/items/collectible_combat.gd") as Script).is_controlled_member(skull)), "弱点测试实际主控身份")
	resistant._take_damage(4.0, skull)
	_check(is_equal_approx(resistant.current_hp, 990.0), "穿心支持赤霄弱点采用零法抗结算")
	gs.set("collectibles", {})
	_grant("sk_burning_blade", 1, "skull")
	var actual_stab: Variant = _enemy(3.0, 50.0)
	actual_stab.add_defense_break(1)
	var stab_damage: float = skull.get_attack_damage()
	skull._attack_enemy(actual_stab)
	_check(is_equal_approx(actual_stab.current_hp, 1000.0 - stab_damage), "真实灼刃刺刀命中破防敌人忽略法抗")
	var grenade_target: Variant = _enemy(3.0, 50.0)
	grenade_target.add_defense_break(1)
	var grenade: Variant = (load("res://scene/effects/skull_grenade.gd") as Script).new()
	grenade.source = skull
	grenade.damage = 4.0
	grenade.damage_kind = &"spell"
	grenade.position = grenade_target.position
	arena.add_child(grenade)
	grenade.set_physics_process(false)
	grenade._apply_explosion()
	_check(is_equal_approx(grenade_target.current_hp, 996.0), "真实法术榴弹对破防目标忽略法抗")
	print("ARMOR_EFFECTS_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
	await create_timer(1.0).timeout
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures > 0 else 0)
