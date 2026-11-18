## ===== 危机等级：倍率取整、减员、搜刮加成、第四层Boss搜刮、解锁存档与C066/C073 =====
## 运行: godot --headless --path . --script res://_tools/tests/systems/test_crisis_levels.gd
##
## 纯配置与奖励账本先测；存档只写独立测试目录；C066、敌方生命与受伤用真实第三章三人房。
extends "res://_tools/tests/support/test_harness.gd"

const ROOM_PATH: String = "res://scene/chapter3/chapter3_watchtower.tscn"
const TEST_SAVE_DIR: String = "user://test_crisis_levels"
var _gs: Node = null ## GameState autoload。
var _room: Node = null ## 真实三人房。
var _members: Array = [] ## 三名队员。

## autoload 初始化完成后再测试。
func _initialize() -> void:
	_run.call_deferred()

## 切换本局危机等级。
func _level(level: int) -> void:
	_gs.set("crisis_level", level)

## 运行时加载依赖 GameState 的脚本，autoload 就绪前不能静态引用。
func _rewards() -> Script:
	return load("res://scene/chapter4/chapter4_rewards.gd") as Script

## 倍率取整与逐档描述。
func _scaling_case() -> void:
	_check(CrisisLevel.max_level() == 5 and CrisisLevel.default_level() == 2, "等级范围0—5，默认2级")
	_level(2)
	_check(CrisisLevel.enemy_hp(10) == 10 and is_equal_approx(CrisisLevel.enemy_damage(1.0), 1.0) and CrisisLevel.scale_ingots(8) == 8, "2级战斗与经济不变")
	_check(is_equal_approx(CrisisLevel.enemy_count_scale(), 1.0) and is_equal_approx(CrisisLevel.pickup_drop_scale(), 1.0), "2级不减员不减掉落")
	_level(0)
	_check(CrisisLevel.enemy_hp(10) == 8 and CrisisLevel.enemy_hp(1) == 1, "0级生命×0.75向上取整")
	_check(CrisisLevel.enemy_hp(10, "support") == 10, "友方支援不受危机等级影响")
	_check(is_equal_approx(CrisisLevel.enemy_damage(1.0), 1.0), "0级不降攻击")
	_check(is_equal_approx(CrisisLevel.enemy_count_scale(), 0.8), "0级敌人×0.8")
	_level(1)
	_check(CrisisLevel.enemy_hp(10) == 10 and is_equal_approx(CrisisLevel.enemy_count_scale(), 0.8), "1级只减员")
	_level(3)
	_check(is_equal_approx(CrisisLevel.pickup_drop_scale(), 0.75) and CrisisLevel.scale_ingots(8) == 8, "3级掉率×0.75")
	_level(4)
	_check(CrisisLevel.scale_ingots(8) == 6 and CrisisLevel.scale_ingots(12) == 10, "4级源石锭×0.8四舍五入")
	_level(5)
	_check(CrisisLevel.enemy_hp(10) == 12 and CrisisLevel.enemy_hp(7) == 9, "5级生命×1.2向上取整")
	var expected: Dictionary = {0.5: 1.0, 1.0: 1.5, 1.5: 2.0, 2.0: 2.5, 2.5: 3.0, 0.0: 0.0}
	for raw: Variant in expected:
		_check(is_equal_approx(CrisisLevel.enemy_damage(float(raw)), float(expected[raw])), "5级攻击%.1f向上取0.5为%.1f" % [float(raw), float(expected[raw])])
	_check(CrisisLevel.description_lines(0) == ["剧情模式：完整剧情与操作引导"], "0级描述为剧情模式")
	_check(CrisisLevel.description_lines(3).size() == 4 and CrisisLevel.description_lines(3)[0].begins_with("战斗模式") and CrisisLevel.description_lines(3)[2] == "危机2：敌人变得更多", "1级起先注明战斗模式再逐档列出")
	_check(CrisisLevel.description(1) == "敌人血量更高", "1级描述")
	_check(CrisisLevel.short_label(0) == "剧情模式" and CrisisLevel.short_label(1) == "危机 1" and CrisisLevel.label(0) == "剧情模式" and CrisisLevel.label(2) == "危机等级 2", "0级称剧情模式")
	_run_mode_case()

