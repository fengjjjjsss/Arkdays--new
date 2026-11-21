## ===== 碎骨身法、奉还、连心与战斗头脑 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 隔离场地。
var gs: Node ## 正式成长数据。
var skull: Variant ## 真实碎骨。
var roll: float = 0.0 ## 固定闪避骰。

## 等待自动加载完成。
func _initialize() -> void:
	_run.call_deferred()

## 逐级使用正式授予入口。
func _grant(series: String, level: int) -> void:
	for step: int in range(int(gs.call("get_effect_level", "skull", series)) + 1, level + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(step))), "授予 " + series + str(step))

## 三人均用正式队伍脚本，避免把单人测试体当作队友。
func _actor(role: String) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skull" else "res://scene/actors/squad_actor.gd"))
	actor.role_id = role
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	actor.current_hp = 50.0
	actor.shield_cells = 0.0
	return actor

## 从独立注入骰读取固定概率边界。
func _next_roll() -> float:
	return roll

## 高生命真实敌人接收额外破防，不产生随机掉落。
func _enemy() -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.pickup_drop_chance = 0.0
	enemy.config.defense = 0.0
	enemy.current_hp = 1000.0
	enemy.max_hp = 1000
	enemy.position = Vector2(1000.0, 1000.0)
	return enemy

## 复原三人的血盾与倒地状态，隔离每次双向分担。
func _reset_share_party(w: Variant, ks: Variant) -> void:
	for member: Variant in [skull, w, ks]:
		member.current_hp = 50.0
		member.shield_cells = 0.0
		member.is_downed = false
		member.is_invincible = false
		member.invincible_time_left = 0.0
		member.dodge_protection_left = 0.0

## W与弑君者只分享给碎骨，且分担后的伤害不再回流。
func _test_reverse_share(w: Variant, ks: Variant) -> void:
	_reset_share_party(w, ks)
	var dodges: int = skull.camouflage_dodges
	w.take_damage(3.5, &"direct")
	_check(is_equal_approx(w.current_hp, 48.5) and is_equal_approx(skull.current_hp, 48.0), "W与碎骨分1.5/2，碎骨不重复扣防")
	_check(is_equal_approx(ks.current_hp, 50.0), "W受伤不让弑君者分担且不递归")
	_check(skull.camouflage_dodges == dodges, "分担份额不额外判定碎骨闪避")
	_reset_share_party(w, ks)
	ks.take_damage(3.0, &"spell")
	_check(is_equal_approx(ks.current_hp, 48.5) and is_equal_approx(skull.current_hp, 48.5) and is_equal_approx(w.current_hp, 50.0), "弑君者与碎骨平分，W不参与")
	_reset_share_party(w, ks)
	w.take_damage(2.0, &"spell")
	_check(is_equal_approx(w.current_hp, 48.0) and is_equal_approx(skull.current_hp, 50.0), "反向分担同样要求实际伤害严格大于2")
	_reset_share_party(w, ks)
	skull.is_downed = true
	w.take_damage(3.5, &"spell")
	_check(is_equal_approx(w.current_hp, 46.5) and is_equal_approx(skull.current_hp, 50.0) and is_equal_approx(ks.current_hp, 50.0), "碎骨倒地时W承担全部，不转给弑君者")
	_reset_share_party(w, ks)
	skull.current_hp = 0.0
	ks.take_damage(3.5, &"spell")
	_check(is_equal_approx(ks.current_hp, 46.5) and is_equal_approx(w.current_hp, 50.0), "碎骨零血时弑君者不向W分担")
	_reset_share_party(w, ks)
	w.is_downed = true
	ks.take_damage(3.5, &"spell")
	_check(is_equal_approx(ks.current_hp, 48.5) and is_equal_approx(skull.current_hp, 48.0), "另一队友倒地不影响弑君者与碎骨分担")
	_reset_share_party(w, ks)
	w.shield_cells = 2.0
	skull.shield_cells = 3.0
	w.take_damage(3.5, &"spell")
	_check(is_equal_approx(w.shield_cells, 0.5) and is_equal_approx(skull.shield_cells, 1.0), "双向分担各自先扣护盾")
	_check(is_equal_approx(w.current_hp, 50.0) and is_equal_approx(skull.current_hp, 50.0) and is_equal_approx(ks.current_hp, 50.0), "分担由护盾吸收后不凭空伤及第三人")
	_reset_share_party(w, ks)
	skull.current_hp = 1.0
	w.take_damage(3.5, &"spell")
	_check(skull.is_downed and is_zero_approx(skull.current_hp), "碎骨可因代受份额倒地")
	_check(is_equal_approx(w.current_hp, 48.5) and is_equal_approx(ks.current_hp, 50.0), "碎骨代受倒地不把同次伤害再次转发")
	_reset_share_party(w, ks)
	skull.remove_from_group(&"squad_member")
	w.take_damage(3.5, &"spell")
	_check(is_equal_approx(w.current_hp, 46.5) and is_equal_approx(skull.current_hp, 50.0), "碎骨离队时不分担")
	skull.add_to_group(&"squad_member")
	_reset_share_party(w, ks)
	var levels: Dictionary = (gs.get("role_effect_levels") as Dictionary).duplicate(true)
	(levels["skull"] as Dictionary).erase("sk_shared_heart")
	gs.set("role_effect_levels", levels)
	ks.take_damage(3.5, &"spell")
	_check(is_equal_approx(ks.current_hp, 46.5) and is_equal_approx(skull.current_hp, 50.0), "未持有连心时不发生反向分担")

