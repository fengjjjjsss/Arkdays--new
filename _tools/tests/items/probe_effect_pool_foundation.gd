## ===== P0 地基只读探针：效果注册表 / 每角色成长容器 / 破防·晕眩·隐匿·虚弱 / 暴击与处决 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/probe_effect_pool_foundation.gd
##
## 只读：不写 .json / .tres / 场景，不改正式进度，只做断言与打印。
## 覆盖 docs/effects.md 附录 A 的已定口径，并验证"未授予效果时与旧口径逐位一致"。
extends SceneTree


var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("EFFECT_POOL_FAIL " + label)


func _run() -> void:
	await process_frame
	_probe_registry()
	_probe_container()
	_probe_status()
	_probe_combat_rules()
	_probe_actor_hooks()
	print("EFFECT_POOL_FOUNDATION_%s checks=%d failures=%d"
		% ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(1 if _failures > 0 else 0)


# ---------------------------------------------------------------- 注册表

func _probe_registry() -> void:
	_check(EffectCatalog.ensure_loaded(), "效果注册表可加载")
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EffectCatalog.REGISTRY_PATH))
	var total: int = 0
	var registered: Dictionary = {}
	for series: Dictionary in source["series"]:
		var series_id: String = str(series["series_id"])
		var levels: Array = series["levels"]
		_check(EffectCatalog.levels_of(series_id).size() == levels.size(), "every authored level registered: " + series_id)
		for level: Dictionary in levels:
			var id: String = series_id + "_" + str(int(level["level"]))
			_check(not registered.has(id), "authored IDs unique: " + id)
			registered[id] = true
			var actual: Dictionary = EffectCatalog.effect_row(id)
			_check(not actual.is_empty() and int(actual.get("rarity", 0)) == int(level["rarity"]), "catalog preserves authored rarity: " + id)
			total += 1
	_check(total > 0 and EffectCatalog.effect_count() == total, "catalog includes every authored effect without a historical count")

	_check(EffectCatalog.rarity("w_attack", 2) == 2, "攻击II 稀有度 Lv2")
	_check(EffectCatalog.rarity("w_attack", 3) == 3, "攻击III 稀有度 Lv3")
	_check(is_equal_approx(EffectCatalog.stat("w_attack", 3, "damage"), 1.5), "攻击III 伤害 +1.5")
	_check(is_equal_approx(EffectCatalog.stat("w_attack", 5, "damage"), 3.0), "攻击V 覆盖为 +3（不是累加 +8）")
	_check(is_equal_approx(EffectCatalog.stat("sk_attack", 5, "damage_scale"), 0.5), "碎骨攻击V 倍率 +0.5")
	_check(is_equal_approx(EffectCatalog.stat("sk_attack", 5, "damage_flat"), 0.5), "碎骨攻击V 额外 +0.5")
	_check(is_equal_approx(EffectCatalog.stat("ks_recharge", 2, "recharge"), 1.5), "弑君者充能II −1.5 秒")
	_check(is_equal_approx(EffectCatalog.stat("w_recharge", 2, "recharge"), 3.0), "W 充能II −3 秒")
	_check(EffectCatalog.pool_enabled("w_attack", 4), "攻击IV 可进池")
	_check(EffectCatalog.pool_enabled("w_attack", 5), "Lv4（攻击V）已开放进池")
	_check(EffectCatalog.series_row("sk_guardian").is_empty(), "角色守护已迁移为全队C005藏品")
	_check(EffectCatalog.display_of("w_attack", 3) == "攻击III", "展示名 = 攻击III")
	## 池子 UI 文案：三个角色的词条混在同一池里，名字前统一加「角色·」
	_check(EffectCatalog.character_name("w") == "W", "W 的显示名")
	_check(EffectCatalog.character_name("kingslayer") == "弑君者", "弑君者的显示名")
	_check(EffectCatalog.character_name("skull") == "碎骨", "碎骨的显示名")
	_check(EffectCatalog.effect_label("w_attack_2") == "W·攻击II", "文案 = W·攻击II")
	_check(EffectCatalog.effect_label("ks_wolf_fang_1") == "弑君者·狼牙I", "文案 = 弑君者·狼牙I")
	_check(EffectCatalog.level_label("sk_bone_slash", 1) == "碎骨·骨斩I", "文案 = 碎骨·骨斩I")
	_check(EffectCatalog.level_label("sk_mobility_beta", 1) == "碎骨·机动贝塔", "文案 = 碎骨·机动贝塔")
	## 惊喜链的数值（用户口径：I 才解锁，半径只有 60%）
	_check(is_equal_approx(EffectCatalog.stat("w_surprise", 1, "blast_radius_scale"), 0.6), "惊喜I 半径 60%")
	_check(is_equal_approx(EffectCatalog.stat("w_surprise", 2, "blast_radius_scale"), 1.0), "惊喜II 半径回满")
	_check(is_equal_approx(EffectCatalog.stat("w_surprise", 4, "blast_damage"), 2.0), "惊喜IV 伤害累计 +2")
	_check(is_equal_approx(EffectCatalog.stat("w_surprise", 4, "blast_hits"), 3.0), "惊喜IV 三段伤害")
	_check(is_equal_approx(EffectCatalog.stat("w_expert", 3, "explosion_cap"), 0.0), "专家III 爆炸免伤")
	_check(EffectCatalog.next_level("w_attack", 3) == 4, "攻击III 的下一等级是 IV")
	_check(EffectCatalog.next_level("w_attack", 5) == 0, "满级后没有下一等级")
	_check(int(EffectCatalog.series_row("w_attack").get("max_direct_drop_level", 0)) == 3, "攻击系列最高直出 III")
	_check(int(EffectCatalog.series_row("w_surprise").get("max_direct_drop_level", 0)) == 1, "核心系列禁止直出")
	_check(not EffectCatalog.rarity_rates("late").is_empty(), "阶段稀有度表可读")