## 模式与规则层：危机0为剧情模式；战斗模式第3章在第二层，门槛优先取 min_layer。
func _run_mode_case() -> void:
	var previous: String = str(_gs.get("run_mode"))
	_check(RunMode.for_crisis(0) == RunMode.STORY and RunMode.for_crisis(1) == RunMode.BATTLE and RunMode.for_crisis(5) == RunMode.BATTLE, "危机0为剧情模式、1级起为战斗模式")
	_gs.set("run_mode", RunMode.STORY)
	_check(RunMode.is_story() and RunMode.rule_floor(3) == 3 and RunMode.rule_floor(2) == 2, "剧情模式按章节取规则")
	_check(RunMode.min_floor_of({"min_chapter": 4, "min_layer": 3}) == 4 and RunMode.min_floor_of({}) == 0, "剧情模式门槛只看章节")
	_check(EffectCatalog.direct_drop_level("sk_bone_slash") == 3 and EffectCatalog.direct_drop_level("sk_attack") == 4, "剧情模式碎骨保持追赶直出")
	_gs.set("run_mode", RunMode.BATTLE)
	_check(RunMode.is_battle() and RunMode.rule_floor(1) == 1 and RunMode.rule_floor(3) == 2 and RunMode.rule_floor(2) == 3 and RunMode.rule_floor(5) == 5, "战斗模式按层级取规则")
	_check(RunMode.min_floor_of({"min_chapter": 4, "min_layer": 3}) == 3, "支援部队效果在战斗模式第三层起出现")
	_check(EffectCatalog.direct_drop_level("sk_bone_slash") == 1 and EffectCatalog.direct_drop_level("sk_attack") == 3 and EffectCatalog.direct_drop_level("sk_ambush") == 2 and EffectCatalog.direct_drop_level("ks_attack") == 3, "战斗模式碎骨高级效果需逐级")
	_check(RunMode.min_floor_of({"min_chapter": 3}) == 2 and RunMode.min_floor_of({"min_chapter": 2}) == 2 and RunMode.min_floor_of({"min_chapter": 4}) == 4, "未填层级时由章节换算")
	_check(RunMode.first_room(RunMode.BATTLE, "res://scene/tutorial.tscn") == RunMode.OPENING_ROOM and RunMode.first_room(RunMode.STORY, "res://scene/tutorial.tscn") == "res://scene/tutorial.tscn", "战斗模式从初次补给开局")
	_gs.set("run_mode", previous)

## 搜刮额外藏品概率表与件数上限。
func _extra_collectible_case() -> void:
	_level(0)
	_check(is_zero_approx(CrisisLevel.extra_collectible_chance(3, "normal")), "0级没有额外藏品")
	_level(2)
	_check(is_equal_approx(CrisisLevel.extra_collectible_chance(3, "normal"), 0.05) and is_equal_approx(CrisisLevel.extra_collectible_chance(3, "hard"), 0.08) and is_equal_approx(CrisisLevel.extra_collectible_chance(3, "extreme"), 0.12), "2级三层普通／难／高难5/8/12")
	_check(is_zero_approx(CrisisLevel.extra_collectible_chance(1, "extreme")), "第一层不加")
	_check(is_equal_approx(CrisisLevel.extra_collectible_chance(4, "boss"), CrisisLevel.extra_collectible_chance(4, "extreme")) and is_equal_approx(CrisisLevel.extra_collectible_chance(4, "hidden"), CrisisLevel.extra_collectible_chance(4, "extreme")), "Boss与隐藏房按同层高难")
	_check(is_zero_approx(CrisisLevel.extra_collectible_chance(4, "reward")) and is_zero_approx(CrisisLevel.extra_collectible_chance(4, "event")), "非战斗房不加")
	for level: int in [2, 3, 4, 5]:
		_level(level)
		var most: int = 0
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		for seed_value: int in range(3000):
			rng.seed = seed_value
			most = maxi(most, CrisisLevel.roll_extra_collectibles(5, "extreme", rng))
		var cap: int = 1 if level < 4 else 2 if level == 4 else 3
		_check(most == cap, "%d级额外藏品最多%d件（实际%d）" % [level, cap, most])

