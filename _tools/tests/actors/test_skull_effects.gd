## ===== 碎骨效果链：骨斩 I~IV / 机动阿尔法·伽马 / 落地（真实节点 + 真实伤害路径） =====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_skull_effects.gd
##
## 覆盖 docs/effects.md 里碎骨的前四个系列：
##   骨斩I~IV   —— 近战/榴弹施加破防、减速、榴弹升级破防、榴弹伤害+2 与破防死亡连锁
##   机动阿尔法 —— 上下平台冷却 8→4→2 秒，II 额外给下落 2 秒完全闪避
##   机动伽马   —— 施加破防即清上下平台冷却
##   落地       —— 从高台落地时对附近敌人轻微击退
## 断言全部走真实函数（近战 _attack_enemy / 榴弹 _apply_explosion / 击杀事件总线），
## 只有"数据表本身"直接读 EffectCatalog。
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node = null
var room: Node = null
var skull: Node = null
var members: Array = []


## 暴击骰子关掉（碎骨基础暴击为 0，这里只是彻底排除随机源）。
func _initialize() -> void:
	CombatRules.set_crit_disabled(true)
	call_deferred("_run")


## 数据表断言（不依赖是否已授予效果）。
func _data(series_id: String, level: int, key: String) -> float:
	return float(EffectCatalog.stat(series_id, level, key))


## 真实掉落道具（先等它自己的"朝玩家滑行"跑完，再把位置钉死，避免随机偏移干扰断言）。
func _spawn_pickup(point: Vector2, config_path: String = "res://resources/pickups/pickup_speed.tres") -> Node:
	var pickup: Node = (load("res://scene/pickup.tscn") as PackedScene).instantiate()
	pickup.set("config", load(config_path))
	room.add_child(pickup)
	await create_timer(0.45).timeout
	if is_instance_valid(pickup):
		pickup.set("global_position", point)
	return pickup


## 道具是否已经被拾取（拾取成功即 queue_free）。
func _is_collected(pickup: Node) -> bool:
	return pickup == null or not is_instance_valid(pickup) or pickup.is_queued_for_deletion()


## 一次干净的上下台：清掉 0.2/0.3 秒的动作过渡残留再切换（测试不关心那段收尾动画），
## 切完也清一次，避免下一次切换被 `_transition_left > 0` 挡住。
func _toggle_platform() -> bool:
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	var ok: bool = bool(skull.call("request_platform_toggle"))
	skull.set("_transition_left", 0.0)
	skull.set("mount_cooldown", 0.0)
	return ok


## 站到高台脚边并登台。
func _mount_up(platform: Node2D) -> bool:
	skull.set("global_position", platform.global_position + Vector2(0, 24))
	return _toggle_platform()


## 把碎骨恢复成"满血、1 盾、无无敌、未倒地、地面形态"的干净状态（伤害断言前的基线）。
func _reset_skull_state() -> void:
	if bool(skull.get("is_downed")):
		skull.call("revive")
	skull.set("is_downed", false)
	skull.set("is_rescuing", false)
	skull.set("current_hp", float(skull.get("max_hp")))
	skull.set("shield_cells", 1.0)
	skull.set("is_invincible", false)
	skull.set("invincible_time_left", 0.0)
	skull.set("dodge_protection_left", 0.0)
	(skull.get("status") as ActorStatus).break_stealth()