# ---------------------------------------------------------------- 每角色容器

func _probe_container() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("damage_bonus", 3)
	state.set("speed_bonus", 0.15)
	state.set("fire_bonus", 0.2)

	# 未授予任何效果：与旧口径逐位一致
	_check(is_equal_approx(float(state.call("get_damage_bonus", "w")), 3.0),
		"无效果时伤害加成 == 旧共享值")
	_check(int(state.call("get_skill_capacity")) == int(state.call("get_skill_capacity", "w")),
		"无参容量与带角色容量一致（旧调用点不动也不变）")
	_check(int(state.call("get_skill_capacity")) == 2, "基础技能储存 2")
	_check(int(state.call("get_max_shield_cells")) == 3, "基础护盾上限 3")

	# 追赶区：可以直出 III
	_check(bool(state.call("grant_effect", "w_attack_3")), "直出攻击III（追赶区合法）")
	_check(not bool(state.call("grant_effect", "w_attack_1")), "低等级覆盖式拒绝授予")
	_check(is_equal_approx(float(state.call("get_damage_bonus", "w")), 4.5), "W 伤害 3 + 1.5")
	_check(is_equal_approx(float(state.call("get_damage_bonus", "kingslayer")), 3.0),
		"弑君者不受 W 的效果影响（每角色隔离）")

	# 投资区：必须顺序
	_check(not bool(state.call("grant_effect", "w_attack_5")), "跳过攻击IV 直取攻击V 被拒绝")
	_check(bool(state.call("grant_effect", "w_attack_4")), "顺序获得攻击IV")
	_check(bool(state.call("grant_effect", "w_attack_5")), "顺序获得攻击V")
	_check(is_equal_approx(float(state.call("get_damage_bonus", "w")), 6.0), "攻击V 覆盖为 +3")

	# 核心系列严格逐级
	_check(not bool(state.call("grant_effect", "ks_wolf_fang_3")), "狼牙III 没有狼牙II 时非法")
	_check(bool(state.call("grant_effect", "ks_wolf_fang_1")), "狼牙I")
	_check(bool(state.call("grant_effect", "ks_wolf_fang_2")), "狼牙II")
	_check(bool(state.call("grant_effect", "ks_wolf_fang_3")), "狼牙III")
	_check(bool(state.call("grant_effect", "ks_wolf_fang_4")), "狼牙IV")
	_check(int(state.call("get_effect_level", "kingslayer", "ks_wolf_fang")) == 4, "狼牙系列等级 = 4")

	# 容量/护盾效果走每角色
	_check(bool(state.call("grant_effect", "w_capacity_1")), "扩容I")
	_check(int(state.call("get_skill_capacity", "w")) == 3, "W 容量 3")
	_check(int(state.call("get_skill_capacity", "kingslayer")) == 2, "弑君者容量仍是 2")
	_check(bool(state.call("grant_effect", "sk_shield_1")), "碎骨厚盾I")
	_check(bool(state.call("grant_effect", "sk_shield_2")), "碎骨厚盾II（顺序获得）")
	_check(int(state.call("get_max_shield_cells", "skull")) == 5, "碎骨护盾上限 5")
	_check(int(state.call("get_max_shield_cells", "w")) == 3, "W 护盾上限仍是 3")
	_check(not bool(state.call("grant_effect", "w_shield_2")), "厚盾越过 I 直取 II 被拒绝")

	# 快照：重试后效果集合只增不减
	var owned_before: Array = state.call("owned_effect_ids")
	state.call("capture_room_checkpoint", 3.0, 1)
	state.set("role_effect_levels", {})
	state.call("restore_room_checkpoint")
	var owned_after: Array = state.call("owned_effect_ids")
	_check(owned_before.size() == owned_after.size() and owned_after.size() > 0,
		"重试后效果集合只增不减（%d → %d）" % [owned_before.size(), owned_after.size()])

	# 跳关保留
	state.call("jump_to_level", 5)
	_check((state.call("owned_effect_ids") as Array).size() == owned_after.size(), "跳关保留效果集合")
	state.call("reset_run")
	_check((state.call("owned_effect_ids") as Array).is_empty(), "重开清空效果集合")
	_check(is_equal_approx(float(state.call("get_damage_bonus", "w")), 0.0), "重开后伤害加成归零")