## 搜刮账本：源石锭、稀有度表、全占领、隐藏房、额外藏品与第四层Boss。
func _loot_case() -> void:
	_gs.set("chapter4_loot", {})
	_level(0)
	var plain: Dictionary = _rewards().call("ensure_loot", "crisis:n0", "normal", 0, 3, 11, 4, 1)
	_level(4)
	var reduced: Dictionary = _rewards().call("ensure_loot", "crisis:n4", "normal", 3, 3, 11, 4, 1)
	_check(int(plain["base_ingots"]) == 8 and int(reduced["base_ingots"]) == 6, "4级基础币8→6")
	_check(int(reduced["point_ingots"]) == roundi(float(3 * int(_rewards().call("config")["tiers"]["normal"]["point_ingots"])) * 0.8), "4级据点币同样×0.8")
	_occupation_roll_case()
	_level(5)
	_n5_occupation_rarity_case()
	var hidden: Dictionary = _rewards().call("ensure_loot", "crisis:hidden", "hidden", 0, 0, 23, 4, 1)
	var hidden_pool: Dictionary = {}
	for item: Dictionary in hidden["items"]:
		if str(item["kind"]) == "effect" and int(item["size"]) == 5:
			hidden_pool = item
	_check(int(hidden_pool.get("guaranteed_rarity", 0)) == 4 and int(hidden_pool.get("extra_guaranteed_rarity", 0)) == 3, "5级隐藏五选一追加稀有度3保底")
	var options: Array[String] = _rewards().call("effect_options", "crisis:hidden", str(hidden_pool.get("id", "")))
	var high: int = 0
	for effect_id: String in options:
		if int(EffectCatalog.effect_row(effect_id).get("rarity", 0)) >= 3:
			high += 1
	_check(options.size() == 5 and high >= 2, "隐藏五选一实际含两个稀有度3以上候选（%d）" % high)
	_level(2)
	var boss: Dictionary = _rewards().call("ensure_loot", "crisis:boss4", "boss", 0, 0, 29, 4, 0)
	var effects: Array[Dictionary] = []
	var collectibles: int = 0
	var currency: int = 0
	for item: Dictionary in boss["items"]:
		if str(item["kind"]) == "effect":
			effects.append(item)
		elif str(item["kind"]) == "collectible":
			collectibles += 1
		elif str(item["kind"]) == "currency":
			currency += int(item["amount"])
	_check(effects.size() == 3 and int(effects[0]["size"]) == 5 and int(effects[0].get("guaranteed_rarity", 0)) == 4 and bool(effects[0]["lv4_enabled"]), "第四层Boss：五选一保底稀有度4，另两次四选一")
	_check(int(effects[1]["size"]) == 4 and int(effects[2]["size"]) == 4, "第四层Boss两次四选一")
	_check(collectibles >= 1 and currency >= 16, "第四层Boss一件通用藏品与16源石锭")
	var boss_options: Array[String] = _rewards().call("effect_options", "crisis:boss4", str(effects[0]["id"]))
	_check(boss_options.size() == 5, "第四层Boss五选一展开五个候选（稀有度4按合法资格保底）")
	_check((_rewards().call("ensure_loot", "crisis:boss5", "boss", 0, 0, 31, 5, 0)["items"] as Array).is_empty(), "第五层博士关底不发搜刮")
	var extras_by_level: Dictionary = {}
	for level: int in [0, 3, 5]:
		_level(level)
		var extras: int = 0
		var duplicate: bool = false
		for index: int in range(300):
			var key: String = "crisis:stat:%d:%d" % [level, index]
			var loot: Dictionary = _rewards().call("ensure_loot", key, "extreme", 0, 2, index * 7919, 5, 2)
			var seen: Dictionary = {}
			for item: Dictionary in loot["items"]:
				if str(item.get("source", "")) == "crisis":
					extras += 1
				if str(item["kind"]) == "collectible":
					var id: String = str(item["collectible_id"])
					duplicate = duplicate or (seen.has(id) and id != "hot_water_kettle")
					seen[id] = true
		extras_by_level[level] = extras
		_check(not duplicate, "%d级同页藏品不重复" % level)
	_check(int(extras_by_level[0]) == 0, "0级没有额外藏品")
	_check(int(extras_by_level[3]) > 30 and int(extras_by_level[5]) > int(extras_by_level[3]), "额外藏品随等级递增（3级%d，5级%d）" % [int(extras_by_level[3]), int(extras_by_level[5])])
	_gs.set("chapter4_loot", {})

## 高危机普通／难图只发抽中的特殊类别，额外效果随效果类结算。
func _occupation_roll_case() -> void:
	var rewards: Script = _rewards()
	for level: int in [4, 5]:
		_level(level)
		for floor_number: int in [3, 4, 5]:
			for tier: String in ["normal", "hard"]:
				var seen: Dictionary = {}
				var valid: bool = true
				for index: int in range(48):
					var key: String = "crisis:occupation:%d:%d:%s:%d" % [level, floor_number, tier, index]
					var loot: Dictionary = rewards.call("ensure_loot", key, tier, 3, 3, index * 7919 + 11, floor_number, 1)
					var category: String = str(loot.get("special_type", ""))
					seen[category] = true
					var special: Array[Dictionary] = []
					for item: Dictionary in loot["items"]:
						if bool(item["special"]):
							special.append(item)
					var effect_roll: bool = category == "effect"
					if special.size() != (2 if effect_roll else 1):
						valid = false
						continue
					for item: Dictionary in special:
						valid = valid and str(item["kind"]) == category
					if category == "currency":
						var ingots: int = 7 if tier == "normal" else 10
						if floor_number == 3:
							ingots = roundi(float(ingots) * 0.5)
						valid = valid and int(special[0]["amount"]) == ingots
					if effect_roll:
						var first_size: int = 4 if level == 4 and tier == "normal" else 5
						valid = valid and int(special[0]["size"]) == first_size and int(special[1]["size"]) == 4
						valid = valid and int(special[0].get("guaranteed_rarity", 0)) == 0
				var expected_count: int = 2 if floor_number == 3 else 3
				_check(valid and seen.size() == expected_count and seen.has("currency") and seen.has("collectible") and seen.has("effect") == (floor_number > 3), "N%d 第%d层 %s 全占领按层抽一类并应用对应加成" % [level, floor_number, tier])

