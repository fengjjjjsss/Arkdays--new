## ===== 角色系列效果扩充专项：揭瓦/交接/佣兵、看破/超会心/奇兵/挑战者、瞬爆/重炮/重刃/优势枪位/感召 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_character_effect_expansion.gd
##
## 用三人训练场的真实 W / 弑君者 / 碎骨与两座真实高台，正式入口驱动；掷骰全部注入固定边界值。
## 注意：--script 模式先于 autoload 编译本文件，所以角色/敌人一律用 Node + get/set/call 访问。
extends SceneTree

const STEP: float = 1.0 / 60.0 ## 固定帧长

var _checks: int = 0 ## 断言总数
var _failures: int = 0 ## 失败数
var _gs: Node = null ## GameState autoload
var _room: Node2D = null ## 训练场
var _w: Node2D = null ## W
var _ks: Node2D = null ## 弑君者
var _skull: Node2D = null ## 碎骨
var _members: Array = [] ## 全部队员
var _a: Node2D = null ## 高台A
var _b: Node2D = null ## 高台B

## autoload 就绪后载入训练场。
func _initialize() -> void:
	call_deferred("_run")

## 断言计数；失败用 push_error 让执行器识别。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("EFFECT_EXPANSION_FAIL: " + label)

## 停止房间、AI 与全部角色自动帧。
func _freeze() -> void:
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _members:
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
		actor.set("is_controlled", false)
		actor.set("ai_allow_melee", false)
		actor.set("max_hp", 99)
		actor.set("current_hp", 99.0)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)

## 训练场两座高台（按与原点距离排序固定 A/B）。
func _platforms() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node: Node in _room.find_children("*", "StaticBody2D", true, false):
		if node.has_method("try_mount"):
			result.append(node as Node2D)
	result.sort_custom(func(left: Node2D, right: Node2D) -> bool: return left.global_position.length() < right.global_position.length())
	return result

## 逐帧推进指定角色。
func _step(actor: Node2D, seconds: float) -> void:
	for frame: int in range(int(round(seconds / STEP))):
		actor.call("_physics_process", STEP)