# ---------------------------------------------------------------- 状态容器

func _probe_status() -> void:
	var status: ActorStatus = ActorStatus.new()
	status.apply_break(1)
	_check(status.break_level == 1 and is_equal_approx(status.break_time_left, 5.0), "破防1 = −1 防御 / 5 秒")
	status.apply_break(4)
	_check(status.break_level == 4 and is_equal_approx(status.break_time_left, 20.0), "提高等级时刷新为 5x 秒")
	status.update(5.0)
	_check(status.break_level == 4 and is_equal_approx(status.break_time_left, 15.0), "持续时间内等级不变")
	status.add_break_level(3)
	_check(status.break_level == 7, "破防无等级上限（叠到 7 级）")
	_check(status.defense_reduction() == 7, "防御降低 = 破防等级")
	## 7 级破防按 5×7 = 35 秒计，推进要跨过这个时长才会到期。
	status.update(40.0)
	_check(status.break_level == 0 and status.defense_reduction() == 0, "到期后清空破防")

	status.apply_break(5)
	status.apply_break(2)
	_check(status.break_level == 5 and is_equal_approx(status.break_time_left, 25.0),
		"低等级不降级、只刷新持续时间")

	var normal: ActorStatus = ActorStatus.new()
	normal.apply_stun(2.0)
	_check(is_equal_approx(normal.stun_time_left, 2.0), "普通敌人晕眩 2 秒")
	_check(normal.is_stunned(), "晕眩判定为真")
	var boss: ActorStatus = ActorStatus.new()
	boss.is_boss = true
	boss.apply_stun(2.0)
	_check(is_equal_approx(boss.stun_time_left, 0.6), "Boss 晕眩按 0.3 衰减")

	var hidden: ActorStatus = ActorStatus.new()
	hidden.apply_stealth(5.0)
	_check(hidden.is_stealthed(), "隐匿生效")
	_check(hidden.break_stealth(), "受伤解除隐匿返回 true（伏击III 读这个值）")
	_check(not hidden.is_stealthed(), "解除后不再隐匿")
	_check(not hidden.break_stealth(), "重复解除返回 false")

	var weak: ActorStatus = ActorStatus.new()
	_check(is_equal_approx(weak.weaken_move_multiplier(), 1.0), "未虚弱时移速乘子恒为 1.0")
	weak.apply_weaken(3.0)
	_check(is_equal_approx(weak.weaken_move_multiplier(), ActorStatus.WEAKEN_MOVE_SCALE), "虚弱移速乘子")
	_check(is_equal_approx(weak.weaken_attack_multiplier(), ActorStatus.WEAKEN_ATTACK_SCALE), "虚弱攻速乘子")
	weak.update(4.0)
	_check(is_equal_approx(weak.weaken_move_multiplier(), 1.0), "虚弱到期自动恢复")


# ---------------------------------------------------------------- 暴击与处决

