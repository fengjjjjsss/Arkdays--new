## ===== 弑君者效果修改：真实角色与敌人方法的确定性回归 =====
extends "res://_tools/tests/support/test_harness.gd"

var arena: Node2D ## 隔离房间，保持真实节点和资源。
var actor: Variant ## 弑君者。
var gs: Node ## 实际成长容器。

## 自动加载完成后开始测试。
func _initialize() -> void:
	_run.call_deferred()

## 输出实际失败而不吞掉断言。
## 生成真实敌人；只关闭自主移动、接触伤害和死亡时的随机掉落。
func _enemy(position: Vector2, hp: float, defense: float = 0.0, resistance: float = 0.0) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	enemy.position = position
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.defense = int(defense)
	enemy.config.magic_resistance = resistance
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = hp
	enemy.max_hp = int(ceil(hp))
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	return enemy

## 按系列依次授予，保证生成数据与成长容器真实对接。
func _grant(series: String, maximum: int) -> void:
	for level: int in range(int(gs.call("get_effect_level", "kingslayer", series)) + 1, maximum + 1):
		_check(bool(gs.call("grant_effect", series + "_" + str(level))), "授予 " + series + str(level))

## 不依赖随机暴击命中概率，仅使真实攻击路径确定性暴击。
func _crit(enemy: Variant) -> void:
	actor.next_attack_crit_bonus = 2.0
	actor._attack_enemy(enemy)

## 清理测试敌人，避免最近目标选择被旧假人干扰。
func _clear_enemies() -> void:
	actor._clear_prey()
	for node: Node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	await process_frame

## 只关自主移动与接触判定的真实自爆虫（爆炸伤害、半径走正式配置）。
func _bomber(position: Vector2) -> Variant:
	var enemy: Variant = (load(EnemyPaths.scene_path("enemy_bomber")) as PackedScene).instantiate()
	enemy.position = position
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.config = enemy.config.duplicate()
	enemy.config.pickup_drop_chance = 0.0
	enemy.current_hp = 1.0
	enemy.max_hp = 1
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	return enemy