## 候选 effect_id。
func _ids(request: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for row: Variant in EffectPoolEngine.candidate_weights(request):
		result.append(str((row as Dictionary)["effect_id"]))
	return result

## 生成真实敌人（手动推进，不自行移动）。
func _spawn(point: Vector2) -> Node2D:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	enemy.set("max_hp", 999)
	enemy.set("current_hp", 999.0)
	return enemy

## 数据、前置与第四层资格。
func _data() -> void:
	_check(EffectCatalog.levels_of("w_rooftop") == [1, 2, 3] and EffectCatalog.levels_of("w_handoff") == [1] and EffectCatalog.levels_of("w_mercenary") == [1], "W 三条系列 5 级")
	_check(EffectCatalog.levels_of("ks_insight") == [1, 2, 3] and EffectCatalog.levels_of("ks_overcrit") == [1, 2, 3] and EffectCatalog.levels_of("ks_raiders") == [1, 2] and EffectCatalog.levels_of("ks_challenger") == [1], "弑君者四条系列 9 级")
	_check(EffectCatalog.levels_of("sk_flashburst") == [1, 2] and EffectCatalog.levels_of("sk_heavy_shell") == [1] and EffectCatalog.levels_of("sk_heavy_blade") == [1] and EffectCatalog.levels_of("sk_vantage") == [1] and EffectCatalog.levels_of("sk_rally") == [1, 2], "碎骨五条系列 7 级")
	_check(int(EffectCatalog.rarity("w_rooftop", 3)) == 3 and int(EffectCatalog.rarity("ks_raiders", 1)) == 2 and int(EffectCatalog.rarity("sk_rally", 2)) == 4, "建议稀有度")
	var none: Dictionary = {"stage": "final", "chapter": 4, "pool_type": "build", "unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": {}}
	var ids: Array[String] = _ids(none)
	_check(not ids.has("w_rooftop_1") and not ids.has("w_handoff_1") and not ids.has("w_mercenary_1") and not ids.has("ks_raiders_1") and not ids.has("sk_heavy_shell_1") and not ids.has("sk_heavy_blade_1"), "跨系列前置未满足时不进候选")
	_check(ids.has("ks_insight_1") and ids.has("sk_flashburst_1") and ids.has("sk_vantage_1") and ids.has("sk_rally_1") and not ids.has("ks_insight_2"), "无前置系列 I 级可抽、II 需 I")
	var owned: Dictionary = {"w": {"w_surprise": 1, "w_compatriots": 1, "w_rooftop": 1}, "kingslayer": {"ks_usurp": 1}, "skull": {"sk_flashburst": 1}}
	var king_only: Dictionary = none.duplicate(true)
	king_only["unlocked"] = {"w": false, "kingslayer": true, "skull": false}
	_check(_ids(king_only).has("sk_long_blade_1"), "只有弑君者解锁时长刃可抽")
	var skull_only: Dictionary = none.duplicate(true)
	skull_only["unlocked"] = {"w": false, "kingslayer": false, "skull": true}
	_check(not _ids(skull_only).has("sk_long_blade_1"), "只有碎骨解锁时不能抽取长刃")
	var ready: Dictionary = none.duplicate(true)
	ready["role_effects"] = owned
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	ids = _ids(ready)
	_gs.set("crisis_level", CrisisLevel.default_level())
	_check(ids.has("w_rooftop_2") and ids.has("w_handoff_1") and ids.has("w_mercenary_1") and ids.has("ks_raiders_1") and ids.has("sk_heavy_shell_1") and ids.has("sk_heavy_blade_1"), "前置满足后进入候选")
	var early: Dictionary = ready.duplicate(true)
	early["chapter"] = 3
	ids = _ids(early)
	_check(not ids.has("w_mercenary_1") and not ids.has("ks_raiders_1") and not ids.has("sk_rally_1") and ids.has("w_handoff_1"), "佣兵/奇兵/感召第四层起投放，final 阶段不能代替章节")

## 看破/超会心/挑战者：统一暴击读取链，不另掷骰。
func _kingslayer() -> void:
	_check(is_equal_approx(CombatRules.crit_chance("kingslayer", float(_gs.call("get_crit_chance_bonus", "kingslayer"))), 0.05), "基础暴击率 5%")
	_gs.call("grant_effect", "ks_insight_1")
	_gs.call("grant_effect", "ks_insight_2")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_gs.call("grant_effect", "ks_insight_3")
	_gs.set("crisis_level", CrisisLevel.default_level())
	_gs.call("grant_effect", "ks_overcrit_1")
	_gs.call("grant_effect", "ks_overcrit_2")
	_gs.call("grant_effect", "ks_overcrit_3")
	_check(is_equal_approx(CombatRules.crit_chance("kingslayer", float(_gs.call("get_crit_chance_bonus", "kingslayer"))), 0.25), "看破III 最终 25%（覆盖式，不累加各级）")
	_check(is_equal_approx(CombatRules.crit_damage("kingslayer", float(_gs.call("get_crit_damage_bonus", "kingslayer"))), 1.35), "超会心III 最终 1.35 倍")
	_check(is_zero_approx(float(_gs.call("get_crit_chance_bonus", "skull"))), "看破只属于弑君者")
	_gs.call("grant_effect", "ks_challenger_1")
	var base_attack: float = float(_ks.call("get_attack_damage"))
	_check(not bool(_gs.call("challenger_active")), "未结束一阶段时挑战者不生效")
	var boss: Node2D = _spawn(Vector2(-900, -900))
	var boss_two: Node2D = _spawn(Vector2(-950, -900))
	_gs.call("note_leader_phase_one_ended", boss)
	_gs.call("note_leader_phase_one_ended", boss)
	_gs.call("note_leader_phase_one_ended", boss_two)
	_check(bool(_gs.call("challenger_active")) and is_equal_approx(float(_ks.call("get_attack_damage")), base_attack + 1.0), "一阶段结束后攻击+1，多次/多Boss只一份")
	_check(is_equal_approx(CombatRules.crit_chance("kingslayer", float(_gs.call("get_crit_chance_bonus", "kingslayer"))), 0.35), "挑战者暴击率+10个百分点")
	boss.free()
	_check(bool(_gs.call("challenger_active")), "另一登记Boss仍在场时保持")
	boss_two.set("is_dead", true)
	_check(not bool(_gs.call("challenger_active")) and is_equal_approx(float(_ks.call("get_attack_damage")), base_attack), "Boss死亡/离场即清理")
	boss_two.free()

## 瞬爆/重炮/重刃：固定边界掷骰。
func _skull_crits() -> void:
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.0)
	_check(not bool((_skull.call("flashburst_crit") as Dictionary)["is_crit"]), "无瞬爆时碎骨不会暴击")
	_gs.call("grant_effect", "sk_flashburst_1")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.099)
	var crit: Dictionary = _skull.call("flashburst_crit")
	_check(bool(crit["is_crit"]) and is_equal_approx(float(crit["multiplier"]), 1.10), "瞬爆I 10% 边界内暴击，倍率 1.10")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.10)
	_check(not bool((_skull.call("flashburst_crit") as Dictionary)["is_crit"]), "瞬爆I 10% 边界外不暴击")
	_gs.call("grant_effect", "sk_flashburst_2")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.149)
	crit = _skull.call("flashburst_crit")
	_check(bool(crit["is_crit"]) and is_equal_approx(float(crit["multiplier"]), 1.20), "瞬爆II 15%、1.20 倍")
	## 榴弹：生成时定暴击，重炮在入树前把半径乘1.25
	_gs.call("grant_effect", "sk_heavy_shell_1")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.0)
	var strong: Node = _skull.call("_spawn_grenade", _skull.global_position + Vector2(40, 0), Vector2.ZERO, true, 10.0, false)
	_check(bool(strong.get("is_crit")) and is_equal_approx(float(strong.get("damage")), 12.0) and is_equal_approx(float(strong.get("blast_radius")), 40.0), "暴击榴弹伤害×1.2、半径32×1.25=40")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.99)
	var plain: Node = _skull.call("_spawn_grenade", _skull.global_position + Vector2(40, 0), Vector2.ZERO, true, 10.0, false)
	_check(not bool(plain.get("is_crit")) and is_equal_approx(float(plain.get("blast_radius")), 32.0), "非暴击榴弹不扩大")
	strong.free()
	plain.free()
	## 刺刀暴击：重刃击退+1秒晕眩；非暴击不触发
	_gs.call("grant_effect", "sk_heavy_blade_1")
	var target: Node2D = _spawn(_skull.global_position + Vector2(20, 0))
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.99)
	_skull.call("_attack_enemy", target)
	_check(not bool(target.call("is_stunned")) and int(_skull.get("heavy_blade_triggers")) == 0, "非暴击刺刀不触发重刃")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.0)
	var hp_before: float = float(target.get("current_hp"))
	_skull.call("_attack_enemy", target)
	_check(bool(target.call("is_stunned")) and int(_skull.get("heavy_blade_triggers")) == 1 and float(target.get("current_hp")) < hp_before, "暴击刺刀命中：晕眩并计一次重刃")
	var stun_left: float = float((target.get("status") as RefCounted).get("stun_time_left"))
	_check(stun_left > 0.9 and stun_left <= 1.0001, "重刃晕眩 1 秒（%.2f）" % stun_left)
	target.free()
	_skull.set("flashburst_crit_roll_source", Callable())