## 展开危机5高难全占领首池，验证五个槽都能按权重抽出低稀有度效果。
func _n5_occupation_rarity_case() -> void:
	var rewards: Script = _rewards()
	var previous_mode: String = str(_gs.get("run_mode"))
	var previous_kingslayer: bool = bool(_gs.get("kingslayer_unlocked"))
	var previous_skull: bool = bool(_gs.get("skullshatterer_unlocked"))
	_gs.set("run_mode", RunMode.BATTLE)
	_gs.set("kingslayer_unlocked", true)
	_gs.set("skullshatterer_unlocked", true)
	var saw_low_pool: bool = false
	for index: int in range(120):
		var key: String = "crisis:n5x:%d" % index
		var loot: Dictionary = rewards.call("ensure_loot", key, "extreme", 2, 2, index * 7919 + 17, 4, 1)
		for item: Dictionary in loot["items"]:
			if str(item["kind"]) != "effect":
				continue
			if not bool(item["special"]):
				item["claimed"] = true
				continue
			if int(item["size"]) != 5:
				continue
			var options: Array[String] = rewards.call("effect_options", key, str(item["id"]))
			var all_low: bool = options.size() == 5 and not item.has("guaranteed_rarity")
			for effect_id: String in options:
				all_low = all_low and int(EffectCatalog.effect_row(effect_id).get("rarity", 0)) in [1, 2]
			saw_low_pool = saw_low_pool or all_low
		if saw_low_pool:
			break
	_gs.set("run_mode", previous_mode)
	_gs.set("kingslayer_unlocked", previous_kingslayer)
	_gs.set("skullshatterer_unlocked", previous_skull)
	_check(saw_low_pool, "5级全占领首池五选一的所有槽都能抽到稀有度1或2")

## 稀有度表、Boss掉率、插曲币与先行一步。
func _reward_scaling_case() -> void:
	_level(0)
	_check(_rewards().call("crisis_rarity_rates", 4, 1).is_empty(), "0级沿用现行稀有度表")
	_check(_rewards().call("crisis_rarity_rates", 5, 6) == _rewards().call("effect_rarity_override", 5, 6), "0级第五层后段沿用现行后段表")
	_check(is_equal_approx(preload("res://scene/items/collectible_boss_drops.gd").chance("pompeii", 9999.0), 0.20), "0级Boss掉率不加")
	_level(3)
	_check(int(_rewards().call("crisis_rarity_rates", 4, 1).get("3", 0)) == 25 and int(_rewards().call("crisis_rarity_rates", 5, 6).get("3", 0)) == 37, "3级稀有度表与后段表")
	var shop_request: Dictionary = {"chapter": 5}
	_rewards().call("apply_floor_rates", shop_request, 6)
	_check(shop_request["rarity_rates"] == _rewards().call("crisis_rarity_rates", 5, 6), "商店与事件按所在层与深度取同一稀有度表")
	_check(CrisisLevel.scale_interlude_ingots(10) == 13, "3级插曲币×1.3")
	_level(5)
	_check(is_equal_approx(preload("res://scene/items/collectible_boss_drops.gd").chance("pompeii", 9999.0), 0.32), "5级Boss掉率+12个百分点")
	_check(is_equal_approx(preload("res://scene/items/collectible_boss_drops.gd").chance("pompeii", 0.0), 0.95), "Boss掉率仍不超过95%")
	_check(int(CrisisLevel.value("scout_effect_choices", 0)) == 4, "4级起先行一步归队四选一")
	var previous: float = 0.0
	for level: int in range(1, 6):
		var rates: Dictionary = CrisisLevel.value("rarity_rates", {}, level) as Dictionary
		var high: float = float(rates.get("3", 0)) + float(rates.get("4", 0))
		_check(high > previous, "%d级稀有度3、4权重逐档上调" % level)
		previous = high

## 前三层出生槽与第四五层编队成员按累计比例减员（无插曲时出生组参数不参与判定）。
func _count_case() -> void:
	var spawner: Node = (load("res://scene/combat/wave_spawner.gd") as Script).new() as Node
	var enemy: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node
	_level(0)
	spawner.set("_wave_spawned", 0)
	_check(not bool(spawner.call("_crisis_skips", enemy, null)), "每波首只不减")
	spawner.set("_wave_spawned", 1)
	var skipped: int = 0
	for index: int in range(10):
		if bool(spawner.call("_crisis_skips", enemy, null)):
			skipped += 1
	_check(skipped == 2, "0级十个出生槽减2个（实际%d）" % skipped)
	var elite: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node
	var elite_config: EnemyConfig = (elite.get("config") as EnemyConfig).duplicate() as EnemyConfig
	elite_config.is_elite = true
	elite.set("config", elite_config)
	var elite_skipped: bool = false
	for index: int in range(10):
		elite_skipped = elite_skipped or bool(spawner.call("_crisis_skips", elite, null))
	_check(not elite_skipped, "精英不减")
	_level(2)
	var none: bool = false
	for index: int in range(10):
		none = none or bool(spawner.call("_crisis_skips", enemy, null))
	_check(not none, "2级不减员")
	enemy.free()
	elite.free()
	spawner.free()
	var template: String = ""
	for id: String in Chapter4UnitCatalog.template_ids():
		var roster: Array[String] = Chapter4UnitCatalog.roster(id, 7)
		var plain: bool = roster.size() >= 4
		for actor: String in roster:
			var data: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(actor)
			plain = plain and data != null and not data.is_elite
		if plain:
			template = id
			break
	_check(not template.is_empty(), "找到四人以上的普通编队")
	if template.is_empty():
		return
	var unit_script: Script = load("res://scene/chapter4/chapter4_unit.gd") as Script
	var unit: Node = unit_script.new() as Node
	unit.call("setup", template, "enemy", 7)
	var before: int = (unit.get("_roster") as Array).size()
	var owed: float = float(unit.call("crisis_trim", 0.0, 0.8))
	var after: int = (unit.get("_roster") as Array).size()
	_check(before - after == floori(float(before) * 0.2 + 0.0001), "编队成员按0.8减员（%d→%d）" % [before, after])
	_check(is_equal_approx(owed, float(before) * 0.2 - float(before - after)), "未满一人的欠数结转到下一编队")
	var single: Node = unit_script.new() as Node
	single.call("setup", template, "enemy", 7)
	single.call("set_authored_roster", [(single.get("_roster") as Array)[0]])
	single.call("crisis_trim", 5.0, 0.8)
	_check((single.get("_roster") as Array).size() == 1, "编队至少留一人")
	unit.free()
	single.free()

