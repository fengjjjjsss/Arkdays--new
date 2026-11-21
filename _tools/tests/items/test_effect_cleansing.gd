## ===== 效果净化：保留正面、持久升级与真实执行点 =====
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node ## 使用真实本局状态，测试不触碰正式档案。
var arena: Node2D ## 角色、弹体与敌人的隔离宿主。
var w: Variant ## 动态加载W，避开autoload提前编译依赖。
var ks: Variant ## 弑君者实际动作和战斗入口。
var skull: Variant ## 碎骨实际动作和战斗入口。

## 等待自动加载完成后运行。
func _initialize() -> void:
	_run.call_deferred()

## 设置指定当前等级，精确验证纯数值/低级无副作用的资格边界。
func _own(role: String, series: String, level: int) -> void:
	gs.call("reset_run")
	gs.set("role_effect_levels", {role:{series:level}})

## 加载真实角色并停用自动战斗，避免计时干扰断言。
func _actor(role: String) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	if role != "w":
		actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skull" else "res://scene/actors/squad_actor.gd"))
		actor.role_id = role
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	return actor

## 真实敌人只用于确定性命中与挂猎物，不掉落资源。
func _enemy() -> Variant:
	var actor: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	actor.global_position = Vector2(600, 600)
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.config = actor.config.duplicate()
	actor.config.defense = 0
	actor.config.magic_resistance = 0.0
	actor.config.pickup_drop_chance = 0.0
	actor.current_hp = 100.0
	actor.max_hp = 100
	return actor

## 部署参数快照仍通过真实W放盒入口。
func _box(nested: bool = false) -> Variant:
	w._spawn_clown_box(arena, Vector2(600, 600), false, nested)
	return arena.get_child(arena.get_child_count() - 1)

## 遍历注册表核对当前资格，净化后所有非代价字段原值不变。
func _catalog_cases() -> void:
	for series: String in EffectCatalog.all_series_ids():
		var role: String = str(EffectCatalog.series_row(series).get("character", ""))
		for value: Variant in EffectCatalog.levels_of(series):
			var level: int = int(value)
			_own(role, series, level)
			var eligible: bool = EffectDrawbacks.has_drawback(series, level)
			_check(bool(gs.call("can_cleanse_effect", role, series)) == eligible, "当前等级资格 " + series + str(level))
			if not eligible:
				continue
			var original: Dictionary = EffectCatalog.stats_of(series, level)
			_check(bool(gs.call("cleanse_effect", role, series)), "首次净化成功 " + series + str(level))
			_check(int(gs.call("owned_effect_level", role, series)) == level, "净化保留等级 " + series)
			_check(not bool(gs.call("cleanse_effect", role, series)), "同系列不会重复净化 " + series)
			for key: Variant in original:
				var expected: float = EffectDrawbacks.neutral_stat(series, str(key), float(original[key]))
				_check(is_equal_approx(float(gs.call("effective_effect_stat", series, level, str(key))), expected), "数值保留/中和 " + series + str(key))
			var text: String = EffectCatalog.description_of(series, level)
			_check(not text.is_empty(), "净化不丢失正面说明 " + series)
			for part: String in EffectDrawbacks.REMOVED_TEXT.get(series, []):
				_check(not text.contains(part), "说明移除代价 " + series + part)
	_check(not EffectDrawbacks.has_drawback("w_attack", 3), "攻击系列不收取净化费")
	_check(not EffectDrawbacks.has_drawback("w_bounty", 3), "赏金III本就没有寿命代价")
	_check(not EffectDrawbacks.has_drawback("ks_counter", 2), "防反II不存在反弹自身代价")
	_check(not EffectDrawbacks.has_drawback("ks_wolf_fang", 1), "狼牙I没有自身破防代价")

## 成长和净化分别保存：旧检查点、继续游戏与后续升级不能复原负面。
func _persistence_cases() -> void:
	_own("w", "w_surprise", 2)
	gs.call("capture_room_checkpoint", 3.0, 0.0)
	_check(bool(gs.call("cleanse_effect", "w", "w_surprise")), "净化惊喜II")
	gs.call("restore_room_checkpoint")
	_check(bool(gs.call("effect_drawbacks_removed", "w_surprise")), "重试保留净化")
	_check(bool(gs.call("grant_effect", "w_surprise_3")), "净化后仍可正常升级")
	_check(is_zero_approx(float(gs.call("get_role_series_stat", "w", "surprise", "blast_center_stealth_seconds"))), "新等级追加的代价同样取消")
	_check(float(gs.call("get_role_series_stat", "w", "surprise", "blast_break_levels")) == 1.0, "新等级正面破防保留")
	var saved: Dictionary = gs.call("export_run_state")
	gs.call("reset_run")
	_check(not bool(gs.call("effect_drawbacks_removed", "w_surprise")), "新局清空净化")
	_check(bool(gs.call("import_run_state", saved)), "中断数据可恢复")
	_check(bool(gs.call("effect_drawbacks_removed", "w_surprise")), "继续游戏保留净化")