## 覆盖真实闪避、储能、主动技能破防和伤害份额。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	skull = _actor("skull")
	skull.camouflage_roll_source = Callable(self, "_next_roll")
	var stand: Variant = (load("res://scene/world/tactical_platform.gd") as Script).new()
	stand.position = Vector2(100.0, 0.0)
	arena.add_child(stand)
	_grant("sk_footwork", 1)
	skull.position = Vector2(0.0, 0.0)
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "台体以外即使零骰也不闪避")
	skull.position = Vector2(64.0, 0.0)
	_check(skull._near_footwork_platform(), "1.5身位按台缘24px含边界")
	roll = 0.099
	_check(skull._evade_resolved_hit(1.0, &"direct"), "身法I 10%边界内成功")
	roll = 0.1
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "等于10%失败")
	_grant("sk_footwork", 2)
	roll = 0.149
	_check(skull._evade_resolved_hit(1.0, &"spell"), "身法II 15%")
	_grant("sk_footwork", 3)
	roll = 0.199
	_check(skull._evade_resolved_hit(1.0, &"explosion"), "身法III 20%")
	stand.destroyed = true
	roll = 0.0
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "已毁高台不提供身法")
	skull.is_elevated = true
	_check(skull._evade_resolved_hit(1.0, &"direct"), "台上直接满足身法")
	skull.is_elevated = false
	_grant("sk_battle_mind", 1)
	skull._grenade_cast_left = 0.2
	roll = 0.299
	_check(skull._evade_resolved_hit(1.0, &"direct"), "天降施放期间战斗头脑30%")
	roll = 0.3
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "战斗头脑边界失败")
	_grant("sk_battle_mind", 2)
	skull._grenade_cast_left = 0.0
	skull._attack_elapsed = 0.1
	roll = 0.499
	_check(skull._evade_resolved_hit(1.0, &"direct"), "地面主动斩击期间50%")
	skull._attack_elapsed = -1.0
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "技能结束不保留闪避")
	_grant("sk_camouflage", 2)
	skull.is_elevated = true
	skull._grenade_cast_left = 0.2
	roll = 0.6
	_check(skull._evade_resolved_hit(1.0, &"direct"), "迷彩＋身法＋头脑相加，0.6超过单项最高的50%仍闪避")
	skull._grenade_cast_left = 0.0
	roll = 0.65
	_check(skull._evade_resolved_hit(1.0, &"direct"), "迷彩50%＋身法20%＝70%，不含头脑也在单项最高之上")
	roll = 0.7
	_check(not skull._evade_resolved_hit(1.0, &"direct"), "70%边界失败，相加不等于必闪")
	skull._grenade_cast_left = 0.2
	roll = 0.99
	_check(skull._evade_resolved_hit(1.0, &"direct"), "50%＋20%＋50%封顶100%，接近1的骰也闪避")
	skull.is_elevated = false
	skull._grenade_cast_left = 0.0
	_grant("sk_repay", 1)
	_check(is_equal_approx(skull._grenade_recharge_interval(), 5.0), "奉还充能时间加0.5")
	skull.grenade_charges = 0
	skull._attack_elapsed = 0.1
	roll = 0.0
	_check(skull._evade_resolved_hit(1.0, &"direct") and skull.grenade_charges == 1, "成功闪避立即补1格")
	_check(skull._repay_charges == 0, "奉还I不附带破防token")
	_grant("sk_repay", 2)
	skull.grenade_charges = 0
	skull.is_invincible = false
	var dodges_before: int = skull.camouflage_dodges
	skull.take_damage(0.2, &"spell")
	_check(skull.grenade_charges == 0 and skull.camouflage_dodges == dodges_before, "不足半点法术实际归零，不触发闪避或奉还")
	skull.grenade_charges = 0
	skull._evade_resolved_hit(1.0, &"direct")
	_check(skull.grenade_charges == 1 and skull._repay_charges == 1, "奉还II只标记实际补入的技能")
	skull.grenade_charges = gs.call("get_skill_capacity", "skull")
	skull._evade_resolved_hit(1.0, &"direct")
	_check(skull._repay_charges == 1, "满储成功闪避不凭空增加token")
	skull.grenade_charges = 1
	skull._attack_elapsed = -1.0
	skull._attack_cooldown = 0.0
	_check(skull.request_ground_slash(), "正式主动斩击消耗奉还储能")
	_check(skull._repay_charges == 0 and skull._repay_slash_break == 1, "本次斩击快照额外破防")
	var enemy: Variant = _enemy()
	skull._attack_enemy(enemy)
	_check(enemy.defense_break_level() == 1, "奉还斩击无骨斩也施加1破防")
	var broken: Variant = _enemy()
	broken.add_defense_break(2)
	skull._attack_enemy(broken)
	_check(broken.defense_break_level() == 3, "已破防目标额外升级1次")
	skull._update_skull_melee(0.43)
	_check(skull._repay_slash_break == 0, "技能结束清除本次破防快照")
	skull._repay_charges = 1
	skull.grenade_charges = 1
	skull.is_elevated = true
	skull.grenade_aim = Vector2(1000.0, 1000.0)
	_check(skull.request_grenade(), "正式主动天降消费奉还储能")
	_check(skull._repay_charges == 0 and skull._repay_cast_break == 1, "天降施放快照token")
	skull._update_grenade_cast(0.2)
	var grenades: Array[Node] = get_nodes_in_group(&"skull_grenade")
	var grenade: Variant = grenades[grenades.size() - 1]
	_check(grenade.repay_break_bonus == 1, "真实天降发射弹体继承快照")
	grenade.set_physics_process(false)
	grenade._apply_explosion()
	skull._update_grenade_cast(0.3)
	skull.is_elevated = false
	_check(enemy.defense_break_level() == 2 and broken.defense_break_level() == 4, "奉还天降按发射快照升级每个命中目标")
	grenade.queue_free()
	var plain: Variant = skull._spawn_grenade(Vector2(1000.0, 1000.0), Vector2.ZERO, false)
	plain._apply_explosion()
	_check(enemy.defense_break_level() == 2, "普通射击榴弹不冒领奉还强化")
	plain.queue_free()
	skull._repay_charges = 1
	skull.grenade_charges = 1
	var stock: Dictionary = skull.capture_role_state()
	skull._repay_charges = 0
	skull.restore_role_state(stock)
	_check(skull._repay_charges == 1, "储能跨房时保留对应奉还标记")
	skull.restore_role_state({})
	_check(skull._repay_charges == 0, "旧快照缺省无奉还标记")
	_grant("sk_shared_heart", 1)
	_check(skull.shared_damage_parts(3.0, 3) == [1.0, 1.0, 1.0], "三人可整除平分")
	_check(skull.shared_damage_parts(2.5, 3) == [1.5, 0.5, 0.5], "三人余数由碎骨承担")
	_check(skull.shared_damage_parts(3.5, 2) == [2.0, 1.5], "双人以半点平分余数")
	var w: Variant = _actor("w")
	var ks: Variant = _actor("kingslayer")
	skull._attack_elapsed = -1.0
	skull._grenade_cast_left = 0.0
	skull.is_elevated = false
	skull.is_invincible = false
	skull.current_hp = 50.0
	roll = 1.0
	skull.take_damage(4.5)
	_check(is_equal_approx(skull.current_hp, 48.5) and is_equal_approx(w.current_hp, 49.0) and is_equal_approx(ks.current_hp, 49.0), "真实防御后3.5伤害分为1.5/1/1且队友不再扣防御")
	skull.is_invincible = false
	w.is_downed = true
	skull.take_damage(4.5)
	_check(is_equal_approx(skull.current_hp, 46.5) and is_equal_approx(ks.current_hp, 47.5), "倒地队员不参与且双人分2/1.5")
	skull.is_invincible = false
	var ks_hp: float = ks.current_hp
	skull.take_damage(3.0)
	_check(is_equal_approx(ks.current_hp, ks_hp), "实际伤害等于2不分担")
	skull.is_invincible = false
	ks.is_downed = true
	var hp: float = skull.current_hp
	skull.take_damage(4.0)
	_check(is_equal_approx(skull.current_hp, hp - 3.0), "独存时承担全部防御后伤害")
	_test_reverse_share(w, ks)
	await create_timer(1.0).timeout
	current_scene = null
	arena.queue_free()
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.15, true, false, true).timeout
	print("SKULL_DODGE_SHARE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