## 优势枪位：放行矩形只覆盖内部区域，地图外圈仍阻挡；地面子弹不受影响。
func _vantage() -> void:
	var rect: Rect2 = _skull.call("vantage_pass_rect")
	_check(rect.has_area(), "训练场得到内部放行区域")
	var bullet: Node = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	bullet.set("obstacle_pass_rect", rect)
	_check(bool(bullet.call("_passes_obstacle", rect.get_center())) and not bool(bullet.call("_passes_obstacle", rect.position - Vector2(4, 4))), "内部障碍放行、边界外圈阻挡")
	bullet.set("obstacle_pass_rect", Rect2())
	_check(not bool(bullet.call("_passes_obstacle", rect.get_center())), "未设置时保持旧行为")
	bullet.free()

## 佣兵/奇兵/感召：抽签人数与成员加成。
func _reinforcements() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var rounds: Array = ReinforcementCatalog.roll_round(rng)
	_check(rounds.size() == 1 and (rounds[0]["roster"] as Array).size() == 3, "无效果时默认支援3人")
	_gs.call("grant_effect", "sk_rally_1")
	rounds = ReinforcementCatalog.roll_round(rng)
	_check((rounds[0]["roster"] as Array).size() == 4, "感召I 默认队+1")
	_gs.call("grant_effect", "sk_rally_2")
	rounds = ReinforcementCatalog.roll_round(rng)
	_check((rounds[0]["roster"] as Array).size() == 4, "感召II 人数维持+1")
	_check(ReinforcementCatalog.is_reunion_template("support_reunion") and ReinforcementCatalog.is_reunion_template("c5_support_shield") and not ReinforcementCatalog.is_reunion_template("support_compatriots") and not ReinforcementCatalog.is_reunion_template("support_usurp"), "感召只认整合运动队")
	var rally: Dictionary = ReinforcementCatalog.member_bonus("support_placeholder", "support_placeholder")
	_check(is_equal_approx(float(rally["hp"]), 5.0) and is_equal_approx(float(rally["speed"]), 0.1), "感召II 每人+5生命、+10%移速")
	_check(is_zero_approx(float(ReinforcementCatalog.member_bonus("support_usurp", "support_raider")["hp"])), "夺冕队不吃感召")
	_gs.call("grant_effect", "w_compatriots_1")
	_gs.call("grant_effect", "w_mercenary_1")
	var expectations: Array = [[0, 0.0, 0.0], [1, 0.1, 0.0025], [50, 5.0, 0.125], [100, 10.0, 0.25], [150, 10.0, 0.25]]
	for row: Array in expectations:
		_gs.set("originium_ingots", int(row[0]))
		var bonus: Dictionary = ReinforcementCatalog.member_bonus("support_compatriots", "support_sarkaz_blade")
		_check(is_equal_approx(float(bonus["hp"]), float(row[1])) and is_equal_approx(float(bonus["speed"]), float(row[2])), "佣兵 %d 锭 → +%.2f 生命 / +%.4f 移速" % [int(row[0]), float(row[1]), float(row[2])])
	_check(is_zero_approx(float(ReinforcementCatalog.member_bonus("support_usurp", "support_raider")["speed"])), "佣兵只覆盖萨卡兹支援单位")
	_gs.set("originium_ingots", 0)
	_check(is_zero_approx(ReinforcementCatalog.entry_stealth_seconds("support_usurp")), "未持有奇兵无入场隐匿")
	_gs.call("grant_effect", "ks_usurp_1")
	_gs.call("grant_effect", "ks_raiders_1")
	_check(is_equal_approx(ReinforcementCatalog.entry_stealth_seconds("support_usurp"), 8.0) and is_zero_approx(ReinforcementCatalog.entry_stealth_seconds("support_compatriots")), "奇兵I 夺冕队8秒，其他队伍不获得")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_gs.call("grant_effect", "ks_raiders_2")
	_gs.set("crisis_level", CrisisLevel.default_level())
	_check(is_equal_approx(ReinforcementCatalog.entry_stealth_seconds("support_usurp"), 16.0), "奇兵II 16秒")