## 顺序验证风险状态、伤害公式、护盾寿命和倒地救援合同。
func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	arena = Node2D.new()
	root.add_child(arena)
	current_scene = arena
	var actor_instance: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor_instance.set_script(load("res://scene/actors/squad_actor.gd"))
	actor = actor_instance
	actor.role_id = "kingslayer"
	arena.add_child(actor)
	actor.set_physics_process(false)
	actor.set("execution_chain_hop_seconds", 0.0) ## 回归按同步结算断言，逐跳时序另有专测
	actor.collision_layer = 0
	var edge_target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	var body_reach: float = actor._melee_body_reach(edge_target)
	var blade_radius: float = actor.get_attack_radius()
	actor._attack_dir = Vector2.RIGHT
	_check(body_reach > 0.0, "弑君者挥刀计入敌人身体半径")
	_check(actor._attack_contains(Vector2.RIGHT * (blade_radius + body_reach - 0.1), body_reach), "普通刀扇身体擦到外缘命中")
	_check(not actor._attack_contains(Vector2.RIGHT * (blade_radius + body_reach + 0.1), body_reach), "普通刀扇身体超出外缘不命中")
	_check(actor._attack_contains(Vector2.LEFT * (body_reach - 0.1), body_reach), "普通刀扇贴身背向身体相交仍命中")
	actor.attack_override = actor.AttackOverride.SPIN
	_check(actor._attack_contains(Vector2.LEFT * (blade_radius + body_reach - 0.1), body_reach), "刀圈背向身体擦边命中")
	_check(not actor._attack_contains(Vector2.LEFT * (blade_radius + body_reach + 0.1), body_reach), "刀圈身体超出余量不命中")
	actor.attack_override = actor.AttackOverride.NORMAL
	await _clear_enemies()
	_grant("ks_defense", 3)
	_grant("ks_wolf_fang", 2)
	var target: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	_crit(target)
	_check(actor.status.break_level == 1 and target.defense_break_level() == 1, "狼牙II暴击使自己和目标同时破防")
	_check(is_equal_approx(actor.get_defense(), 0.5), "自身破防实际扣除物防")
	target.current_hp = 0.5
	_crit(target)
	await process_frame
	_check(not actor.status.has_break(), "击杀破防敌人清除自身破防")
	await _clear_enemies()
	_grant("ks_wolf_fang", 4)
	var origin: Variant = _enemy(Vector2(80.0, 0.0), 11.0)
	origin.apply_defense_break(3)
	var hop1: Variant = _enemy(Vector2(100.0, 0.0), 1.0, 1.0)
	var hop2: Variant = _enemy(Vector2(120.0, 0.0), 50.0, 1.0)
	var raw: float = actor.get_attack_damage() * 4.0 * CombatRules.crit_damage("kingslayer")
	_crit(origin)
	_check(origin.is_dead and hop1.is_dead, "初次处决及第一跳击杀")
	_check(is_equal_approx(50.0 - hop2.current_hp, raw * 0.75 * 0.75 - 1.0), "第二跳原始伤害连续乘75%并独立扣自身目标防御")
	_check(bool(origin.get_meta(&"killed_by_crit", false)) and bool(hop1.get_meta(&"killed_by_crit", false)), "每跳处决都算暴击击杀")
	_check(actor.execution_crit_penalty_left > 0.0, "处决后普通暴击率短暂降低")
	_check(actor.global_position == hop2.global_position, "连跳停在第一个未死亡目标")
	await process_frame
	await _clear_enemies()

	_grant("ks_exploit_beta", 1)
	actor.status.clear_break()
	var execution_survivor: Variant = _enemy(Vector2(100.0, 0.0), 100.0)
	execution_survivor.apply_defense_break(3)
	_crit(execution_survivor)
	_check(not execution_survivor.is_dead and execution_survivor.defense_break_level() == 0, "存活目标被处决后破防清零，暴击追加的1级一并烧掉")
	_check(actor.status.break_level == 2, "普通暴击与处决各给自己1级破防，普通暴击不重复加层")
	_check(execution_survivor.is_stunned() and is_equal_approx(execution_survivor.status.stun_time_left, 0.5), "未击杀处决触发乘危贝塔晕眩")
	await _clear_enemies()
	actor.status.clear_break()
	var chain_origin: Variant = _enemy(Vector2(80.0, 0.0), 1.0)
	chain_origin.is_dead = true
	var chain_survivor: Variant = _enemy(Vector2(100.0, 0.0), 100.0)
	chain_survivor.apply_defense_break(1)
	actor._chain_execution(chain_origin, 8.0)
	var chain_hop: float = 8.0 * 0.75 + actor.get_attack_damage() * 1.0 * CombatRules.crit_damage("kingslayer", gs.call("get_crit_damage_bonus", "kingslayer"))
	_check(is_equal_approx(chain_survivor.current_hp, 100.0 - chain_hop), "连锁处决承接75%原始伤害，并加上新目标那1层破防的处决伤害")
	_check(actor.status.break_level == 1, "最后一跳存活时自身仍按暴击加1层破防")
	_check(chain_survivor.defense_break_level() == 0, "连锁处决同样烧掉目标全部破防")
	_check(chain_survivor.is_stunned() and is_equal_approx(chain_survivor.status.stun_time_left, 0.5), "最后一跳存活时仍触发乘危贝塔")
	await _clear_enemies()
	## 衰减基数只认首跳：上一跳新增的破防伤害不滚进下一跳。
	actor.status.clear_break()
	var hop_root: Variant = _enemy(Vector2(0.0, 0.0), 1.0)
	hop_root.is_dead = true
	var hop_first: Variant = _enemy(Vector2(40.0, 0.0), 1.0)
	hop_first.apply_defense_break(2)
	var hop_second: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	actor._chain_execution(hop_root, 8.0)
	_check(hop_first.is_dead and not hop_second.is_dead, "多跳：第一跳击杀、第二跳存活")
	_check(is_equal_approx(100.0 - hop_second.current_hp, 8.0 * 0.75 * 0.75), "第二跳只承接首跳伤害的75%×75%，不含上一跳新增的破防伤害")
	await _clear_enemies()
	## 逐跳时序：每跳之间留间隔；等待期间倒地即中断，剩余跳数不再结算。
	actor.status.clear_break()
	actor.set("execution_chain_hop_seconds", 0.08)
	var slow_root: Variant = _enemy(Vector2(0.0, 0.0), 1.0)
	slow_root.is_dead = true
	var slow_first: Variant = _enemy(Vector2(40.0, 0.0), 1.0)
	var slow_second: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	actor._chain_execution(slow_root, 8.0)
	_check(not slow_first.is_dead and is_equal_approx(float(slow_second.current_hp), 100.0), "逐跳：调用当帧还没有落地任何跳")
	await create_timer(0.12, true, false, true).timeout
	_check(slow_first.is_dead and is_equal_approx(float(slow_second.current_hp), 100.0), "逐跳：0.12秒时只结算了第一跳")
	await create_timer(0.12, true, false, true).timeout
	_check(float(slow_second.current_hp) < 100.0, "逐跳：再过一拍才结算第二跳")
	await _clear_enemies()
	actor.set("execution_chain_hop_seconds", 0.2)
	var cut_root: Variant = _enemy(Vector2(0.0, 0.0), 1.0)
	cut_root.is_dead = true
	var cut_first: Variant = _enemy(Vector2(40.0, 0.0), 1.0)
	var cut_second: Variant = _enemy(Vector2(80.0, 0.0), 100.0)
	actor._chain_execution(cut_root, 8.0)
	actor.is_downed = true
	await create_timer(0.35, true, false, true).timeout
	_check(not cut_first.is_dead and is_equal_approx(float(cut_second.current_hp), 100.0), "逐跳期间倒地即中断，后续跳数不再结算")
	actor.is_downed = false
	actor.set("execution_chain_hop_seconds", 0.0)
	await _clear_enemies()
	gs.call("reset_run")
	actor.reset_member()
	_grant("ks_blood_blade", 1)
	actor.attack_override = 1
	actor.attack_override_left = 2.0
	actor.sprint_time_left = 2.0
	_check(is_equal_approx(actor.get_dodge_recharge_duration(), 1.5), "两种强化重叠时充能惩罚只增加一次0.5秒")
	actor.sprint_time_left = 0.0
	_check(is_equal_approx(actor.get_dodge_recharge_duration(), 2.5), "扳机过载独立触发血刃充能惩罚")
	var armored: Variant = _enemy(Vector2(100.0, 0.0), 100.0, 50.0, 1.0)
	CombatRules.set_crit_disabled(true)
	actor._attack_enemy(armored)
	_check(is_equal_approx(armored.current_hp, 99.0), "血刃I强化近战法伤无视物防但扣法抗")
	CombatRules.set_crit_disabled(false)
	_grant("ks_blood_blade", 2)
	_crit(armored)
	_check(is_equal_approx(armored.current_hp, 99.0 - 2.0 * 1.15), "血刃II暴击无视1点法抗")
	var shared_rapid: PickupConfig = (load("res://resources/pickups/pickup_rapid.tres") as PickupConfig).duplicate() as PickupConfig
	shared_rapid.set_meta(&"wide_shared", true)
	actor.apply_pickup(shared_rapid)
	_check(is_equal_approx(actor.attack_override_left, 2.5) and is_equal_approx(shared_rapid.duration, 5.0), "广域共享特化刀圈持续2.5秒，原5秒不变")
	actor.attack_override_left = 0.0
	actor.attack_override = 0
	CombatRules.set_crit_disabled(true)
	var before: float = armored.current_hp
	actor._attack_enemy(armored)
	_check(is_equal_approx(before - armored.current_hp, 0.5), "强化结束恢复物理攻击")
	actor._update_kingslayer_overhaul(1.0)
	_check(not actor.status.is_stunned(), "血刃强化结束没有旧原稿晕眩惩罚")
	CombatRules.set_crit_disabled(false)
	await _clear_enemies()
	_grant("ks_hunt", 3)
	var hunted: Variant = _enemy(Vector2(100.0, 0.0), 10.0)
	var successor: Variant = _enemy(Vector2(120.0, 0.0), 20.0)
	actor._on_roll_through(hunted)
	_check(actor.is_prey(hunted), "追猎I翻滚标记当前猎物")
	_check(hunted.get("_prey_enraged") == true, "猎物进入狂暴")
	actor.apply_stealth(2.0)
	actor._on_roll_through(hunted)
	_check(is_equal_approx(float(hunted.get("_prey_suppressed")), 2.0), "追猎II穿过当前猎物停止狂暴2秒")
	_check(is_equal_approx(actor.status.stealth_time_left, 3.0), "追猎III隐匿穿当前猎物续1秒")
	actor.dodge_charges = 0
	actor._attack_enemy(hunted)
	hunted._take_damage(100.0, actor)
	await process_frame
	_check(actor.dodge_charges == 1, "击杀猎物补回翻滚储存")
	_check(actor.is_prey(successor) and successor.get("_prey_enraged") == true, "追猎II击杀转移最近新猎物并狂暴")
	_check(actor.status.is_stealthed(), "追猎III击杀获得隐匿")
	actor._clear_prey()
	_check(successor.get("_prey_enraged") == false, "清除标记同时取消旧猎物狂暴")
	await _clear_enemies()
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_grant("ks_exploit_alpha", 1)
	gs.set("crisis_level", CrisisLevel.default_level())
	CombatRules.set_seed(99)
	var neighbour: Variant = _enemy(Vector2(100.0, 0.0), 100.0)
	var observed_refresh: bool = false
	var observed_end: bool = false
	for iteration: int in range(16):
		neighbour.status.stun_time_left = 0.0
		neighbour.apply_stun(2.0)
		neighbour.status.update(1.2)
		var stunned_victim: Variant = _enemy(Vector2(110.0, 0.0), 0.5)
		stunned_victim.apply_stun(2.0)
		_crit(stunned_victim)
		await process_frame
		observed_refresh = observed_refresh or is_equal_approx(neighbour.status.stun_time_left, 2.0)
		observed_end = observed_end or is_zero_approx(neighbour.status.stun_time_left)
		_check(is_equal_approx(neighbour.status.stun_time_left, 2.0) or is_zero_approx(neighbour.status.stun_time_left), "乘危阿尔法每次只能刷新或立即结束晕眩")
	_check(observed_refresh and observed_end, "固定随机种子真实击杀覆盖刷新与解除两个分支")
	await _clear_enemies()
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_grant("ks_blood_shield", 1)
	gs.set("crisis_level", CrisisLevel.default_level())
	actor.shield_cells = 1.0
	actor._grant_temporary_blood_shield(1.0, 5.0)
	_check(is_equal_approx(actor.shield_cells, 2.0), "血盾获得实际临时1盾")
	actor._absorb_damage_with_shields(0.5)
	actor._update_kingslayer_overhaul(5.0)
	_check(is_equal_approx(actor.shield_cells, 1.0), "消耗半点临时盾后到期只扣剩余半点，保留常驻盾")
	actor._grant_temporary_blood_shield(1.0, 5.0)
	actor._update_kingslayer_overhaul(2.5)
	var members: Array[Node2D] = [actor as Node2D]
	gs.call("save_squad", members, "kingslayer")
	gs.call("restore_squad_member", actor)
	_check(is_equal_approx(actor.temporary_blood_shield, 1.0) and is_equal_approx(actor.temporary_blood_shield_left, 2.5), "真实跨房恢复保持临时血盾数量与剩余时长")
	actor._update_kingslayer_overhaul(2.5)
	_check(is_equal_approx(actor.shield_cells, 1.0), "跨房血盾按剩余时长到期，不会转为常驻护盾")
	_grant("ks_last_stand", 2)
	actor.shield_cells = 0.0
	actor.current_hp = 0.5
	actor.is_invincible = false
	actor.dodge_protection_left = 0.0
	actor.take_damage(10.0)
	_check(actor.current_hp == 0.0 and not actor.is_downed and actor.is_last_stand_active(), "孤注II零血继续行动4秒")
	_check(is_equal_approx(actor.last_stand_left, 4.0), "孤注初始持续4秒")
	var medical: PickupConfig = load("res://resources/pickups/pickup_medkit.tres") as PickupConfig
	var shield: PickupConfig = load("res://resources/pickups/pickup_shield.tres") as PickupConfig
	_check(not actor.apply_pickup(medical) and not actor.apply_pickup(shield), "零血期间拒绝盾和医疗")
	actor.take_damage(99.0)
	_check(not actor.is_downed and is_equal_approx(actor.last_stand_left, 4.0), "零血行动受击不会提前倒地或重新触发")
	var dying_victim: Variant = _enemy(Vector2(100.0, 0.0), 1.0)
	dying_victim._take_damage(20.0, actor)
	await process_frame
	_check(is_equal_approx(actor.last_stand_left, 5.0), "孤注每杀一敌延长1秒")
	actor._update_kingslayer_overhaul(1.5)
	gs.call("save_squad", members, "kingslayer")
	gs.call("restore_squad_member", actor)
	_check(actor.is_last_stand_active() and is_equal_approx(actor.last_stand_left, 3.5), "零血跨房保持剩余3.5秒，不重置4秒或立即倒地")
	_check(actor.shield_cells == 0.0, "孤注期间击杀也不获得血盾")
	actor._update_kingslayer_overhaul(3.5)
	_check(actor.is_downed and is_equal_approx(actor.get_rescue_duration_multiplier(), 2.0), "孤注耗尽倒地且救援时长翻倍")
	actor.revive()
	_check(not actor.last_stand_used and is_equal_approx(actor.get_rescue_duration_multiplier(), 1.0), "救援后重置孤注与救援惩罚")
	actor.status.apply_stun(0.5)
	actor.dodge_charges = 1
	_check(not actor.request_dodge(Vector2.RIGHT), "支援误晕真实禁止翻滚")
	actor.ai_move_input = Vector2.RIGHT
	actor._physics_process(0.01)
	_check(actor.velocity == Vector2.ZERO, "支援误晕真实禁止移动")
	## ===== K01/K02/K03/K05：起刀贯彻、刀扇几何、闪步真实位移、半盾生存 =====
	gs.call("reset_run")
	actor.reset_member()
	actor.global_position = Vector2(200.0, 200.0)
	actor.ai_move_input = Vector2.ZERO
	actor.ai_shoot_input = Vector2.ZERO
	var ks_ai: Node = load("res://scene/squad/kingslayer_ai.gd").new()
	ks_ai.set("target_body", actor)
	arena.add_child(ks_ai)
	ks_ai.call("reset_brain")
	ks_ai.call("_prepare", 1.0 / 60.0)
	## K01：隐匿的 19px 目标不进候选，起刀方向必须贯彻 AI 选的可见目标。
	var hidden: Variant = _enemy(actor.global_position + Vector2(-19.0, 0.0), 2.0)
	hidden.call("apply_stealth", 5.0)
	var visible: Variant = _enemy(actor.global_position + Vector2(32.0, 0.0), 2.0)
	await physics_frame
	ks_ai.call("_physics_process", 1.0 / 60.0)
	_check(actor.ai_attack_target == visible, "K01：AI 把可见目标写给执行层（旧版执行层会改挑 19px 的隐匿者）")
	_check((actor.ai_attack_dir as Vector2) == Vector2.RIGHT, "K01：起刀方向是交给执行层的八向吸附结果")
	actor.set("_attack_cooldown", 0.0)
	actor.set("_attack_elapsed", -1.0)
	actor.set("ai_allow_melee", true)
	for step: int in range(30):
		actor.call("_update_melee", 0.016)
	_check(float(visible.get("current_hp")) < 2.0, "K01：真实起刀命中的是可见目标")
	_check(is_equal_approx(float(hidden.get("current_hp")), 2.0), "K01：隐匿敌人不在刀扇方向上，这一刀不掉血")
	await _clear_enemies()
	## K02：身后 29px 的自爆虫不再取消安全的正面刀（按真实刀扇几何判，不按整圆距离）。
	actor.reset_member()
	actor.global_position = Vector2(200.0, 200.0)
	actor.set("_attack_dir", Vector2.RIGHT)
	ks_ai.call("reset_brain")
	ks_ai.call("_prepare", 1.0 / 60.0)
	var front: Variant = _enemy(actor.global_position + Vector2(24.0, 0.0), 50.0)
	var rear_bomber: Variant = _bomber(actor.global_position + Vector2(-20.0, 21.0))
	await physics_frame
	ks_ai.set("_combat_target", front)
	ks_ai.set("_lock_left", 1.0)
	_check(bool(ks_ai.call("_can_finish_explosive", rear_bomber)), "K02 夹具前提：这一发自爆吃得下（4血 vs 1 爆炸）")
	_check(bool(ks_ai.call("_melee_safe_to_commit")), "K02：左后 29px 自爆虫不阻止朝右前的安全刀")
	actor.set("ai_attack_target", front)
	actor.set("_attack_cooldown", 0.0)
	actor.set("_attack_elapsed", -1.0)
	actor.set("ai_allow_melee", true)
	for step2: int in range(30):
		actor.call("_update_melee", 0.016)
	_check(float(front.get("current_hp")) < 50.0, "K02：正面敌真的掉血")
	_check(is_equal_approx(float(rear_bomber.get("current_hp")), 1.0), "K02：身后的自爆虫没有被这一刀扫到")
	await _clear_enemies()
	## K03：闪身II 的真实位移契约——AI 预估必须等于 request_dodge 的真实 60px。
	actor.reset_member()
	actor.global_position = Vector2(200.0, 200.0)
	actor.ai_move_input = Vector2.ZERO
	ks_ai.call("reset_brain")
	ks_ai.call("_prepare", 1.0 / 60.0)
	_check(is_equal_approx(float(ks_ai.call("_dodge_distance")), 48.0), "K03：无闪身时翻滚预估仍是 48px")
	_grant("ks_quickstep", 2)
	_check(is_equal_approx(float(ks_ai.call("_dodge_distance")), 60.0), "K03：第一发翻滚起手前就按实时闪身II预估60px，不读上次翻滚缓存")
	_check(bool(actor.request_dodge(Vector2.RIGHT)), "K03：真实翻滚成功受理")
	var predicted_dodge: float = float(ks_ai.call("_dodge_distance"))
	_check(is_equal_approx(predicted_dodge, 60.0), "K03：闪身II 起翻滚后预估等于真实 60px（旧版固定 48px）")
	var dodge_start: Vector2 = actor.global_position
	actor.set_physics_process(true)
	for step3: int in range(40):
		await physics_frame
		if float(actor.get("dodge_time_left")) <= 0.0:
			break
	actor.set_physics_process(false)
	var travelled: float = dodge_start.distance_to(actor.global_position)
	_check(absf(travelled - predicted_dodge) < 1.0, "K03：预估 %.1fpx 与真实位移 %.1fpx 误差<1px" % [predicted_dodge, travelled])
	_grant("ks_last_stand", 1)
	actor.current_hp = 1.0
	actor.dodge_charges = 2
	var low_hp_predict: float = float(ks_ai.call("_dodge_distance"))
	_check(is_equal_approx(low_hp_predict, 96.0), "K03：起手前闪身II与孤注I组合预估96px")
	_check(bool(actor.request_dodge(Vector2.RIGHT)), "K03：低血组合翻滚成功受理")
	_check(is_equal_approx(float(ks_ai.call("_dodge_distance")), low_hp_predict), "K03：起手后孤注倍率不再被AI重复乘一次")
	var low_hp_start: Vector2 = actor.global_position
	actor.set_physics_process(true)
	for low_step: int in range(40):
		await physics_frame
		if float(actor.get("dodge_time_left")) <= 0.0:
			break
	actor.set_physics_process(false)
	_check(absf(low_hp_start.distance_to(actor.global_position) - low_hp_predict) < 1.0, "K03：低血组合真实位移与起手前预估一致")
	await _clear_enemies()
	## K05：护盾只吸收有限点数，必须按数值判存活，不能"有盾就安全"。
	actor.reset_member()
	actor.global_position = Vector2(200.0, 200.0)
	var suicide: Variant = _bomber(actor.global_position + Vector2(22.0, 0.0))
	actor.set("current_hp", 0.5)
	actor.set("shield_cells", 0.5)
	_check(not bool(ks_ai.call("_can_finish_explosive", suicide)), "K05：0.5血+0.5盾吃不下 1 点爆炸（旧版只看 shield_cells>0）")
	actor.set("current_hp", 1.5)
	actor.set("shield_cells", 0.5)
	_check(bool(ks_ai.call("_can_finish_explosive", suicide)), "K05：1.5血+0.5盾刚好扛住 1 点爆炸")
	actor.set("shield_cells", 0.0)
	actor.set("current_hp", 4.0)
	var heavy: Variant = _bomber(actor.global_position + Vector2(0.0, 24.0))
	heavy.get("config").set("explode_damage", 2.0)
	actor.set("current_hp", 2.0)
	_check(not bool(ks_ai.call("_can_finish_explosive", heavy)), "K05：爆炸伤害读真实数值，2 血扛不住 2 点爆炸")
	actor.set("current_hp", 4.0)
	_check(bool(ks_ai.call("_can_finish_explosive", heavy)), "K05：4 血扛得住 2 点爆炸")
	await _clear_enemies()
	## K01 生命周期：最后一名目标被直接释放后，拾取分支跳过选敌也必须清掉起刀上下文。
	gs.call("reset_run")
	actor.reset_member()
	actor.global_position = Vector2(200.0, 200.0)
	ks_ai.call("reset_brain")
	var last_target: Variant = _enemy(actor.global_position + Vector2(40.0, 0.0), 100.0)
	await physics_frame
	ks_ai.call("_physics_process", 1.0 / 60.0)
	_check(actor.ai_attack_target == last_target, "K01释放夹具：最后一个目标已进入真实起刀上下文")
	actor.current_hp = 2.0
	var medical_drop: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	medical_drop.set("config", load("res://resources/pickups/pickup_medkit.tres"))
	medical_drop.position = actor.global_position + Vector2(16.0, 0.0)
	arena.add_child(medical_drop)
	last_target.queue_free()
	await process_frame
	await physics_frame
	ks_ai.call("_physics_process", 1.0 / 60.0)
	_check(str(ks_ai.get("debug_branch")).begins_with("pickup"), "K01释放夹具：确实执行跳过选敌的拾取分支")
	_check(ks_ai.get("_combat_target") == null and actor.ai_attack_target == null and actor.ai_attack_dir == Vector2.ZERO, "K01：目标直接释放且无新敌人时不写freed对象，也不残留起刀方向")
	medical_drop.queue_free()
	await process_frame
	await physics_frame
	ks_ai.call("_physics_process", 1.0 / 60.0)
	_check(actor.ai_attack_target == null and actor.ai_attack_dir == Vector2.ZERO, "K01：无拾取无敌人的后续帧继续保持空起刀上下文")
	ks_ai.queue_free()
	print("KS_OVERHAUL_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
	current_scene = null
	arena.queue_free()
	await process_frame
	await process_frame
	await create_timer(0.1).timeout
	quit(1 if failures > 0 else 0)