func _probe_combat_rules() -> void:
	_check(is_equal_approx(CombatRules.crit_chance("w"), 0.0), "W 无基础暴击")
	_check(is_equal_approx(CombatRules.crit_chance("skull"), 0.0), "碎骨无基础暴击")
	_check(is_equal_approx(CombatRules.crit_chance("kingslayer"), 0.05), "弑君者基础暴击 5%")
	_check(is_equal_approx(CombatRules.crit_damage("kingslayer"), 1.15), "弑君者暴击伤害 1.15×")
	_check(not CombatRules.is_crit_capable("w"), "W 默认没有暴击能力（只能由效果赋予）")
	_check(not CombatRules.rolls_crit("w", 0.0), "0% 暴击率即使 roll=0 也不暴击")
	_check(CombatRules.rolls_crit("kingslayer", 0.01), "roll 0.01 < 5% 判为暴击")
	_check(not CombatRules.rolls_crit("kingslayer", 0.5), "roll 0.5 不暴击")

	_check(is_equal_approx(CombatRules.execution_damage(2.0, 4, 1.15, 0.0), 9.2), "处决 2×4×1.15 = 9.2")
	_check(is_equal_approx(CombatRules.execution_damage(5.0, 4, 1.15, 0.0), 23.0), "处决 5×4×1.15 = 23")
	_check(is_equal_approx(CombatRules.execution_damage(6.0, 5, 1.15, 0.0), 34.5), "处决 6×5×1.15 = 34.5")
	_check(is_equal_approx(CombatRules.execution_damage(5.0, 5, 1.15, 1.0), 27.75), "处决扣目标防御")
	_check(is_equal_approx(CombatRules.execution_damage(5.0, 0, 1.15, 0.0), 0.0), "未破防没有处决")
	_check(is_equal_approx(CombatRules.damage_after_defense(0.4, 3.0), 0.5), "防御减伤保底 0.5")

	var hit: Dictionary = CombatRules.resolve_attack("kingslayer", 2.0, 0.0, 0.01)
	_check(bool(hit["is_crit"]) and is_equal_approx(float(hit["damage"]), 2.3), "普通攻击暴击结算 2×1.15")
	var plain: Dictionary = CombatRules.resolve_attack("w", 2.0, 1.0, 0.4)
	_check(not bool(plain["is_crit"]) and is_equal_approx(float(plain["damage"]), 1.0), "普通攻击扣防御")


# ---------------------------------------------------------------- 敌人 / 玩家钩子

func _probe_actor_hooks() -> void:
	var ranged: Node = (load("res://resources/enemies/common/enemy_ranged.tscn") as PackedScene).instantiate()
	var melee: Node = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate()
	_check(ranged.call("uses_ranged_attacks"), "远程敌人会因隐匿失去目标")
	_check(not melee.call("uses_ranged_attacks"), "近战敌人不受隐匿影响（仍可命中）")

	# 防御扣减：合成配置，不依赖具体 .tres 数值（实例不入树，不跑 _ready）
	var config: EnemyConfig = EnemyConfig.new()
	config.defense = 3
	config.move_speed = 100.0
	melee.set("config", config)
	_check(int(melee.call("get_defense")) == 3, "基础防御读配置")
	melee.call("apply_defense_break", 2)
	_check(int(melee.call("get_defense")) == 1, "破防2 = 防御 −2")
	melee.call("apply_defense_break", 9)
	_check(int(melee.call("get_defense")) == 0, "破防超过防御值后下限 0")
	_check(int(melee.call("defense_break_level")) == 9, "敌人破防等级无上限")

	# 晕眩压制行动
	_check(not bool(melee.call("is_attack_suppressed")), "未晕眩时不压制攻击")
	melee.call("apply_stun", 1.0)
	_check(bool(melee.call("is_stunned")), "敌人晕眩生效")
	_check(bool(melee.call("is_attack_suppressed")), "晕眩压制主动攻击")

	# 虚弱降低移动（敌人默认追击档）
	var before: float = float(melee.call("_get_speed"))
	melee.call("apply_weaken", 5.0)
	var after: float = float(melee.call("_get_speed"))
	_check(is_equal_approx(before, 100.0) and is_equal_approx(after, 70.0),
		"虚弱追击档 ×0.7（%.1f → %.1f）" % [before, after])

	# 隐匿：玩家侧接口 + 受伤解除（不入树，只碰状态）
	var player: Node = (load("res://scene/player.tscn") as PackedScene).instantiate()
	_check(player.get_script() != null, "玩家场景脚本已加载（防止空洞过检）")
	_check(not bool(player.call("is_stealthed")), "玩家默认不隐匿")
	player.call("apply_stealth", 3.0)
	_check(bool(player.call("is_stealthed")), "玩家可获得隐匿")
	var actor_status: ActorStatus = actor_status_of(player)
	_check(actor_status != null and is_equal_approx(actor_status.stealth_time_left, 3.0),
		"玩家隐匿计时写入共用状态容器")

	ranged.free()
	melee.free()
	player.free()


## 读回节点自带的共用状态容器（探针只读，用它核对写入是否落到同一个对象）。
func actor_status_of(node: Node) -> ActorStatus:
	var value: Variant = node.get("status")
	if value is ActorStatus:
		return value as ActorStatus
	return null