## 场上还活着的掉落道具。
func _live_pickups() -> Array[Node]:
	var found: Array[Node] = []
	for node: Node in get_nodes_in_group(&"pickup"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			found.append(node)
	return found


## 清空场上的掉落道具。
func _clear_pickups() -> void:
	for node: Node in _live_pickups():
		node.queue_free()
	await process_frame


## 从 from 向 8 个方向找第一面墙（World 层），返回射线命中结果 {position, normal}。
func _find_wall(from: Vector2) -> Dictionary:
	var space: PhysicsDirectSpaceState2D = skull.get_world_2d().direct_space_state
	if space == null:
		return {}
	for index: int in range(8):
		var direction: Vector2 = Vector2.RIGHT.rotated(float(index) * PI / 4.0)
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(
			from, from + direction * 300.0, 1)
		query.exclude = [skull.get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			return hit
	return {}


## 场上还活着的猎场聚拢区。
func _live_hunt_grounds() -> Array[Node]:
	var found: Array[Node] = []
	for node: Node in get_nodes_in_group(&"hunt_ground"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			found.append(node)
	return found


## 场上的钩爪连线数量（已经排上 queue_free 的不算，否则同帧内读不到"已释放"）。
func _hook_line_count() -> int:
	var total: int = 0
	for node: Node in room.find_children("*", "Line2D", true, false):
		if node.is_queued_for_deletion():
			continue
		total += 1
	return total


## 一发真实的"飞行"榴弹（不天降），用于抛物测试。
func _flying_grenade(point: Vector2, direction: Vector2) -> Node:
	var grenade: Node = (load("res://scene/effects/skull_grenade.gd") as Script).new()
	grenade.set("source", skull)
	grenade.set("damage", 1.0)
	grenade.set("from_sky", false)
	grenade.set("direction", direction)
	room.add_child(grenade)
	grenade.set_physics_process(false)
	grenade.set("global_position", point)
	return grenade


## 已授予效果的数值断言（走 GameState → EffectCatalog）。
func _owned(short_id: String, key: String) -> float:
	return float(gs.call("get_role_series_stat", "skull", short_id, key))


func _grant(effect_id: String) -> bool:
	return bool(gs.call("grant_effect", effect_id))


## 真实敌人假人：冻结物理并关掉全部接触判定（避免贴脸时反伤碎骨）。
func _dummy(point: Vector2, hp: float = 40.0) -> Node:
	var enemy: Node = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", int(maxf(hp, 1.0)))
	enemy.set("current_hp", hp)
	for area: Node in enemy.find_children("*", "Area2D", true, false):
		(area as Area2D).set_deferred("monitoring", false)
	return enemy


## 真实碎骨榴弹（不飞行，直接点亮爆炸结算，避免等待 0.6 秒天降延迟）。
func _grenade_at(point: Vector2, damage: float = 0.4) -> Node:
	var grenade: Node = (load("res://scene/effects/skull_grenade.gd") as Script).new()
	grenade.set("source", skull)
	grenade.set("damage", damage)
	grenade.set("defense_scale", 1.0)
	grenade.set("from_sky", true)
	room.add_child(grenade)
	grenade.set_physics_process(false)
	grenade.global_position = point
	return grenade


## 场上真实存在的榴弹（含天降连锁产生的）。
func _live_grenades() -> Array[Node]:
	var found: Array[Node] = []
	for node: Node in get_nodes_in_group(&"skull_grenade"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			found.append(node)
	return found


func _break_level(enemy: Node) -> int:
	return int(enemy.call("defense_break_level"))


## 训练场的高台（有 try_mount 的 StaticBody2D）。
func _platform() -> Node:
	for node: Node in room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			return node
	return null


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	members = room.get("members")
	for member: Node in members:
		member.set_physics_process(false)
		## 移出 Player 层：假人贴脸时不再触发敌方接触伤害
		(member as CollisionObject2D).collision_layer = 0
		if str(member.get("role_id")) == "skullshatterer":
			skull = member
	room.set_process(false)
	room.set_physics_process(false)
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	_check(skull != null, "训练场取到碎骨")
	if skull == null:
		await _finish()
		return
	skull.set("is_controlled", false)
	skull.set("ai_move_input", Vector2.ZERO)
	skull.set("ai_shoot_input", Vector2.ZERO)

	_test_data()
	_test_baseline()
	await _test_melee_break()
	await _test_grenade_break()
	await _test_bone_slash_four()
	_test_mobility()
	await _test_landing()
	await _test_ambush()
	## 拾取效果用主控身份验证，避免 AI 让给主人规则遮蔽效果本身。
	skull.set("is_controlled", true)
	await _test_wide_pickup()
	await _test_pilfer()
	skull.set("is_controlled", false)
	await _test_high_ground()
	await _test_parabola()
	await _test_hook()
	skull.set("is_controlled", true)
	await _test_hunting_ground()
	skull.set("is_controlled", false)
	await _finish()


## 1. 数据层：四个系列逐级数值（附录 C 的落地口径）。
func _test_data() -> void:
	_check(is_equal_approx(_data("sk_bone_slash", 1, "break_levels"), 1.0), "骨斩I 数据：施加 1 级破防")
	_check(is_equal_approx(_data("sk_bone_slash", 1, "break_slow_seconds"), 0.0), "骨斩I 还没有减速")
	_check(is_equal_approx(_data("sk_bone_slash", 2, "break_slow_seconds"), 2.0)
		and is_equal_approx(_data("sk_bone_slash", 2, "break_slow_multiplier"), 0.6), "骨斩II 数据：2 秒 60% 减速")
	_check(is_equal_approx(_data("sk_bone_slash", 3, "break_levels"), 1.0)
		and is_equal_approx(_data("sk_bone_slash", 3, "grenade_break_up"), 1.0), "骨斩III 数据：榴弹对已破防目标 +1 级")
	_check(is_equal_approx(_data("sk_bone_slash", 4, "grenade_damage_bonus"), 2.0)
		and is_equal_approx(_data("sk_bone_slash", 4, "chain_grenade_on_break_death"), 1.0),
		"骨斩IV 数据：榴弹伤害+2 且破防死亡连锁")
	_check(not EffectCatalog.pool_enabled("sk_bone_slash", 4), "骨斩IV 暂不投放（Lv4 池未开放）")
	_check(EffectCatalog.rarity("sk_mobility_alpha", 2) == 4
		and not EffectCatalog.pool_enabled("sk_mobility_alpha", 2),
		"机动阿尔法II 已升为 Lv4（碎骨的 Lv4 之一，现阶段不投放）")
	_check(is_equal_approx(_data("sk_mobility_alpha", 1, "platform_cd"), 4.0)
		and is_equal_approx(_data("sk_mobility_alpha", 2, "platform_cd"), 2.0)
		and is_equal_approx(_data("sk_mobility_alpha", 2, "dismount_dodge_seconds"), 2.0),
		"机动阿尔法数据：4 秒 / 2 秒 + 下落 2 秒闪避")
	_check(is_equal_approx(_data("sk_mobility_gamma", 1, "break_clears_platform_cd"), 1.0), "机动伽马数据：破防清平台冷却")
	_check(is_equal_approx(_data("sk_landing", 1, "landing_knockback"), 28.0), "落地数据：轻击退 28px")


## 2. 零效果基线：不持有任何碎骨效果时，行为与旧版逐位一致。
func _test_baseline() -> void:
	_check(is_equal_approx(float(skull.call("platform_cooldown")), 8.0), "无机动阿尔法时上下台仍是 8 秒 CD")
	_check(is_zero_approx(float(skull.call("_grenade_damage_bonus"))), "无骨斩IV 时榴弹没有额外伤害")
	var victim: Node = _dummy(Vector2(88, 96), 20.0)
	skull.set("global_position", Vector2(88, 118))
	skull.call("_attack_enemy", victim)
	_check(_break_level(victim) == 0, "无骨斩时近战不施加破防")
	_check(is_equal_approx(float(victim.get("external_slow_multiplier")), 1.0), "无骨斩II 时近战不减速")
	var grenade: Node = _grenade_at(victim.global_position)
	grenade.call("_apply_explosion")
	_check(_break_level(victim) == 0, "无骨斩时榴弹不施加破防")
	_check(float(victim.get("current_hp")) < 20.0, "基线榴弹仍然造成真实伤害")
	grenade.queue_free()
	victim.queue_free()
	skull.set("mount_cooldown", 5.0)
	skull.call("_on_defense_break_applied")
	_check(is_equal_approx(float(skull.get("mount_cooldown")), 5.0), "无机动伽马时清冷却钩子是空操作")
	skull.set("mount_cooldown", 0.0)
	var far: Node = _dummy(Vector2(200, 140), 20.0)
	skull.call("_apply_landing_knockback")
	_check((far.get("_knockback_velocity") as Vector2).is_zero_approx(), "无落地时下落不产生击退")
	far.queue_free()


## 3. 骨斩I/II：近战施加破防（防御真的降、持续 3 级秒）与 2 秒减速。
func _test_melee_break() -> void:
	_check(_grant("sk_bone_slash_1"), "授予骨斩I")
	var victim: Node = _dummy(Vector2(88, 96), 40.0)
	victim.set("is_elite", true)
	_check(float(victim.call("get_defense")) >= 1.0, "假人预置 1 点防御")
	skull.set("global_position", Vector2(88, 118))
	skull.call("_attack_enemy", victim)
	_check(_break_level(victim) == 1, "骨斩I：近战施加 1 级破防（实际 %d）" % _break_level(victim))
	_check(int(victim.get("status").call("defense_reduction")) == 1, "破防等级 1 = 防御 -1")
	_check(is_zero_approx(float(victim.call("get_defense"))), "破防把 1 点防御真的打到 0（实际 %.0f）"
		% float(victim.call("get_defense")))
	_check(is_equal_approx(float(victim.get("status").get("break_time_left")), 3.0), "1 级破防持续 3 秒")
	var slow_before: float = float(victim.get("external_slow_multiplier"))
	_check(is_equal_approx(slow_before, 1.0), "骨斩I 阶段还没有减速")
	_check(is_equal_approx(float(skull.call("_grenade_damage_bonus")), 0.0), "骨斩I 不影响榴弹伤害")

	_check(_grant("sk_bone_slash_2"), "授予骨斩II")
	_check(is_equal_approx(_owned("bone_slash", "break_slow_seconds"), 2.0), "骨斩II 的数值被角色读出来")
	var slowed: Node = _dummy(Vector2(120, 96), 40.0)
	skull.set("global_position", Vector2(120, 118))
	skull.call("_attack_enemy", slowed)
	_check(_break_level(slowed) == 1, "骨斩II 仍然只施加 1 级破防")
	_check(is_equal_approx(float(slowed.get("external_slow_multiplier")), 0.6), "骨斩II：近战同时施加 60% 减速")
	_check(float(slowed.get("_slow_time_left")) >= 2.0, "减速持续 2 秒")
	victim.queue_free()
	slowed.queue_free()
	await process_frame


## 4. 骨斩III：榴弹命中已经破防的敌人时破防等级 +1（未到 III 时保持原级）。
func _test_grenade_break() -> void:
	var victim: Node = _dummy(Vector2(72, 140), 40.0)
	victim.call("apply_defense_break", 1)
	_check(_break_level(victim) == 1, "预置 1 级破防")
	var grenade: Node = _grenade_at(victim.global_position)
	var before_left: float = float(victim.get("status").get("break_time_left"))
	grenade.call("_apply_explosion")
	_check(_break_level(victim) == 1, "只有骨斩II 时，榴弹命中破防目标不升级（等级仍为 1）")
	_check(float(victim.get("status").get("break_time_left")) >= before_left, "但没有 III 时仍按普通施加处理（刷新破防时间）")
	grenade.queue_free()

	_check(_grant("sk_bone_slash_3"), "授予骨斩III")
	var leveled: Node = _grenade_at(victim.global_position)
	leveled.call("_apply_explosion")
	_check(_break_level(victim) == 2, "骨斩III：榴弹命中破防敌人升级到 2（实际 %d）" % _break_level(victim))
	_check(is_equal_approx(float(victim.get("status").get("break_time_left")), 6.0), "升级后持续时间刷新为 3×2 秒")
	## 未破防的敌人仍然只吃 1 级破防
	var fresh: Node = _dummy(Vector2(96, 140), 40.0)
	var plain: Node = _grenade_at(fresh.global_position)
	plain.call("_apply_explosion")
	_check(_break_level(fresh) == 1, "骨斩III 对未破防敌人仍是 1 级破防")
	leveled.queue_free()
	plain.queue_free()
	victim.queue_free()
	fresh.queue_free()
	await process_frame


## 5. 骨斩IV：榴弹伤害 +2 与破防敌人死亡的连锁榴弹（含真实击杀事件总线）。
func _test_bone_slash_four() -> void:
	_check(_grant("sk_bone_slash_4"), "授予骨斩IV")
	_check(is_equal_approx(_owned("bone_slash", "grenade_damage_bonus"), 2.0), "骨斩IV：榴弹伤害项 +2")
	var base: float = (8.0 + float(gs.call("get_damage_bonus", "skull")) + 0.0) * float(skull.call("get_damage_scale"))
	var point: Vector2 = skull.global_position + Vector2(24, 0)
	skull.call("_spawn_grenade", point, Vector2.ZERO, true, -1.0, false)
	var spawned: Array[Node] = _live_grenades()
	_check(spawned.size() == 1, "骨斩IV 现场生成 1 枚榴弹")
	if spawned.size() == 1:
		var expected: float = base + 2.0 * float(skull.call("get_damage_scale"))
		_check(is_equal_approx(float(spawned[0].get("damage")), expected),
			"骨斩IV 的 +2 进伤害公式（%.2f vs %.2f）" % [float(spawned[0].get("damage")), expected])
		_check(is_equal_approx(float(spawned[0].get("damage")) - base, 1.0), "实际每枚榴弹多 1 点（+2 乘 0.5 倍率）")
	for shot: Node in spawned:
		shot.queue_free()

	## 连锁：另外两名破防敌人各收到一枚天降榴弹，未破防的第 3 名不收
	## （第 3 名放在爆炸半径 32px 之外：否则榴弹会先给他挂上 1 级破防，他也会被连锁）
	var broken_a: Node = _dummy(Vector2(160, 96), 40.0)
	var broken_b: Node = _dummy(Vector2(184, 96), 40.0)
	var healthy: Node = _dummy(Vector2(232, 140), 40.0)
	broken_a.call("apply_defense_break", 1)
	broken_b.call("apply_defense_break", 2)
	var dead: Node = _dummy(Vector2(136, 96), 40.0)
	dead.call("apply_defense_break", 1)
	skull.call("_chain_grenades_on_break_death", dead)
	var chained: Array[Node] = _live_grenades()
	_check(chained.size() == 2, "骨斩IV：向其他 2 名破防敌人各射一枚（实际 %d）" % chained.size())
	var all_sky: bool = true
	for shot: Node in chained:
		if not bool(shot.get("from_sky")):
			all_sky = false
	_check(all_sky, "连锁榴弹都是天降弹")
	for shot: Node in chained:
		shot.queue_free()

	## 真实路径：用榴弹打死破防敌人 → 击杀事件总线触发连锁
	## （先清掉上一步的临时"尸体"假人，它其实还活着，会被这次连锁算进去）
	dead.queue_free()
	await process_frame
	var victim: Node = _dummy(Vector2(232, 96), 1.0)
	victim.call("apply_defense_break", 1)
	var killer: Node = _grenade_at(victim.global_position, 4.0)
	killer.call("_detonate")
	_check(bool(victim.get("is_dead")), "榴弹真实击杀破防敌人")
	await process_frame
	await process_frame
	var live: Array[Node] = _live_grenades()
	_check(live.size() == 2, "击杀事件总线触发骨斩IV 连锁（存活榴弹 %d）" % live.size())
	var near_a: bool = false
	var near_b: bool = false
	for shot: Node in live:
		var position: Vector2 = shot.get("global_position")
		if position.distance_to(broken_a.global_position) < 1.0:
			near_a = true
		if position.distance_to(broken_b.global_position) < 1.0:
			near_b = true
	_check(near_a and near_b, "连锁榴弹分别落在两名破防敌人身上")
	_check(_break_level(healthy) == 0, "未破防的敌人在爆炸半径外不会被连锁")
	for shot: Node in live:
		shot.queue_free()
	broken_a.queue_free()
	broken_b.queue_free()
	healthy.queue_free()
	victim.queue_free()
	await process_frame


## 6. 机动阿尔法 I/II 与机动伽马（含真实上下台流程）。
func _test_mobility() -> void:
	skull.set("is_elevated", false)
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	## 伽马：近战施加破防时清冷却
	_check(_grant("sk_mobility_gamma_1"), "授予机动伽马")
	skull.set("mount_cooldown", 6.0)
	var victim: Node = _dummy(Vector2(88, 96), 40.0)
	skull.set("global_position", Vector2(88, 118))
	skull.call("_attack_enemy", victim)
	_check(is_zero_approx(float(skull.get("mount_cooldown"))), "机动伽马：近战施加破防立刻清掉上下台冷却")
	skull.set("mount_cooldown", 6.0)
	var grenade: Node = _grenade_at(victim.global_position)
	grenade.call("_apply_explosion")
	_check(is_equal_approx(float(skull.get("mount_cooldown")), 6.0), "机动伽马：2秒内榴弹破防不再次清冷却")
	skull.set("_gamma_left", 0.0)
	grenade.call("_apply_explosion")
	_check(is_zero_approx(float(skull.get("mount_cooldown"))), "机动伽马：2秒间隔后榴弹破防清冷却")
	grenade.queue_free()
	victim.queue_free()
	await process_frame

	_check(_grant("sk_mobility_alpha_1"), "授予机动阿尔法I")
	_check(is_equal_approx(float(skull.call("platform_cooldown")), 4.0), "机动阿尔法I：上下台冷却 4 秒")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台")
	if platform != null:
		skull.set("global_position", platform.global_position + Vector2(0, 24))
		await physics_frame
		_check(bool(skull.call("request_platform_toggle")), "机动阿尔法I 下成功登台")
		skull.call("_physics_process", 0.31)
		_check(is_equal_approx(float(skull.get("mount_cooldown")), 4.0), "登台后的真实冷却就是 4 秒（实际 %.1f）"
			% float(skull.get("mount_cooldown")))
		## 下落：机动阿尔法II 的 2 秒完全闪避（先给速度道具绕过 CD）
		_check(_grant("sk_mobility_alpha_2"), "授予机动阿尔法II")
		_check(is_equal_approx(float(skull.call("platform_cooldown")), 2.0), "机动阿尔法II：冷却降到 2 秒")
		skull.call("apply_pickup", load("res://resources/pickups/pickup_speed.tres"))
		skull.set("is_invincible", false)
		skull.set("invincible_time_left", 0.0)
		_check(bool(skull.call("request_platform_toggle")), "机动阿尔法II 下成功落地")
		_check(not bool(skull.get("is_elevated")), "已回到地面")
		_check(bool(skull.get("is_invincible")) and float(skull.get("invincible_time_left")) >= 2.0,
			"落地后获得 2 秒完全闪避（实际 %.2f）" % float(skull.get("invincible_time_left")))
		skull.set("is_invincible", false)
		skull.set("invincible_time_left", 0.0)
		skull.set("mount_cooldown", 0.0)
		skull.set("_transition_left", 0.0)
		skull.set("is_elevated", false)


## 7. 落地：从高台落下时对附近敌人轻击退（远处的敌人不受影响）。
func _test_landing() -> void:
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(_grant("sk_landing_1"), "授予落地")
	gs.set("crisis_level", CrisisLevel.default_level())
	skull.set("global_position", Vector2(96, 104))
	var near: Node = _dummy(Vector2(126, 104), 40.0)
	var far: Node = _dummy(Vector2(230, 104), 40.0)
	skull.call("_apply_landing_knockback")
	_check((near.get("_knockback_velocity") as Vector2).length() > 100.0,
		"落地：48px 内的敌人吃到真实击退速度（%.1f）" % (near.get("_knockback_velocity") as Vector2).length())
	_check((far.get("_knockback_velocity") as Vector2).is_zero_approx(), "落地：范围外的敌人不受影响")
	## 真实位移：放开假人物理跑 10 帧，确认被推开而不是只写了个速度
	var before: Vector2 = near.get("global_position")
	near.set_physics_process(true)
	for index: int in range(10):
		await physics_frame
	var after: Vector2 = near.get("global_position")
	near.set_physics_process(false)
	var moved: Vector2 = after - before
	_check(moved.length() > 5.0, "落地击退产生真实位移（%.1fpx）" % moved.length())
	_check(moved.normalized().dot(Vector2.RIGHT) > 0.5, "位移方向与敌人所在方向一致")
	near.queue_free()
	far.queue_free()
	await process_frame
	skull.set("mount_cooldown", 0.0)


## 8. 伏击 I~III：上台给隐匿（I）→ 下落同样给（II）→ 隐匿被打破时抵消这一击（III）。
func _test_ambush() -> void:
	_check(is_equal_approx(_data("sk_ambush", 1, "ambush_stealth_seconds"), 5.0), "伏击I 数据：5 秒隐匿")
	_check(is_equal_approx(_data("sk_ambush", 2, "ambush_dismount_stealth_seconds"), 5.0), "伏击II 数据：下落同样 5 秒")
	_check(is_equal_approx(_data("sk_ambush", 3, "ambush_negate_damage"), 1.0), "伏击III 数据：抵消这一击")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台（伏击用）")
	if platform == null:
		return
	var status: ActorStatus = skull.get("status") as ActorStatus
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	_reset_skull_state()
	_check(not bool(skull.get("is_elevated")), "伏击基线：先站回地面")
	_check(_mount_up(platform), "伏击基线：成功登台")
	_check(bool(skull.get("is_elevated")), "伏击基线：确实在高台上")
	_check(not status.is_stealthed(), "没有伏击时登台不给隐匿")

	## 伏击I：只管登台
	_check(_grant("sk_ambush_1"), "授予伏击I")
	_check(_toggle_platform(), "伏击I：成功下落")
	_check(not bool(skull.get("is_elevated")), "伏击I：确实回到地面")
	_check(not status.is_stealthed(), "伏击I 只管登台，下落不给隐匿")
	_check(_mount_up(platform), "伏击I：再次登台")
	_check(status.is_stealthed() and status.stealth_time_left >= 5.0,
		"伏击I：登台立刻获得 5 秒隐匿（实际 %.2f）" % status.stealth_time_left)

	## 伏击II：下落（= 转移高台的下落那一段）同样给隐匿
	_check(_grant("sk_ambush_2"), "授予伏击II")
	status.break_stealth()
	_check(not status.is_stealthed(), "先清掉隐匿")
	_check(_toggle_platform(), "伏击II：成功下落")
	_check(status.is_stealthed() and status.stealth_time_left >= 5.0,
		"伏击II：下落同样获得 5 秒隐匿（实际 %.2f）" % status.stealth_time_left)

	## 负对照（站在地面，防御 1）：只有 I/II 时隐匿只负责解除，伤害照常
	_reset_skull_state()
	skull.set("shield_cells", 0.0)
	status.apply_stealth(5.0)
	skull.call("take_damage", 2.0)
	_check(float(skull.get("current_hp")) < 2.0 and not status.is_stealthed(),
		"只有伏击I/II 时隐匿只负责解除，伤害照常（血 %.1f）" % float(skull.get("current_hp")))
	_check(not bool(skull.get("is_downed")), "负对照的一击不会把碎骨打倒")

	## 伏击III：这一击被完全抵消（护盾与生命都不掉，也不进无敌）
	_check(_grant("sk_ambush_3"), "授予伏击III")
	_reset_skull_state()
	skull.set("shield_cells", 1.0)
	status.apply_stealth(5.0)
	skull.call("take_damage", 3.0)
	_check(is_equal_approx(float(skull.get("current_hp")), 2.0)
		and is_equal_approx(float(skull.get("shield_cells")), 1.0),
		"伏击III：隐匿被打破的那一击完全抵消（血 %.1f / 盾 %.1f）"
		% [float(skull.get("current_hp")), float(skull.get("shield_cells"))])
	_check(not status.is_stealthed(), "伏击III 仍然消耗掉了隐匿")
	_check(not bool(skull.get("is_invincible")), "抵消不进无敌帧（不白送保护）")
	## 没有隐匿时照常吃伤害（负对照的镜像）
	skull.set("shield_cells", 0.0)
	skull.set("current_hp", 2.0)
	skull.set("is_invincible", false)
	skull.set("invincible_time_left", 0.0)
	skull.call("take_damage", 2.0)
	_check(float(skull.get("current_hp")) < 2.0, "没有隐匿时伏击III 不触发（血 %.1f）"
		% float(skull.get("current_hp")))
	_reset_skull_state()


## 9. 广域 I~III + 搜刮：主动拾取范围、队友共享、拾取后临时扩张。
func _test_wide_pickup() -> void:
	_check(is_equal_approx(_data("sk_wide", 1, "pickup_radius_bonus"), 24.0), "广域I 数据：+24px")
	_check(is_equal_approx(_data("sk_wide", 2, "pickup_radius_bonus"), 24.0)
		and is_equal_approx(_data("sk_wide", 2, "pickup_share_radius"), 96.0), "广域II 数据：+24px 且共享 96px")
	_check(is_equal_approx(_data("sk_wide", 3, "pickup_radius_bonus"), 48.0)
		and is_equal_approx(_data("sk_wide", 3, "pickup_share_radius"), 160.0), "广域III 数据：+48px 且共享 160px")
	_check(is_equal_approx(_data("sk_scavenge", 1, "scavenge_radius_bonus"), 32.0)
		and is_equal_approx(_data("sk_scavenge", 1, "scavenge_seconds"), 4.0), "搜刮数据：+32px / 4 秒")
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	_reset_skull_state()
	skull.set("scavenge_left", 0.0)
	skull.set("global_position", Vector2(96, 104))
	_check(not bool(skull.get("is_elevated")), "广域测试在地面进行")
	_check(is_zero_approx(float(skull.call("_pickup_reach_bonus"))), "没有广域/搜刮时额外半径是 0")

	## 基线：30px 外不主动拾取
	var far: Node = await _spawn_pickup(Vector2(126, 104))
	skull.call("_physics_process", 0.016)
	_check(not _is_collected(far), "没有广域时 30px 外的道具不会主动拾取")

	## 广域I：+24px ⇒ 扫描半径 16+24=40px
	_check(_grant("sk_wide_1"), "授予广域I")
	_check(is_equal_approx(float(skull.call("_pickup_reach_bonus")), 24.0), "广域I：额外半径 +24px")
	skull.call("_physics_process", 0.016)
	_check(_is_collected(far), "广域I：30px 外的道具被主动拾取")
	var beyond: Node = await _spawn_pickup(Vector2(156, 104))
	skull.call("_physics_process", 0.016)
	_check(not _is_collected(beyond), "广域I：60px 外的道具仍超出范围")

	## 搜刮：拾取成功后 +32px（可叠到 56px）
	_check(_grant("sk_scavenge_1"), "授予搜刮")
	var close: Node = await _spawn_pickup(skull.get("global_position") + Vector2(20, 0))
	skull.call("_physics_process", 0.016)
	_check(_is_collected(close), "搜刮：贴身道具照常拾取")
	_check(float(skull.get("scavenge_left")) > 0.0, "搜刮：拾取成功后计时开始（%.1f 秒）"
		% float(skull.get("scavenge_left")))
	_check(is_equal_approx(float(skull.call("_pickup_reach_bonus")), 56.0), "搜刮与广域叠加为 +56px")
	skull.call("_physics_process", 0.016)
	_check(_is_collected(beyond), "搜刮：60px 外的道具进入范围被拾取")
	var timeout: Node = await _spawn_pickup(Vector2(156, 104))
	skull.call("_physics_process", 4.2)
	_check(is_zero_approx(float(skull.get("scavenge_left"))), "搜刮：4 秒后计时归零")
	skull.call("_physics_process", 0.016)
	_check(not _is_collected(timeout), "搜刮结束后 60px 外不再拾取")
	skull.call("_physics_process", 0.016)
	_check(_is_collected(timeout) == false, "搜刮结束状态稳定（不出现延迟命中）")
	timeout.queue_free()

	## 广域II：拾取时共享给附近队友
	_check(_grant("sk_wide_2"), "授予广域II")
	var near_ally: Node = members[0]
	var far_ally: Node = members[1]
	near_ally.set("global_position", skull.get("global_position") + Vector2(30, 0))
	far_ally.set("global_position", skull.get("global_position") + Vector2(200, 0))
	near_ally.set("speed_buff_time_left", 0.0)
	far_ally.set("speed_buff_time_left", 0.0)
	var shared: Node = await _spawn_pickup(skull.get("global_position") + Vector2(20, 0))
	skull.call("_physics_process", 0.016)
	_check(_is_collected(shared), "广域II：道具被自己拾取")
	_check(float(near_ally.get("speed_buff_time_left")) > 0.0,
		"广域II：30px 内的队友共享到同一效果（%.1f 秒）" % float(near_ally.get("speed_buff_time_left")))
	_check(is_zero_approx(float(far_ally.get("speed_buff_time_left"))), "广域II：200px 外的队友不受影响")
	await process_frame


## 10. 顺手牵羊：上下台时自动拾取路径附近的道具。
func _test_pilfer() -> void:
	_check(is_equal_approx(_data("sk_pilfer", 1, "pilfer_radius"), 40.0), "顺手牵羊数据：路径 40px")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台（顺手牵羊用）")
	if platform == null:
		return
	skull.set("is_elevated", false)
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	_check(_mount_up(platform), "顺手牵羊：先登台")
	var exit: Vector2 = platform.call("find_exit", skull)
	_check(exit.is_finite(), "高台给出真实落点")
	## 负对照：没有顺手牵羊时，24px 外的道具不会被顺手捡走
	var side: Node = await _spawn_pickup(exit + Vector2(24, 0))
	_check(_toggle_platform(), "顺手牵羊：先做一次下落")
	_check(not _is_collected(side), "没有顺手牵羊时下落不会自动拾取路径道具")
	side.queue_free()
	await process_frame

	_check(_grant("sk_pilfer_1"), "授予顺手牵羊")
	_check(_mount_up(platform), "顺手牵羊：再次登台")
	var carried: Node = await _spawn_pickup(exit + Vector2(24, 0))
	_check(not _is_collected(carried), "道具放在路径侧边 24px 处（接触范围外）")
	_check(_toggle_platform(), "顺手牵羊：下落")
	_check(_is_collected(carried), "顺手牵羊：下落路径 40px 内的道具被自动拾取")
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	skull.set("is_elevated", false)


## 12. 制高 I/II：台上停留成型 → 附近敌人持续虚弱 → II 扩大范围并冻结虚弱者的破防计时。
func _test_high_ground() -> void:
	_check(is_equal_approx(_data("sk_high_ground", 1, "high_ground_delay"), 1.5), "制高I 数据：停留 1.5 秒成型")
	_check(is_equal_approx(_data("sk_high_ground", 1, "high_ground_radius"), 96.0)
		and is_equal_approx(_data("sk_high_ground", 2, "high_ground_radius"), 144.0), "制高 I→II 数据：96 → 144px")
	_check(is_equal_approx(_data("sk_high_ground", 2, "weaken_freezes_break"), 1.0), "制高II 数据：冻结破防计时")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台（制高用）")
	if platform == null:
		return
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	_reset_skull_state()
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(_grant("sk_high_ground_1"), "授予制高I")
	gs.set("crisis_level", CrisisLevel.default_level())
	_check(_mount_up(platform), "制高：先登台")
	_check(not bool(skull.call("is_high_ground_active")), "刚上台还没成型")
	var near: Node = _dummy(platform.global_position + Vector2(40, 0), 40.0)
	var edge: Node = _dummy(platform.global_position + Vector2(120, 0), 40.0)
	skull.call("_physics_process", 0.5)
	_check(not bool(skull.call("is_high_ground_active")), "0.5 秒时仍未成型")
	_check(is_zero_approx(float((near.get("status") as ActorStatus).weaken_time_left)), "成型前敌人不虚弱")
	skull.call("_physics_process", 1.2)
	_check(bool(skull.call("is_high_ground_active")), "停留 1.7 秒后制高成型")
	_check(float((near.get("status") as ActorStatus).weaken_time_left) > 0.0, "制高：40px 内的敌人被虚弱")
	_check(is_equal_approx(float((near.get("status") as ActorStatus).weaken_move_multiplier()),
		ActorStatus.WEAKEN_MOVE_SCALE), "虚弱真的压低了移速乘子（×%.1f）"
		% float((near.get("status") as ActorStatus).weaken_move_multiplier()))
	_check(is_zero_approx(float((edge.get("status") as ActorStatus).weaken_time_left)),
		"制高I：120px 外的敌人不在 96px 范围内")

	## II：范围扩到 144px
	_check(_grant("sk_high_ground_2"), "授予制高II")
	skull.call("_physics_process", 0.1)
	_check(float((edge.get("status") as ActorStatus).weaken_time_left) > 0.0, "制高II：120px 的敌人也进入虚弱")
	_check(float((edge.get("status") as ActorStatus).weaken_time_left) > 0.0, "制高II 持续刷新虚弱")

	## 冻结破防：虚弱期间破防计时不流逝，范围外照常流逝
	var outside: Node = _dummy(platform.global_position + Vector2(210, 0), 40.0)
	var near_status: ActorStatus = near.get("status") as ActorStatus
	var edge_status: ActorStatus = edge.get("status") as ActorStatus
	var outside_status: ActorStatus = outside.get("status") as ActorStatus
	near.call("apply_defense_break", 3)
	edge.call("apply_defense_break", 3)
	outside.call("apply_defense_break", 3)
	_check(near_status.break_frozen, "制高II：范围内敌人的破防被冻结")
	_check(edge_status.break_frozen, "制高II：144px 内的敌人同样被冻结")
	_check(not outside_status.break_frozen, "制高II：范围外的敌人不冻结")
	var near_left: float = near_status.break_time_left
	var outside_left: float = outside_status.break_time_left
	near_status.update(1.0)
	outside_status.update(1.0)
	_check(is_equal_approx(near_status.break_time_left, near_left), "虚弱期间破防计时不流逝（%.1f 秒不变）"
		% near_status.break_time_left)
	_check(outside_status.break_time_left < outside_left, "没有冻结的对照：破防照常流逝（%.1f → %.1f）"
		% [outside_left, outside_status.break_time_left])
	## 虚弱结束后恢复流逝
	near_status.weaken_time_left = 0.0
	near_status._reset_weaken()
	var recovered: float = near_status.break_time_left
	near_status.update(1.0)
	_check(near_status.break_time_left < recovered, "虚弱结束后破防重新开始流逝")

	## 离开高台：制高立刻失效
	_check(_toggle_platform(), "制高：下落")
	_check(not bool(skull.call("is_high_ground_active")), "离开高台后架台制高状态结束")
	skull.call("_physics_process", 0.016)
	_check(is_zero_approx(float(skull.get("high_ground_left"))), "停留计时归零")
	_check(float(skull.get("_suppression_left")) > 1.9, "制高II离台保留2秒压制领域")
	near.queue_free()
	edge.queue_free()
	outside.queue_free()
	await process_frame
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)


## 13. 抛物：撞到障碍物的榴弹沿表面弹开，而不是直接引爆。
func _test_parabola() -> void:
	_check(is_equal_approx(_data("sk_ricochet", 1, "grenade_bounce"), 1.0), "抛物数据：榴弹会弹开")
	skull.set("global_position", Vector2(96, 104))
	var wall: Dictionary = _find_wall(Vector2(96, 104))
	_check(not wall.is_empty(), "训练场找得到墙（抛物用）")
	if wall.is_empty():
		return
	var hit_point: Vector2 = wall["position"]
	var normal: Vector2 = wall["normal"]
	var start: Vector2 = hit_point - normal * 24.0
	_check(start.distance_to(hit_point) > 1.0, "起点在墙前 24px")
	## 负对照：没有抛物时撞墙直接引爆
	var plain: Node = _flying_grenade(start, normal)
	plain.call("_physics_process", 0.2)
	_check(bool(plain.get("_detonated")), "没有抛物：榴弹撞墙直接引爆")
	## 抛物：弹开、方向反向、不引爆
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(_grant("sk_ricochet_1"), "授予抛物")
	gs.set("crisis_level", CrisisLevel.default_level())
	var bounced: Node = _flying_grenade(start, normal)
	var before_direction: Vector2 = bounced.get("direction")
	bounced.call("_physics_process", 0.2)
	_check(not bool(bounced.get("_detonated")), "抛物：撞墙不引爆")
	_check(int(bounced.get("_bounces")) >= 1, "抛物：确实弹开了（%d 次）" % int(bounced.get("_bounces")))
	var after_direction: Vector2 = bounced.get("direction")
	_check(after_direction.dot(normal) < 0.0, "抛物：弹开后朝墙外飞（速度方向与法线同侧）")
	_check(after_direction.dot(before_direction) < 0.9, "抛物：方向真的被反射了（%.2f）"
		% after_direction.dot(before_direction))
	if is_instance_valid(plain):
		plain.queue_free()
	if is_instance_valid(bounced):
		bounced.queue_free()
	await process_frame


## 14. 机动贝塔：向准心附近的高台发射钩爪，把自己拉过去登台。
func _test_hook() -> void:
	_check(is_equal_approx(_data("sk_mobility_beta", 1, "hook_range"), 220.0), "机动贝塔数据：钩爪射程 220px")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台（钩爪用）")
	if platform == null:
		return
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	_reset_skull_state()
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	skull.set("global_position", platform.global_position + Vector2(0, 120))
	skull.set("grenade_aim", platform.global_position)
	## 负对照：没有机动贝塔时够不着就是够不着
	_check(not bool(skull.call("request_platform_toggle")), "没有机动贝塔时够不着的高台按不出钩爪")
	_check(is_zero_approx(float(skull.get("_hook_left"))), "没有机动贝塔时不进入钩爪状态")

	_check(_grant("sk_mobility_beta_1"), "授予机动贝塔")
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	var from: Vector2 = skull.get("global_position")
	_check(bool(skull.call("request_platform_toggle")), "机动贝塔：够不着时按空格射出钩爪")
	_check(float(skull.get("_hook_left")) > 0.0, "进入钩爪拉拽状态")
	_check(not bool(skull.get("is_elevated")), "拉拽途中还没上台")
	_check(_hook_line_count() == 1, "钩爪有一条真实连线（Line2D）")
	skull.call("_physics_process", 0.09)
	var mid: Vector2 = skull.get("global_position")
	_check(mid.distance_to(from) > 1.0 and mid.distance_to(platform.global_position) > 1.0,
		"拉拽途中位于起点与高台之间（%.1fpx）" % mid.distance_to(from))
	skull.call("_physics_process", 0.1)
	_check(bool(skull.get("is_elevated")), "钩爪拉到位后自动登台")
	_check(skull.get("platform") == platform, "占用的是瞄的那个高台")
	_check((skull.get("global_position") as Vector2).distance_to(platform.global_position) < 1.0,
		"最终站在高台上")
	_check(_hook_line_count() == 0, "到位后释放钩爪连线")

	## 射程之外不触发
	_check(_toggle_platform(), "钩爪测试：先回到地面")
	skull.set("global_position", platform.global_position + Vector2(0, 300))
	skull.set("grenade_aim", platform.global_position + Vector2(0, 900))
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	_check(not bool(skull.call("request_platform_toggle")), "目标超出钩爪射程时不触发")
	_check(is_zero_approx(float(skull.get("_hook_left"))), "射程外不进入钩爪状态")


## 15. 猎场 I/II：高台击杀形成聚拢区，II 级到期自动拾取。
func _test_hunting_ground() -> void:
	_check(is_equal_approx(_data("sk_hunting_ground", 1, "hunt_ground_radius"), 64.0)
		and is_equal_approx(_data("sk_hunting_ground", 2, "hunt_ground_radius"), 96.0),
		"猎场 I→II 数据：64 → 96px")
	_check(is_equal_approx(_data("sk_hunting_ground", 1, "hunt_ground_seconds"), 3.0)
		and is_equal_approx(_data("sk_hunting_ground", 2, "hunt_ground_seconds"), 5.0),
		"猎场 I→II 数据：3 → 5 秒")
	_check(is_equal_approx(_data("sk_hunting_ground", 2, "hunt_ground_auto_collect"), 1.0),
		"猎场II 数据：到期自动拾取")
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	_reset_skull_state()
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)

	## 基线：站在地面击杀不会形成猎场
	skull.set("global_position", Vector2(96, 118))
	var ground_victim: Node = _dummy(Vector2(96, 140), 1.0)
	skull.call("_attack_enemy", ground_victim)
	await process_frame
	await process_frame
	_check(_live_hunt_grounds().is_empty(), "地面击杀不生成猎场")
	ground_victim.queue_free()

	## 猎场I：高台击杀生成聚拢区
	_check(_grant("sk_hunting_ground_1"), "授予猎场I")
	var platform: Node2D = _platform() as Node2D
	_check(platform != null, "训练场有真实高台（猎场用）")
	if platform == null:
		return
	_check(_mount_up(platform), "猎场：登台")
	var spot: Vector2 = platform.global_position + Vector2(60, 0)
	var victim: Node = _dummy(spot, 1.0)
	skull.call("_attack_enemy", victim)
	await process_frame
	await process_frame
	var grounds: Array[Node] = _live_hunt_grounds()
	_check(grounds.size() == 1, "高台击杀生成 1 个猎场（实际 %d）" % grounds.size())
	if grounds.is_empty():
		return
	var ground: Node = grounds[0]
	_check((ground.get("global_position") as Vector2).distance_to(spot) < 1.0, "猎场落在敌人的死亡位置")
	_check(is_equal_approx(float(ground.get("radius")), 64.0), "猎场I 半径 64px")
	_check(is_equal_approx(float(ground.get("duration")), 3.0), "猎场I 持续 3 秒")
	_check(not bool(ground.get("auto_collect")), "猎场I 不会自动拾取")

	## 聚拢：范围内的道具被拉向中心
	var dragged: Node = await _spawn_pickup(spot + Vector2(40, 0))
	_check(not _is_collected(dragged), "道具落在猎场里且没有被直接捡走")
	ground.call("_physics_process", 0.2)
	var pulled: float = 40.0 - (dragged.get("global_position") as Vector2).distance_to(spot)
	_check(pulled > 0.0, "猎场把范围内的道具朝中心拉（%.1fpx）" % pulled)
	## 对照：猎场 I 到期不会自动拾取
	var kept: Node = await _spawn_pickup(spot + Vector2(30, 0))
	ground.call("_physics_process", 3.5)
	_check(_is_collected(ground), "猎场到期自己消失")
	_check(not _is_collected(kept), "猎场I 到期不会自动拾取残余道具")

	## 猎场II：更大更久，到期自动拾取
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	_check(_grant("sk_hunting_ground_2"), "授予猎场II")
	gs.set("crisis_level", CrisisLevel.default_level())
	var second: Node = _dummy(spot + Vector2(0, 24), 1.0)
	skull.call("_attack_enemy", second)
	await process_frame
	await process_frame
	var wide_grounds: Array[Node] = _live_hunt_grounds()
	_check(wide_grounds.size() == 1, "猎场II 同样生成聚拢区（实际 %d）" % wide_grounds.size())
	if wide_grounds.is_empty():
		return
	var wide: Node = wide_grounds[0]
	_check(is_equal_approx(float(wide.get("radius")), 96.0), "猎场II 半径 96px")
	_check(is_equal_approx(float(wide.get("duration")), 5.0), "猎场II 持续 5 秒")
	_check(bool(wide.get("auto_collect")), "猎场II 打开自动拾取")
	var loot: Node = await _spawn_pickup((wide.get("global_position") as Vector2) + Vector2(50, 0))
	_check(not _is_collected(loot), "道具落在猎场II 里")
	wide.call("_physics_process", 6.0)
	_check(_is_collected(loot), "猎场II 到期把剩下的道具自动捡走")
	_check(_is_collected(wide), "猎场II 到期自己消失")

	## 收尾：回到地面
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)
	if bool(skull.get("is_elevated")):
		_toggle_platform()
	await _clear_pickups()
	skull.set("mount_cooldown", 0.0)
	skull.set("_transition_left", 0.0)


## 收尾：停音频、打印统计并按失败数决定退出码。
func _finish() -> void:
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("SKULL_EFFECTS_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