## 平衡调参：碎骨基础储存/充能/防御/榴弹、感召覆盖余烬行军、长刃与白色引线。
func _demo_tuning() -> void:
	_check(int(_gs.call("get_skill_capacity", "skull")) == 3 and int(_gs.call("get_skill_capacity", "skullshatterer")) == 3 and int(_gs.call("get_skill_capacity", "w")) == 2, "碎骨初始技能储存3，W不变")
	_check(is_equal_approx(float(_skull.call("_grenade_recharge_interval")), 5.0), "碎骨榴弹基础充能4.5秒，重炮I 再加0.5秒")
	var was_elevated: bool = bool(_skull.get("is_elevated"))
	_skull.set("is_elevated", true)
	var platform_defense: float = float(_skull.call("get_defense"))
	_skull.set("is_elevated", false)
	var ground_defense: float = float(_skull.call("get_defense"))
	_skull.set("is_elevated", was_elevated)
	_check(is_equal_approx(platform_defense, 1.0) and is_equal_approx(ground_defense, 1.0), "碎骨高台与地面初始防御均为1")
	_skull.set("flashburst_crit_roll_source", func() -> float: return 0.99)
	var grenade: Node = _skull.call("_spawn_grenade", _skull.global_position + Vector2(40, 0), Vector2.ZERO, true, -1.0, false)
	_check(is_equal_approx(float(grenade.get("damage")), 4.0), "榴弹基础8×0.5=4（%.2f）" % float(grenade.get("damage")))
	grenade.free()
	_skull.set("flashburst_crit_roll_source", Callable())
	## 感召：余烬行军小队同样+1人并获得成员加成。
	_gs.call("grant_effect", "sk_reunion_1")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var reunion_roster: Array = []
	for attempt: int in range(400):
		for squad: Dictionary in ReinforcementCatalog.roll_round(rng):
			if str(squad["template"]) == "support_reunion" and reunion_roster.is_empty():
				reunion_roster = squad["roster"] as Array
		if not reunion_roster.is_empty():
			break
	_check(reunion_roster.size() == 4, "感召：余烬行军I 3人+1（%d）" % reunion_roster.size())
	var reunion_bonus: Dictionary = ReinforcementCatalog.member_bonus("support_reunion", "support_soldier")
	_check(is_equal_approx(float(reunion_bonus["hp"]), 5.0) and is_equal_approx(float(reunion_bonus["speed"]), 0.1), "感召II 余烬行军成员+5生命、+10%移速")
	_check(is_equal_approx(EffectCatalog.stat("sk_reunion", 1, "support_proc_chance"), 0.33) and is_equal_approx(EffectCatalog.stat("w_compatriots", 1, "support_proc_chance"), 0.33) and is_equal_approx(EffectCatalog.stat("ks_usurp", 1, "support_proc_chance"), 0.33), "三支特殊小队统一33%")
	## 长刃维持原效果ID与参数，由弑君者的真实刀距、起手间隔和AI共同读取。
	var base_radius: float = float(_ks.call("get_attack_radius"))
	var base_cooldown: float = float(_ks.call("get_attack_interval"))
	var skull_radius: float = float(_skull.call("get_attack_radius"))
	var skull_cooldown: float = float(_skull.call("_melee_cooldown"))
	var expected_radius: Array = [1.1, 1.2, 1.4]
	var expected_penalty: Array = [0.05, 0.08, 0.12]
	_check(str(EffectCatalog.series_row("sk_long_blade").get("character")) == "kingslayer", "稳定长刃ID归属于弑君者")
	for level: int in range(1, 4):
		_check(bool(_gs.call("grant_effect", "sk_long_blade_%d" % level)), "授予长刃%d" % level)
		_check(int(_gs.call("get_effect_level", "kingslayer", "sk_long_blade")) == level and int(_gs.call("get_effect_level", "skull", "sk_long_blade")) == 0, "长刃%d写入弑君者桶" % level)
		_check(is_equal_approx(float(_ks.call("get_attack_radius")), base_radius * float(expected_radius[level - 1])), "长刃%d 匕首距离×%.1f" % [level, float(expected_radius[level - 1])])
		_check(is_equal_approx(float(_ks.call("get_attack_interval")), base_cooldown / (1.0 - float(expected_penalty[level - 1]))), "长刃%d 攻速略降" % level)
		_check(is_equal_approx(float(_skull.call("get_attack_radius")), skull_radius) and is_equal_approx(float(_skull.call("_melee_cooldown")), skull_cooldown), "长刃%d不影响碎骨" % level)
	_check(bool(_gs.call("has_effect", "kingslayer", "long_blade")) and not bool(_gs.call("has_effect", "skull", "long_blade")), "稳定ID的角色短名查询归属正确")
	_check(is_equal_approx(float(_gs.call("get_role_series_stat", "kingslayer", "long_blade", "blade_range_bonus")), 0.4), "角色短名数值查询命中旧ID")
	_ks.set("attack_override", 1)
	_check(is_equal_approx(float(_ks.call("get_attack_interval")), base_cooldown / 1.35 / 0.88), "刀圈攻速同样承担长刃代价")
	_ks.set("attack_override", 0)
	## 夹具注意：_freeze() 关掉了所有 AI 的物理处理，而 SquadAIBase._target 只在 _prepare 首帧才绑定，
	## 所以这里按 target_body 认人并显式补一次绑定，避免把"夹具没跑过一帧"误报成"AI 刀距不对"。
	var king_ai: Node = null
	for ai: Node in _room.get("_ais"):
		var bound: Node = ai.get("target_body") as Node
		if bound == null:
			bound = ai.get("_target") as Node
		if bound == _ks and ai.has_method("_attack_radius"):
			king_ai = ai
	if king_ai != null and king_ai.get("_target") == null:
		king_ai.call("_prepare", 0.0)
	var ai_radius: float = float(king_ai.call("_attack_radius")) if king_ai != null and king_ai.get("_target") != null else -1.0
	_check(king_ai != null and is_equal_approx(ai_radius, float(_ks.call("get_attack_radius"))), "弑君者AI使用强化后的实际攻击距离（AI绑定=%s AI刀距=%.2f 角色刀距=%.2f）" % [str(king_ai != null), ai_radius, float(_ks.call("get_attack_radius"))])
	var extended: Vector2 = Vector2(base_radius + 11.0, 0.0)
	_ks.set("_attack_dir", Vector2.RIGHT)
	_check(bool(_ks.call("_attack_contains", extended, 0.0)), "长刃III的真实刀扇包含新增距离")
	var target: Node2D = _spawn(_ks.global_position + extended)
	_ks.set("is_controlled", true)
	var hp_before: float = float(target.get("current_hp"))
	_ks.call("_resolve_slash")
	_check(float(target.get("current_hp")) < hp_before, "长刃新增范围内真实命中敌人")
	_ks.set("is_controlled", false)
	target.free()
	_ks.set("sprint_time_left", 1.0)
	_check(is_equal_approx(float(_ks.call("get_attack_radius")), float(_ks.get("sprint_range")) * 1.4), "长刃随疾跑形态的刀距扩展")
	_ks.set("attack_override", 2)
	_check(is_equal_approx(float(_ks.call("get_attack_radius")), float(_ks.get("sprint_range")) * 2.8), "长刃与突刺范围一致叠加")
	_ks.set("attack_override", 0)
	_ks.set("sprint_time_left", 0.0)
	## 白色引线：真实投放入口下盒子开启时间3→2秒。
	_gs.set("w_bomb_unlocked", true)
	_gs.call("grant_effect", "w_surprise_1")
	_check(bool(_gs.call("grant_effect", "w_white_fuse_1")), "授予白色引线")
	_w.set("bomb_cells", 2)
	var before: Array[Node] = _room.get_children()
	_check(bool(_w.call("try_place_time_bomb")), "白色引线：W正常投放盒子")
	var placed: Node = null
	for child: Node in _room.get_children():
		if not before.has(child) and child.get("fuse_hits_required") != null:
			placed = child
	_check(placed != null and is_equal_approx(float(placed.get("fuse")), 2.0), "白色引线：盒子爆炸时间-1秒")
	if placed != null:
		placed.free()