## 数值和等级混用的老执行点必须全部尊重净化，不能只改UI。
func _runtime_cases() -> void:
	_own("w", "w_surprise", 4)
	var base: float = w._bomb_recharge_duration()
	_check(bool(gs.call("cleanse_effect", "w", "w_surprise")), "惊喜完整净化")
	_check(is_equal_approx(w._bomb_recharge_duration(), base - 1.0), "惊喜充能代价真实取消")
	var box: Variant = _box()
	_check(not bool(box.center_stealth) and int(box.hits) == 3, "惊喜禁隐匿但保留三段爆炸")
	box.free()
	_own("w", "w_arts_infusion", 2)
	box = _box()
	var fuse: float = box.fuse
	box.free()
	_check(bool(gs.call("cleanse_effect", "w", "w_arts_infusion")), "灌注净化")
	box = _box()
	_check(is_equal_approx(box.fuse, fuse - 1.0) and int(box.arts_level) == 2, "灌注不延迟引爆仍保留法术等级")
	box.free()
	_own("w", "w_nested_box", 2)
	_check(bool(gs.call("cleanse_effect", "w", "w_nested_box")), "套娃净化")
	box = _box(true)
	_check(is_equal_approx(box.fuse, 3.0), "套娃子盒不额外延时")
	box.free()
	_own("w", "w_decoy", 2)
	_check(bool(gs.call("cleanse_effect", "w", "w_decoy")), "诱饵净化")
	box = _box()
	var box_hp: float = box.current_hp
	box.take_damage(50.0)
	_check(is_equal_approx(box.current_hp, box_hp) and not box.is_queued_for_deletion(), "诱饵不再被敌人拆除")
	box.free()
	_own("kingslayer", "ks_hunt", 1)
	var enemy: Variant = _enemy()
	ks._mark_prey(enemy)
	_check(bool(enemy._prey_enraged), "未净化猎物确实狂暴")
	ks._clear_prey()
	_check(bool(gs.call("cleanse_effect", "kingslayer", "ks_hunt")), "追猎净化")
	ks._mark_prey(enemy)
	_check(not bool(enemy._prey_enraged) and ks.is_prey(enemy), "净化仍标记猎物但不狂暴")
	ks._clear_prey()
	enemy.free()
	_own("kingslayer", "ks_sharp_edge", 2)
	_check(bool(gs.call("cleanse_effect", "kingslayer", "ks_sharp_edge")), "尖锋净化")
	enemy = _enemy()
	enemy.config.defense = 3
	ks.stolen_defense_bonus = 0.0
	var hp: float = enemy.current_hp
	ks._deal_melee_damage(enemy, 1.0, true)
	_check(enemy.current_hp < hp, "尖锋低伤不再直接归零")
	_check(ks.stolen_defense_bonus > 0.0, "尖锋净化仍偷取防御")
	enemy.free()
	_own("kingslayer", "ks_last_stand", 2)
	ks.current_hp = 0.0
	ks.is_downed = false
	ks.last_stand_left = 4.0
	_check(is_zero_approx(ks.receive_healing(1.0)), "普通孤注禁止治疗")
	_check(bool(gs.call("cleanse_effect", "kingslayer", "ks_last_stand")), "孤注净化")
	_check(ks.receive_healing(1.0) > 0.0 and ks.current_hp > 0.0, "净化孤注允许治疗")
	_check(is_zero_approx(ks.last_stand_left), "成功恢复后取消强制倒地倒计时")
	_own("skull", "sk_bayonet", 3)
	skull._attack_elapsed = 0.1
	_check(bool(skull._gun_locked()), "未净化刺阵锁枪")
	_check(bool(gs.call("cleanse_effect", "skull", "sk_bayonet")), "刺阵净化")
	_check(not bool(skull._gun_locked()) and float(gs.call("get_role_series_stat", "skull", "bayonet", "stab_damage_bonus")) == 1.0, "刺阵解锁枪击但保留刺刀伤害")
	skull._attack_elapsed = -1.0
	_own("w", "w_sneak_shot", 1)
	w.status.clear()
	var plain_interval: float = w._get_effective_fire_interval()
	w.apply_stealth(5.0)
	_check(w.is_stealthed(), "奇袭进入隐匿")
	_check(is_equal_approx(w._get_effective_fire_interval(), plain_interval / 0.85), "奇袭隐匿时攻速降到85%")
	w.status.clear()
	_check(is_equal_approx(w._get_effective_fire_interval(), plain_interval), "解除隐匿后奇袭不再降攻速")
	_check(bool(gs.call("cleanse_effect", "w", "w_sneak_shot")), "奇袭净化")
	w.apply_stealth(5.0)
	_check(is_equal_approx(w._get_effective_fire_interval(), plain_interval), "净化奇袭后隐匿也不降攻速")
	w.status.clear()