## 解锁档案、老档案与旧中断局作废（独立测试目录）。
func _profile_case() -> void:
	var saves: Node = root.get_node("SaveManager")
	var unlocks: Node = saves.get_node("PermanentUnlocks")
	var original_dir: String = str(saves.get("save_dir"))
	saves.set("save_dir", TEST_SAVE_DIR)
	saves.call("delete_slot", 0)
	_check(bool(saves.call("create_slot", 0)), "测试目录建档")
	_check(int(saves.call("crisis_unlocked")) == 1 and int((saves.call("slot_info", 0) as Dictionary).get("crisis_unlocked", -1)) == 1, "新档开放剧情模式与危机1")
	_check(int(saves.call("crisis_last")) == 0, "新档滚轮默认停在剧情模式")
	var profile: Dictionary = unlocks.get("profile")
	profile.erase("crisis_unlocked")
	_check(int(saves.call("crisis_unlocked")) == 2, "没有记录的老档案开放到2级")
	profile["crisis_unlocked"] = 0
	_check(int(saves.call("crisis_unlocked")) == 1, "未到2级的老档只开放危机1")
	profile["crisis_unlocked"] = 1
	_gs.set("crisis_unlocked_this_run", -1)
	unlocks.call("_unlock_next_crisis", 0, _gs)
	_check(int(saves.call("crisis_unlocked")) == 1 and int(_gs.get("crisis_unlocked_this_run")) == -1, "低于已解锁等级通关不再解锁")
	unlocks.call("_unlock_next_crisis", 1, _gs)
	_check(int(saves.call("crisis_unlocked")) == 2 and int(_gs.get("crisis_unlocked_this_run")) == 2, "以最高级通关解锁下一级并通知结算")
	_gs.set("run_timer_active", true)
	var permanent: Script = load("res://scene/systems/permanent_unlocks.gd") as Script
	_check(not bool(permanent.call("collectible_available", "C073")), "首胜前般若之角仍锁定")
	var fresh: Array = permanent.call("on_boss_defeated", "hoshiguma")
	_check(fresh.has("C073") and bool(permanent.call("collectible_available", "C073")), "首次击败星熊永久解锁般若之角")
	_check((permanent.call("on_boss_defeated", "hoshiguma") as Array).is_empty(), "重复击败不重复解锁")
	_check(not (_gs.get("collectibles") as Dictionary).has("C073"), "永久解锁不直接发放藏品")
	_gs.set("run_timer_active", false)
	profile["crisis_unlocked"] = 5
	unlocks.call("_unlock_next_crisis", 5, _gs)
	_check(int(saves.call("crisis_unlocked")) == 5, "5级封顶")
	unlocks.call("flush")
	var file: FileAccess = FileAccess.open(str(saves.call("run_path", 0)), FileAccess.WRITE)
	file.store_var({"version": 1, "scene_path": "res://scene/tutorial.tscn", "state": {}, "bank_text": ""})
	file.close()
	_check(not bool(saves.call("can_continue", 0)) and not FileAccess.file_exists(str(saves.call("run_path", 0))), "旧版中断局读到即删除")
	_gs.set("crisis_level", 4)
	var exported: Dictionary = _gs.call("export_run_state")
	_check(int(exported.get("crisis_level", -1)) == 4, "危机等级随中断局导出")
	exported.erase("crisis_level")
	_check(not bool(_gs.call("validate_run_state", exported)), "缺少危机等级的中断局无效")
	saves.call("delete_slot", 0)
	saves.set("save_dir", original_dir)
	saves.set("active_slot", -1)
	_gs.call("reset_run")
	_check(int(_gs.get("crisis_level")) == 2, "新局重置为默认2级")