## W 登台：走到高台旁用正式入口并推进到动作完成。
func _w_mount(target: Node2D) -> bool:
	_w.set("mount_cooldown", 0.0)
	_w.set("_transition_left", 0.0)
	_w.global_position = target.global_position + Vector2(0, 20)
	var ok: bool = bool(_w.call("request_w_platform_toggle"))
	_step(_w, 0.32)
	return ok and bool(_w.get("is_elevated")) and _w.get("platform") == target

## 揭瓦 I~III。
func _rooftop() -> void:
	_w.set("is_controlled", true)
	_w.global_position = _a.global_position + Vector2(0, 20)
	_check(not bool(_w.call("request_w_platform_toggle")) and not bool(_w.get("is_elevated")), "无揭瓦不能登台")
	_gs.call("grant_effect", "w_surprise_1")
	_gs.call("grant_effect", "w_rooftop_1")
	_check(_w_mount(_a), "揭瓦I 登上高台")
	var expected_cd: float = 8.0 * float(_gs.call("platform_cooldown_multiplier", "w"))
	_check(absf(float(_w.get("mount_cooldown")) - expected_cd) < 0.05, "完成动作后进入8秒冷却（%.2f）" % float(_w.get("mount_cooldown")))
	## WASD 只移动准心
	var body: Vector2 = _w.global_position
	var aim_before: Vector2 = _w.get("w_box_aim")
	Input.action_press("move_right")
	_step(_w, 0.5)
	Input.action_release("move_right")
	_check(_w.global_position.is_equal_approx(body) and (_w.get("w_box_aim") as Vector2).x > aim_before.x + 30.0, "台上WASD只移动准心，身体不动")
	## E 向准心投放（准心挪到合法地面）
	var aim: Vector2 = Vector2.ZERO
	for radius: float in [40.0, 56.0, 72.0, 90.0]:
		for index: int in range(16):
			var point: Vector2 = body + Vector2.RIGHT.rotated(TAU * float(index) / 16.0) * radius
			if aim == Vector2.ZERO and bool(_w.call("_valid_drop_floor", point)):
				aim = point
	_w.set("w_box_aim", aim)
	_w.set("bomb_cells", 2)
	_check(bool(_w.call("try_place_time_bomb")) and int(_w.get("bomb_cells")) == 1, "台上E消耗一格盒子")
	var placed: bool = false
	for node: Node in get_nodes_in_group(&"w_time_bomb"):
		placed = placed or (node as Node2D).global_position.is_equal_approx(aim)
		node.free()
	_check(placed, "盒子落在准心")
	_check(_w.get("platform") == _a and (_a.get("occupant") as WeakRef).get_ref() == _w, "高台单人占位记录为W")
	## 揭瓦II 闪避：只掷一次，成功不扣血盾
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_gs.call("grant_effect", "w_rooftop_2")
	_gs.set("crisis_level", CrisisLevel.default_level())
	_w.set("rooftop_roll_source", func() -> float: return 0.24)
	var hp: float = float(_w.get("current_hp"))
	_w.call("take_damage", 2.0)
	_check(is_equal_approx(float(_w.get("current_hp")), hp) and int(_w.get("rooftop_dodges")) == 1, "25% 边界内闪避，不掉血")
	_w.set("rooftop_roll_source", func() -> float: return 0.25)
	_w.call("take_damage", 2.0)
	_check(float(_w.get("current_hp")) < hp and int(_w.get("rooftop_dodges")) == 1, "边界外照常受伤")
	_w.set("is_invincible", false)
	_w.set("invincible_time_left", 0.0)
	_w.set("current_hp", 99.0)
	## 揭瓦III 隐匿
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	_gs.set("crisis_level", CrisisLevel.max_level())
	_gs.call("grant_effect", "w_rooftop_3")
	_gs.set("crisis_level", CrisisLevel.default_level())
	_ks.global_position = _w.global_position + Vector2(40, 0)
	_skull.global_position = _w.global_position + Vector2(-40, 0)
	_step(_w, STEP * 2.0)
	_check(bool(_w.get("rooftop_stealth_active")) and bool((_w.get("status") as RefCounted).call("is_stealthed")), "两名队友在6身位内：台上W隐匿")
	_ks.global_position = _w.global_position + Vector2(97, 0)
	_step(_w, STEP)
	_check(not bool(_w.get("rooftop_stealth_active")) and not bool((_w.get("status") as RefCounted).call("is_stealthed")), "队友离开范围立即失效")
	_ks.global_position = _w.global_position + Vector2(40, 0)
	_step(_w, 1.0)
	_check(not bool(_w.get("rooftop_stealth_active")), "5秒等待内不能每帧重加")
	_step(_w, 4.2)
	_check(bool(_w.get("rooftop_stealth_active")), "等待结束后重新生效")
	_w.set("rooftop_roll_source", func() -> float: return 0.99)
	_w.call("take_damage", 1.0)
	_step(_w, STEP)
	_check(not bool(_w.get("rooftop_stealth_active")) and float(_w.get("rooftop_stealth_wait")) > 4.5, "受伤破隐后开始5秒等待")
	_w.set("is_invincible", false)
	_w.set("invincible_time_left", 0.0)
	_w.set("current_hp", 99.0)
	## 成功上下台刷新等待
	_w.set("mount_cooldown", 0.0)
	_check(bool(_w.call("request_w_platform_toggle")) and not bool(_w.get("is_elevated")), "空格下台")
	_step(_w, 0.22)
	_check(is_zero_approx(float(_w.get("rooftop_stealth_wait"))) and _a.get("occupant") == null, "下台完成刷新等待并释放占位")
	_ks.global_position = Vector2(-2000, -2000)
	_skull.global_position = Vector2(-2100, -2000)
	## 倒地释放
	_check(_w_mount(_a), "再次登台")
	_w.call("force_down")
	_check(not bool(_w.get("is_elevated")) and _a.get("occupant") == null, "倒地释放高台")
	_w.call("revive")
	_w.set("current_hp", 99.0)