## 友伤、控制和装备损坏分别验证，避免只在参数层看似取消。
func _behavior_cases() -> void:
	_own("w", "w_surprise", 4)
	var box: Variant = _box()
	_check(not bool(w._fire_bullets(Vector2.RIGHT)), "惊喜IV未净化时盒子锁枪")
	_check(bool(gs.call("cleanse_effect", "w", "w_surprise")), "惊喜IV净化")
	_check(bool(w._fire_bullets(Vector2.RIGHT)), "惊喜IV净化后盒子存在仍可开枪")
	box.free()
	_own("w", "w_support_alpha", 1)
	w.global_position = Vector2.ZERO
	ks.global_position = Vector2.ZERO
	ks.current_hp = 3.0
	ks.status.clear()
	w.on_clown_box_detonated(0, Vector2.ZERO, 96.0)
	_check(ks.status.is_stunned(), "支援阿尔法未净化时晕眩中心队友")
	ks.status.clear()
	_check(bool(gs.call("cleanse_effect", "w", "w_support_alpha")), "支援净化")
	w.on_clown_box_detonated(0, Vector2.ZERO, 96.0)
	_check(not ks.status.is_stunned() and ks.status.is_stealthed(), "支援净化后保留队友隐匿且无晕眩")
	ks.status.clear()
	_own("w", "w_substitute", 2)
	_check(bool(gs.call("cleanse_effect", "w", "w_substitute")), "替身II净化")
	box = _box()
	var life: float = box.current_hp
	var boxes: Script = load("res://scene/combat/w_box_effects.gd") as Script
	_check(is_zero_approx(float(boxes.call("redirect", w, 100.0))), "净化替身仍抵挡致命伤")
	_check(not box.is_queued_for_deletion() and is_equal_approx(box.current_hp, life), "净化替身不再强制损坏盒子")
	box.free()
	_own("w", "w_magnetic_bomb", 1)
	_check(bool(gs.call("cleanse_effect", "w", "w_magnetic_bomb")), "磁吸炸弹净化")
	box = _box()
	var target: Variant = _enemy()
	box._attachment = weakref(target)
	_check(boxes.call("nearest_box", w, false) == box, "净化磁吸的吸附盒子可用于换形")
	target.free()
	_check(bool(box._sync_attachment()) and not box.is_queued_for_deletion(), "净化磁吸不因宿主提前死亡消失")
	box.free()
	_own("w", "w_thermobaric", 1)
	box = _box()
	w.global_position = box.global_position
	box._detonate()
	_check(w.get_node_or_null("OperatorAfflictions") != null, "未净化温压确实浮空我方")
	var affliction: Node = w.get_node_or_null("OperatorAfflictions")
	if affliction != null:
		affliction.free()
	box.free()
	_check(bool(gs.call("cleanse_effect", "w", "w_thermobaric")), "温压净化")
	box = _box()
	w.global_position = box.global_position
	box._detonate()
	_check(w.get_node_or_null("OperatorAfflictions") == null, "净化温压不会浮空我方")
	box.free()
	_own("skull", "sk_supply", 1)
	skull.global_position = Vector2(900, 900)
	skull.is_elevated = false
	skull.current_hp = 3.0
	skull.shield_cells = 0.0
	skull.is_invincible = false
	skull.dev_invincible = false
	var dud: Variant = (load("res://scene/effects/skull_dud.gd") as Script).new()
	dud.source = skull
	arena.add_child(dud)
	dud.global_position = skull.global_position
	dud.detonate()
	_check(skull.current_hp < 3.0, "未净化军需确实有友伤")
	skull.current_hp = 3.0
	_check(bool(gs.call("cleanse_effect", "skull", "sk_supply")), "军需净化")
	dud = (load("res://scene/effects/skull_dud.gd") as Script).new()
	dud.source = skull
	arena.add_child(dud)
	dud.global_position = skull.global_position
	dud.detonate()
	_check(is_equal_approx(skull.current_hp, 3.0), "净化军需未爆弹免友伤")

## 清理角色与音频，再给出显式完成摘要。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	_catalog_cases()
	_persistence_cases()
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	w = _actor("w")
	ks = _actor("kingslayer")
	skull = _actor("skull")
	_runtime_cases()
	_behavior_cases()
	await create_timer(1.0).timeout
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	print("EFFECT_CLEANSING_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