## 真实房：敌方生命、敌方攻击与两件Boss藏品。
func _room_case() -> void:
	var enemy_scene: PackedScene = load(EnemyPaths.scene_path("enemy_basic")) as PackedScene
	_level(2)
	var normal: Node2D = enemy_scene.instantiate() as Node2D
	_room.add_child(normal)
	_level(0)
	var easy: Node2D = enemy_scene.instantiate() as Node2D
	_room.add_child(easy)
	_check(int(easy.get("max_hp")) == ceili(float(int(normal.get("max_hp"))) * 0.75) and int(easy.get("max_hp")) < int(normal.get("max_hp")), "真实敌人0级生命×0.75（%d→%d）" % [int(normal.get("max_hp")), int(easy.get("max_hp"))])
	normal.queue_free()
	easy.queue_free()
	var w: Node2D = _members[0] as Node2D
	for level: int in [2, 5]:
		_level(level)
		w.set("is_invincible", false)
		w.set("invincible_time_left", 0.0)
		w.set("dodge_protection_left", 0.0)
		w.set("shield_cells", 0.0)
		w.set("current_hp", 10.0)
		var defense: float = float(w.call("get_defense"))
		w.call("receive_attack", 2.0, &"melee", null)
		var expected: float = maxf(0.5, (2.0 if level == 2 else 2.5) - defense)
		_check(is_equal_approx(10.0 - float(w.get("current_hp")), expected), "%d级真实受击扣血%.1f" % [level, expected])
	w.set("current_hp", float(w.call("get_max_health")))
	_level(2)
	_gs.set("collectibles", {"C066": 1, "C073": 1})
	var enemy: Node2D = enemy_scene.instantiate() as Node2D
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = w.global_position + Vector2(96, 0)
	enemy.set("current_hp", 99.0)
	var config: Resource = (enemy.get("config") as Resource).duplicate() as Resource
	enemy.set("config", config)
	config.set("defense", 3.0)
	config.set("magic_resistance", 1.0)
	_gs.set("squad_controlled_role", "w")
	var king: Node2D = _members[1] as Node2D
	for role: String in ["w", "kingslayer", "skull"]:
		_check(is_equal_approx(float(_gs.call("collectible_stat", "attack_bonus", role)), 0.5), role + " 获得赤霄攻击力")
		_check(is_equal_approx(float(_gs.call("collectible_stat", "defense_bonus", role)), 1.0), role + " 获得般若之角防御")
	enemy.call("_take_damage", 4.0, w, &"explosion")
	_check(is_equal_approx(float(enemy.get("current_hp")), 96.0) and enemy.get("last_damage_kind") == &"explosion", "主控爆炸走低法抗并保留爆炸归因")
	enemy.call("_take_damage", 4.0, king, &"direct")
	_check(is_equal_approx(float(enemy.get("current_hp")), 95.0), "未主控队员照常扣防")
	config.set("defense", 1.0)
	config.set("magic_resistance", 3.0)
	_gs.set("squad_controlled_role", "kingslayer")
	enemy.call("_take_damage", 4.0, king, &"spell")
	_check(is_equal_approx(float(enemy.get("current_hp")), 92.0), "切人后主控法术走较低的物防")
	enemy.call("_take_damage", 4.0, w, &"spell")
	_check(is_equal_approx(float(enemy.get("current_hp")), 91.0), "原主控切走后照常扣法抗")
	_gs.set("squad_controlled_role", "w")
	await _hannya_projectiles(king, enemy_scene)
	_gs.set("collectibles", {})
	enemy.queue_free()
	for id: String in ["C066", "C073"]:
		var row: Dictionary = CollectibleCatalog.row(id)
		_check(bool(row.get("enabled", false)) and ResourceLoader.exists(str(row.get("icon_path", ""))), id + " 启用并有图标")
		var general: bool = false
		for entry: Dictionary in CollectibleCatalog.reward_rows():
			general = general or str(entry.get("collectible_id", "")) == id
		_check(not general, id + " 不进通用池")

