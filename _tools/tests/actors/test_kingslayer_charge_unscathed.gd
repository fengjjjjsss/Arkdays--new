## ===== 弑君者无伤与蓄力：真实角色、成长表和敌人结算回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 隔离场地，不接触玩家存档。
var actor: Variant ## 真实弑君者，使用动态入口避免预编译角色链。
var gs: Node ## 本局成长容器。

## 等自动加载完成后开始。
func _initialize() -> void:
	_run.call_deferred()

## 覆盖式逐级授予，验证正式目录与成长容器接线。
func _grant(series: String, maximum: int) -> void:
	for level: int in range(int(gs.call("get_effect_level", "kingslayer", series)) + 1, maximum + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(level))), "授予 " + series + str(level))

## 重置临时战斗状态，避免上一组的刀动作与计时污染。
func _reset() -> void:
	gs.call("reset_run")
	actor.reset_member()
	actor.is_controlled = true
	actor.manual_attack_input = Vector2.ZERO
	actor.shield_cells = 0.0
	actor.shield_changed.emit(0.0)
	actor.current_hp = actor.get_max_health()
	actor.hp_changed.emit(actor.current_hp)
	actor._attack_cooldown = 0.0
	actor._attack_elapsed = -1.0

## 无接触伤害与随机掉落的真实敌人，保留正式伤害公式。
func _enemy(offset: Vector2) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = actor.position + offset
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = 0
	enemy.config.magic_resistance = 0.0
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	return enemy

## 强制不暴击，让实伤只由无伤攻击值及蓄力倍率决定。
func _hit(enemy: Variant) -> float:
	var before: float = enemy.current_hp
	actor.next_attack_crit_bonus = -10.0
	actor._attack_enemy(enemy)
	return before - float(enemy.current_hp)