## 交接：只开W冷却，碎骨保留原冷却；失败不半交换。
func _handoff() -> void:
	_gs.call("grant_effect", "w_handoff_1")
	_w.set("is_controlled", true)
	_check(_w_mount(_a), "W 登上A")
	_skull.global_position = _a.global_position + Vector2(20, 0)
	_skull.set("mount_cooldown", 3.0)
	_w.set("mount_cooldown", 0.0)
	var skull_ground: Vector2 = _skull.global_position
	_check(bool(_w.call("request_w_platform_toggle")) and int(_w.get("handoff_count")) == 1, "主控W空格交接")
	_check(bool(_skull.get("is_elevated")) and _skull.get("platform") == _a and (_a.get("occupant") as WeakRef).get_ref() == _skull, "碎骨换上A并占位")
	_check(not bool(_w.get("is_elevated")) and _w.global_position.is_equal_approx(skull_ground), "W 落到碎骨原位置")
	_step(_w, 0.22)
	_step(_skull, 0.32)
	_check(float(_w.get("mount_cooldown")) > 7.0, "W 进入上下台冷却")
	_check(float(_skull.get("mount_cooldown")) < 3.0 and float(_skull.get("mount_cooldown")) > 2.0, "碎骨保留原剩余冷却（%.2f），不刷新为8秒" % float(_skull.get("mount_cooldown")))
	## 反向：碎骨在台上、W在地面
	_w.set("mount_cooldown", 0.0)
	_w.global_position = _a.global_position + Vector2(0, 20)
	var w_ground: Vector2 = _w.global_position
	_check(bool(_w.call("request_w_platform_toggle")) and bool(_w.get("is_elevated")) and not bool(_skull.get("is_elevated")), "W 从地面与台上碎骨交接")
	_check(_skull.global_position.is_equal_approx(w_ground), "碎骨落到W原位置")
	_step(_w, 0.32)
	_step(_skull, 0.22)
	## 失败：碎骨正在抬炮时不交接，也不推进普通动作以外的任何移动
	_w.set("mount_cooldown", 0.0)
	_skull.global_position = _a.global_position + Vector2(20, 0)
	_skull.set("_grenade_cast_left", 0.3)
	var skull_before: Vector2 = _skull.global_position
	var count: int = int(_w.get("handoff_count"))
	_check(not bool(_w.call("try_handoff")) and int(_w.get("handoff_count")) == count and _skull.global_position.is_equal_approx(skull_before) and bool(_w.get("is_elevated")) and is_zero_approx(float(_w.get("mount_cooldown"))), "碎骨忙碌时交接失败：无半交换、无冷却消费")
	_skull.set("_grenade_cast_left", 0.0)
	## 非主控W不交接
	_w.set("is_controlled", false)
	_check(not bool(_w.call("try_handoff")), "AI W 不主动交接")
	_w.set("is_controlled", true)
	_w.call("reset_member")
	_skull.call("reset_member")