## 用真实物理重叠验证反弹会换向、切换到敌方碰撞层，命中敌人且不扣主控血盾。
func _hannya_projectiles(ally: Node2D, enemy_scene: PackedScene) -> void:
	var arena: Node2D = Node2D.new()
	root.add_child(arena)
	arena.position = Vector2(4000, 4000)
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	arena.add_child(player)
	player.set_physics_process(false)
	player.set("current_hp", 10.0)
	player.set("shield_cells", 1.0)
	var threshold: float = float(player.call("get_defense"))
	_check(threshold >= 1.0, "反弹阈值包含般若之角防御")
	var enemy: Node2D = enemy_scene.instantiate() as Node2D
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.position = Vector2(48, 0)
	enemy.set("current_hp", 99.0)
	await create_timer(0.05).timeout
	var player_shape: Node2D = player.get_node("CollisionShape2D") as Node2D
	var bullets: Array[String] = [
		"res://scene/ranged_bullet.tscn",
		"res://scene/boss_bullet.tscn",
		"res://scene/chapter4/chapter4_projectile.gd",
		"res://scene/chapter5/rhodes_specialist_projectile.gd",
	]
	var parameters: Dictionary = CollectibleCatalog.row("C073").get("effect_parameters", {})
	var chance: float = float(parameters.get("reflection_chance", 0.0))
	_check(is_equal_approx(chance, 0.5), "般若之角反弹概率为50%")
	## 用必然触发值验证四类弹体的碰撞链，再恢复正式概率验证掷骰结果。
	parameters["reflection_chance"] = 1.0
	for path: String in bullets:
		var source: Resource = load(path)
		var bullet: Node2D = (source as PackedScene).instantiate() as Node2D if source is PackedScene else (source as Script).new() as Node2D
		bullet.call("setup", Vector2.LEFT, threshold - 0.25)
		bullet.set("speed", 100.0)
		bullet.position = player_shape.position + Vector2(22, 0)
		var hp: float = float(enemy.get("current_hp"))
		arena.add_child(bullet)
		await create_timer(0.24).timeout
		_check(is_instance_valid(bullet) and bullet.get("direction") == Vector2.RIGHT and int(bullet.get("collision_mask")) == 4, path + " 真实碰撞反弹")
		_check(float(player.get("current_hp")) == 10.0 and float(player.get("shield_cells")) == 1.0, "反弹免受血盾损失")
		await create_timer(0.5).timeout
		_check(float(enemy.get("current_hp")) < hp and enemy.get("last_damage_source").get_ref() == player, "反弹弹体归主控并能命中敌人")
		if is_instance_valid(bullet):
			bullet.queue_free()

	var combat: Script = load("res://scene/items/collectible_combat.gd") as Script
	_check(not bool(combat.call("reflects_weak_bullet", player, threshold)), "伤害等于防御不反弹")
	_check(not bool(combat.call("reflects_weak_bullet", ally, 0.5)), "非主控队员不反弹")
	_level(5)
	_check(not bool(combat.call("reflects_weak_bullet", player, threshold - 0.25)), "危机倍率在反弹阈值判定前应用")
	_level(2)
	parameters["reflection_chance"] = chance
	var expected: int = 0
	seed(1973)
	for roll: int in range(64):
		expected += int(randf() < 0.5)
	var reflections: int = 0
	seed(1973)
	for roll: int in range(64):
		reflections += int(combat.call("reflects_weak_bullet", player, threshold - 0.25))
	_check(reflections == expected and reflections > 0 and reflections < 64, "符合条件的子弹按50%判定免伤与反弹")

	var chapter_projectile: Script = load("res://scene/chapter4/chapter4_projectile.gd") as Script
	var incoming: Node2D = chapter_projectile.new() as Node2D
	incoming.call("setup", Vector2.LEFT, threshold - 0.25)
	arena.add_child(incoming)
	## 首次掷骰失败、第二次成功的种子，可发现第四层弹体误判两次。
	var failed_seed: int = -1
	for candidate: int in range(64):
		seed(candidate)
		if randf() >= 0.5 and randf() < 0.5:
			failed_seed = candidate
			break
	_check(failed_seed >= 0, "找到首掷失败、次掷成功的回归种子")
	seed(failed_seed)
	incoming.call("_on_body_entered", player)
	_check(incoming.is_queued_for_deletion() and not bool(incoming.get("reflected")) and float(player.get("shield_cells")) < 1.0, "单次判定失败后仍正常受击")
	arena.queue_free()