## 检查阈值、独立持续时间、形态、消耗与生命周期。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	actor = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.role_id = "kingslayer"
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	for level: int in range(1, 4):
		_check(EffectCatalog.rarity("ks_unscathed", level) == [1, 2, 3][level - 1], "无伤稀有度 " + str(level))
	for level: int in range(1, 5):
		_check(EffectCatalog.rarity("ks_charge", level) == level, "蓄力稀有度 " + str(level))
	_reset()
	var base_damage: float = actor.get_attack_damage()
	_grant("ks_unscathed", 1)
	actor._update_unscathed(9.99)
	_check(is_zero_approx(actor.get_unscathed_multiplier()), "满血未满10秒不触发")
	actor._update_unscathed(0.01)
	_check(is_equal_approx(actor.get_unscathed_crit_bonus(), 0.1), "无伤I满血10秒暴击率+10%")
	_check(is_equal_approx(actor.get_attack_damage(), base_damage), "无伤I不额外增加攻击")
	_grant("ks_unscathed", 2)
	_check(is_equal_approx(actor.get_attack_damage(), base_damage + 1.0), "无伤II保留满血计时并增加1攻击")
	_grant("ks_unscathed", 3)
	actor.shield_cells = gs.call("get_max_shield_cells", "kingslayer")
	actor.shield_changed.emit(actor.shield_cells)
	actor._update_unscathed(9.99)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.0), "刚补满盾时不能借用已成熟的满血计时")
	actor._update_unscathed(0.01)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.5), "血盾各自全满10秒收益1.5倍")
	_check(is_equal_approx(actor.get_unscathed_crit_bonus(), 0.15), "双满暴击率+15%")
	_check(is_equal_approx(actor.get_attack_damage(), base_damage + 1.5), "双满攻击+1.5")
	var panel_values: Dictionary = root.get_node("CharacterPanel").call("_stat_values", "kingslayer")
	_check(str(panel_values.get("crit_chance")) == "20%", "角色面板显示基础5%与双满15%的实时暴击率")
	actor.current_hp -= 0.5
	actor.hp_changed.emit(actor.current_hp)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.0), "破满血立即撤销倍增但成熟满盾仍触发")
	actor.current_hp = actor.get_max_health()
	actor.hp_changed.emit(actor.current_hp)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.0), "同帧补血不能跳过新的10秒")
	actor._update_unscathed(10.0)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.5), "补血后重新维持10秒恢复双满")
	actor.shield_cells -= 0.5
	actor.shield_changed.emit(actor.shield_cells)
	_check(is_equal_approx(actor.get_unscathed_multiplier(), 1.0), "破满盾只撤销盾支路")
	actor.current_hp -= 0.5
	actor.hp_changed.emit(actor.current_hp)
	_check(is_zero_approx(actor.get_unscathed_multiplier()), "血盾均不满立即失效")
	actor.shield_cells = 0.0
	actor.shield_changed.emit(0.0)
	actor._update_unscathed(20.0)
	_check(is_zero_approx(actor.get_unscathed_multiplier()), "零护盾不算全满")
	_reset()
	_grant("ks_unscathed", 2)
	actor.current_hp -= 1.0
	actor.hp_changed.emit(actor.current_hp)
	actor.shield_cells = gs.call("get_max_shield_cells", "kingslayer")
	actor.shield_changed.emit(actor.shield_cells)
	actor._update_unscathed(10.0)
	_check(is_zero_approx(actor.get_unscathed_multiplier()), "无伤II不支持满盾替代")
	_reset()
	var target_a: Variant = _enemy(Vector2(24.0, 0.0))
	var target_b: Variant = _enemy(Vector2(28.0, 0.0))
	for level: int in range(1, 5):
		_reset()
		_grant("ks_charge", level)
		var interval: float = actor.get_normal_attack_interval()
		var speed: float = 1.5 if level >= 3 else 1.0
		var stacks: int = 1 if level == 1 else (3 if level == 4 else 2)
		var bonus: float = 0.22 if level == 1 else (0.5 if level == 4 else 0.3)
		actor._update_blade_charge(interval / speed * 0.99)
		actor._begin_attack(Vector2.RIGHT)
		_check(is_equal_approx(actor._attack_charge_multiplier, 1.0), "未满一层不产生伤害增幅 " + str(level))
		actor._attack_elapsed = -1.0
		actor._attack_cooldown = 0.0
		actor._update_blade_charge(interval / speed * 100.0)
		_check(is_equal_approx(actor.blade_charge_elapsed, float(stacks)), "蓄力不超过等级层数上限 " + str(level))
		actor._begin_attack(Vector2.RIGHT)
		var expected: float = base_damage * (1.0 + float(stacks) * bonus)
		_check(is_equal_approx(_hit(target_a), expected), "真实刀伤含全层增幅 " + str(level))
		_check(is_equal_approx(_hit(target_b), expected), "同一刀第二目标共享倍率 " + str(level))
		_check(is_zero_approx(actor.blade_charge_elapsed), "起手即消耗蓄力 " + str(level))
		actor._update_blade_charge(interval * 20.0)
		_check(is_zero_approx(actor.blade_charge_elapsed), "挥刀期间不积累蓄力 " + str(level))
		actor._attack_elapsed = -1.0
		actor._update_blade_charge(interval)
		_check(is_zero_approx(actor.blade_charge_elapsed), "普攻冷却期间不积累蓄力 " + str(level))
		actor._update_blade_charge(interval + interval / speed)
		_check(is_equal_approx(actor.blade_charge_elapsed, 1.0), "跨过冷却的帧仅用剩余时长蓄力 " + str(level))
		actor.blade_charge_elapsed = 0.0
		actor._attack_cooldown = 0.0
		actor._begin_attack(Vector2.RIGHT)
		_check(is_equal_approx(_hit(target_a), base_damage), "连续普通刀不沿用上刀倍率 " + str(level))
	_reset()
	_grant("ks_charge", 3)
	actor._update_blade_charge(actor.get_normal_attack_interval() / 1.5)
	_check(is_equal_approx(actor.blade_charge_elapsed, 1.0), "蓄力III速度加快50%")
	actor._begin_attack(Vector2.UP)
	_check(is_zero_approx(actor.blade_charge_elapsed), "空挥同样消耗蓄力")
	actor._attack_elapsed = -1.0
	actor._attack_cooldown = 0.0
	actor.attack_override = actor.AttackOverride.SPIN
	_check(is_equal_approx(actor.get_attack_interval(), actor.get_normal_attack_interval() / 1.35), "刀圈仍保留原加速且蓄力使用普通间隔")
	actor.attack_override = actor.AttackOverride.NORMAL
	actor.dodge_time_left = 1.0
	actor._update_blade_charge(10.0)
	_check(is_zero_approx(actor.blade_charge_elapsed), "翻滚中不蓄力")
	actor.dodge_time_left = 0.0
	actor.status.apply_stun(1.0)
	actor._update_blade_charge(10.0)
	_check(is_zero_approx(actor.blade_charge_elapsed), "晕眩中不蓄力")
	actor.status.clear()
	_grant("ks_unscathed", 3)
	actor._update_unscathed(10.0)
	actor._update_blade_charge(10.0)
	var saved: Dictionary = actor.capture_role_state()
	actor.force_down()
	_check(is_zero_approx(actor.blade_charge_elapsed) and is_zero_approx(actor.get_unscathed_multiplier()), "倒地清空蓄力与无伤收益")
	actor._update_unscathed(10.0)
	actor._update_blade_charge(10.0)
	_check(is_zero_approx(actor.blade_charge_elapsed) and is_zero_approx(actor.get_unscathed_multiplier()), "倒地期间不恢复收益")
	actor.revive(4.0)
	actor.restore_role_state(saved)
	_check(is_equal_approx(actor.blade_charge_elapsed, 2.0) and is_equal_approx(actor.get_unscathed_multiplier(), 1.0), "房间快照恢复成熟无伤与蓄力")
	actor.restore_role_state({})
	_check(is_zero_approx(actor.blade_charge_elapsed) and is_zero_approx(actor.get_unscathed_multiplier()), "旧快照缺省安全归零")
	_reset()
	_grant("ks_charge", 4)
	var hp_before_frames: float = target_a.current_hp
	var clean_continuous_attacks: bool = true
	Input.action_press("shoot_right")
	actor.set_physics_process(true)
	for frame: int in range(120):
		await physics_frame
		if actor._attack_charge_multiplier > 1.0 or actor.blade_charge_elapsed >= 1.0:
			clean_continuous_attacks = false
	actor.set_physics_process(false)
	Input.action_release("shoot_right")
	_check(clean_continuous_attacks and target_a.current_hp < hp_before_frames, "真实物理帧按住方向持续砍中且不会每刀免费蓄满")
	target_a.queue_free()
	target_b.queue_free()
	await process_frame
	_reset()
	_grant("ks_charge", 4)
	actor.is_controlled = false
	actor.ai_attack_dir = Vector2.ZERO
	actor.ai_attack_target = null
	actor.set_physics_process(true)
	for frame: int in range(120):
		await physics_frame
	actor.set_physics_process(false)
	_check(is_equal_approx(actor.blade_charge_elapsed, 3.0) and actor._attack_elapsed < 0.0, "托管且无目标时真实物理帧自动蓄满三层")
	print("KS_CHARGE_UNSCATHED_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures > 0 else 0)