## 主流程。
func _run() -> void:
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_gs.set("kingslayer_unlocked", true)
	_gs.set("skullshatterer_unlocked", true)
	CombatRules.set_crit_disabled(false)
	var packed: PackedScene = load("res://scene/skull_squad_test.tscn") as PackedScene
	_room = packed.instantiate() as Node2D
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_members = _room.get("members")
	for actor: Node in _members:
		match str(actor.get("role_id")):
			"w":
				_w = actor as Node2D
			"kingslayer":
				_ks = actor as Node2D
			"skullshatterer":
				_skull = actor as Node2D
	var platforms: Array[Node2D] = _platforms()
	_check(_w != null and _ks != null and _skull != null and platforms.size() >= 2, "训练场有三名队员与两座高台")
	if _w == null or _ks == null or _skull == null or platforms.size() < 2:
		await _finish()
		return
	_a = platforms[0]
	_b = platforms[1]
	_freeze()
	_ks.global_position = Vector2(-2000, -2000)
	_data()
	_kingslayer()
	_skull_crits()
	_vantage()
	_reinforcements()
	_demo_tuning()
	_skull.global_position = Vector2(-2100, -2000)
	_rooftop()
	_handoff()
	_legacy_long_blade()
	await _finish()

## 旧中断局与旧检查点只迁移本局长刃，并保留同系列较高等级与其他角色效果。
func _legacy_long_blade() -> void:
	var snapshot: Dictionary = _gs.call("export_run_state") as Dictionary
	snapshot["role_effect_levels"] = {"skull": {"sk_long_blade": 2, "sk_bayonet": 1}, "kingslayer": {"sk_long_blade": 1}}
	_check(bool(_gs.call("import_run_state", snapshot)), "旧中断局可载入")
	_check(int(_gs.call("get_effect_level", "kingslayer", "sk_long_blade")) == 2 and int(_gs.call("get_effect_level", "skull", "sk_long_blade")) == 0, "旧本局长刃迁至弑君者并取最高等级")
	_check(int(_gs.call("get_effect_level", "skull", "sk_bayonet")) == 1, "旧存档碎骨其他效果保留")
	_gs.call("capture_room_checkpoint", 4.0, 0.0)
	var checkpoint: Dictionary = _gs.get("room_checkpoint") as Dictionary
	checkpoint["role_effects"] = {"skullshatterer": {"sk_long_blade": 3}}
	_gs.call("restore_room_checkpoint")
	_check(int(_gs.call("get_effect_level", "kingslayer", "sk_long_blade")) == 3 and int(_gs.call("get_effect_level", "skull", "sk_long_blade")) == 0, "真实入房检查点恢复时迁移旧长刃并取更高等级")
	_gs.call("merge_role_effects", {"skull": {"sk_long_blade": 1}})
	_check(int(_gs.call("get_effect_level", "kingslayer", "sk_long_blade")) == 3 and int(_gs.call("get_effect_level", "skull", "sk_long_blade")) == 0, "低级旧快照不会降级或重新产生碎骨长刃")
	var ids: Array[String] = _ids({"stage": "final", "chapter": 4, "pool_type": "build", "unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": _gs.call("effect_table")})
	_check(not ids.has("sk_long_blade_1") and not ids.has("sk_long_blade_2") and not ids.has("sk_long_blade_3"), "已迁移最高级长刃不会重新出现在效果池")
	_check((_gs.call("owned_effect_ids") as Array).has("sk_long_blade_3"), "旧效果ID仍出现在本局效果列表")

## 清理并退出。
func _finish() -> void:
	if _gs != null:
		_gs.call("reset_run")
	if is_instance_valid(_room):
		_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.8).timeout
	print("EFFECT_EXPANSION checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