## 新普通藏品走实际角色、救援、拾取和清场入口。
func _ordinary_collectibles(manager: Node) -> void:
	var owned: Dictionary = {}
	var pool: Array[String] = []
	for entry: Dictionary in CollectibleCatalog.reward_rows():
		pool.append(str(entry.get("collectible_id", "")))
	for number: int in range(74, 82):
		var id: String = "C%03d" % number
		var row: Dictionary = CollectibleCatalog.row(id)
		var icon: Texture2D = load(str(row.get("icon_path"))) as Texture2D
		_check(pool.has(id) and row.get("rarity") == "普通" and icon != null and icon.get_size() == Vector2(64, 64), id + " 普通池和64像素图标")
		owned[id] = 1
	_gs.set("collectibles", owned)
	_gs.set("squad_controlled_role", "w")
	_level(2)
	var w: Node2D = _members[0] as Node2D
	var king: Node2D = _members[1] as Node2D
	var bone: Node2D = _members[2] as Node2D

	var wind: Node = (load("res://scene/chapter5/operator_boss_field.gd") as Script).new() as Node
	_room.add_child(wind)
	wind.set("kind", &"wind_domain")
	wind.set("duration", 4.0)
	wind.set("move_multiplier", 0.5)
	wind.set("damage_bonus", 0.5)
	var allies: Array[Node2D] = [w]
	var fields: Script = load("res://scene/chapter5/operator_field_effects.gd") as Script
	wind.call("step", 0.0, w.global_position, allies)
	_check(float(fields.call("slow_multiplier", w)) == 0.5, "仍受领域初段减速")
	wind.call("step", 3.01, w.global_position, allies)
	_check(float(fields.call("slow_multiplier", w)) == 1.0 and float(fields.call("damage_bonus", w)) == 0.5, "减速时间缩短四分之一且易伤仍在")
	wind.call("end_field")
	wind.queue_free()

	w.call("receive_centurion_wave", w.global_position - Vector2.RIGHT * 30.0)
	_check(is_equal_approx((w.get("_wave_push") as Vector2).length(), 6.0), "冲击波8像素击退缩短至6")
	w.call("receive_forced_displacement", Vector2(80, 0), 0.26)
	_check(is_equal_approx((w.get("_wave_push") as Vector2).length(), 60.0), "冲击炮击退缩短25%")
	w.call("receive_forced_displacement", Vector2(80, 0), 0.36, false)
	_check(is_equal_approx((w.get("_wave_push") as Vector2).length(), 80.0), "牵引保持原距离")
	w.call("_clear_centurion_control")

	w.set("is_invincible", false)
	w.set("current_hp", 10.0)
	w.set("shield_cells", 0.0)
	w.call("take_damage", 0.5, &"explosion")
	_check(float(w.get("current_hp")) == 10.0, "防爆衬片挡下本场首发半点伤害")
	w.set("is_invincible", false)
	w.call("take_damage", 0.5, &"explosion")
	_check(float(w.get("current_hp")) == 9.5, "本场第二次爆炸正常扣血")

	for member: Node in [w, king, bone]:
		var role: String = str(_gs.call("role_of", member))
		_gs.set("squad_controlled_role", role)
		var interval_method: String = "get_attack_interval" if role == "kingslayer" else "_get_effective_fire_interval"
		member.set("shield_cells", 0.0)
		var interval: float = float(member.call(interval_method))
		member.set("shield_cells", float(_gs.call("get_max_shield_cells", role)))
		_check(is_equal_approx(float(member.call(interval_method)), interval / 1.1), role + " 满盾普攻间隔缩短")
		_gs.set("squad_controlled_role", "w" if role != "w" else "skull")
		_check(is_equal_approx(float(member.call(interval_method)), interval), role + " 切走后不再加攻速")
	_gs.set("squad_controlled_role", "w")

	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	var config: Resource = (load("res://resources/pickups/pickup_config.gd") as Script).new()
	config.set("shield_cells", 1.0)
	pickup.set("config", config)
	_room.add_child(pickup)
	w.global_position = Vector2(4050, 4000)
	w.set("shield_cells", 0.0)
	var body: Node2D = w.get_node("CollisionShape2D") as Node2D
	pickup.global_position = body.global_position + Vector2(14, 0)
	_check(float(king.call("pickup_reach_scale")) == 1.0, "帆布包不扩大非主控拾取")
	w.call("_collect_extended_pickups")
	_check(pickup.is_queued_for_deletion() and float(w.get("shield_cells")) == 1.0, "主控拾取物理接触范围之外的即时道具")
	if not pickup.is_queued_for_deletion():
		pickup.queue_free()

	var rewards: Script = _rewards()
	var clean: Dictionary = rewards.call("ensure_loot", "test:clean_report", "normal", 0, 0, 73)
	_check(int(clean.get("clear_bonus_ingots")) == 2, "无人倒地奖励2源石锭")
	w.set("is_controlled", true)
	w.set("shield_cells", 0.0)
	king.global_position = w.global_position + Vector2(10, 0)
	bone.global_position = w.global_position + Vector2(100, 0)
	king.call("force_down")
	manager.call("_update_rescue", 10.0)
	_check(not bool(king.get("is_downed")) and float(w.get("shield_cells")) == 0.5, "本场首次主控救援恢复0.5护盾")
	king.call("force_down")
	manager.call("_update_rescue", 10.0)
	_check(not bool(king.get("is_downed")) and float(w.get("shield_cells")) == 0.5, "第二次手动救援不重复恢复")
	var rescued: Dictionary = rewards.call("ensure_loot", "test:rescued_report", "normal", 0, 0, 73)
	_check(int(rescued.get("clear_bonus_ingots")) == 0, "倒地后即便获救也无战报奖励")
	_gs.set("collectibles", {})

## 主流程。
func _run() -> void:
	await process_frame
	_gs = root.get_node("GameState")
	_gs.call("reset_run")
	_scaling_case()
	_extra_collectible_case()
	_loot_case()
	_reward_scaling_case()
	_count_case()
	_profile_case()
	_gs.set("kingslayer_unlocked", true)
	_gs.set("skullshatterer_unlocked", true)
	change_scene_to_file(ROOM_PATH)
	await scene_changed
	for index: int in range(14):
		await process_frame
		await physics_frame
	_room = current_scene
	var manager: Node = _room.get_node_or_null("MainlineSquad")
	_check(manager != null, "第三章房间有 MainlineSquad")
	if manager != null:
		_members = manager.get("members")
		manager.set_process(false)
		manager.set_physics_process(false)
		manager.set("cinematic", false)
		var spawner: Node = _room.get_node_or_null("WaveSpawner")
		if spawner != null:
			spawner.set_process(false)
		for member: Node in _members:
			member.set_physics_process(false)
		for ai: Node in manager.get("_ais"):
			ai.set_physics_process(false)
		await _room_case()
		_ordinary_collectibles(manager)
	await _finish()

## 清理并退出。
func _finish() -> void:
	paused = false
	_gs.call("reset_run")
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	await create_timer(3.7).timeout
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null:
		audio_manager.call("stop_bgm")
	await create_timer(0.1).timeout
	print("CRISIS_LEVELS checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
