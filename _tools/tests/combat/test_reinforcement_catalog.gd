## ===== 第四层增援目录：章节隔离、升级前置与共享遗物 =====
extends "res://_tools/tests/support/test_harness.gd"

const SERIES: Dictionary = {"w": "w_compatriots", "kingslayer": "ks_usurp", "skull": "sk_reunion"}

## Autoload就绪后才验证状态与候选引擎。
func _initialize() -> void:
	_run.call_deferred()

## 收集失败而不中断后续独立案例。
## 新机制系列标记真实章节，所有等级概率恒定；直出上限按本局模式读取，III（稀有度4）必须顺序获得。
func _effects() -> void:
	var engine: Script = load("res://scene/items/effect_pool_engine.gd") as Script
	for role: String in SERIES:
		var id: String = str(SERIES[role])
		var entry: Dictionary = EffectCatalog.series_row(id)
		_check(entry.get("character", "") == role and int(entry.get("min_chapter", 0)) == 4, "series identity and chapter gate")
		var direct: int = EffectCatalog.direct_drop_level(id)
		_check(direct == (2 if role == "skull" else 1) and EffectCatalog.max_level(id) == 3, "mechanic requires sequential upgrades to III")
		for level: int in range(1, 4):
			var row: Dictionary = EffectCatalog.level_row(id, level)
			_check(int(row.get("rarity", 0)) == level + 1 and int(row.get("min_chapter", 0)) == 4, "I/II/III rarity and chapter metadata")
			_check(is_equal_approx(float(row.get("stats", {}).get("support_proc_chance", 0.0)), 0.33), "proc chance stays 0.33 at every level")
	var request: Dictionary = {"stage": "final", "pool_type": "high_build", "size": 5, "unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": {}, "lv4_enabled": true}
	for current: int in range(3):
		var owned: Dictionary = {}
		for role: String in SERIES:
			owned[role] = {str(SERIES[role]): current}
		request["role_effects"] = owned
		for chapter: int in range(6):
			request["chapter"] = chapter
			var candidates: Array = engine.call("candidate_weights", request)
			for role: String in SERIES:
				for level: int in range(1, 4):
					var effect_id: String = str(SERIES[role]) + "_%d" % level
					## 合法等级：高于已有，且不超过直出上限或恰为下一级。
					var legal: bool = level > current and (level <= EffectCatalog.direct_drop_level(str(SERIES[role])) or level == current + 1)
					var found: bool = candidates.any(func(row: Dictionary) -> bool: return str(row["effect_id"]) == effect_id)
					_check(found == (chapter >= 4 and legal), "real chapter and sequential prerequisites filter all levels")
		request.erase("chapter")
		var missing: Array = engine.call("candidate_weights", request)
		_check(not missing.any(func(row: Dictionary) -> bool: return str(row["effect_id"]).begins_with("w_compatriots") or str(row["effect_id"]).begins_with("ks_usurp") or str(row["effect_id"]).begins_with("sk_reunion")), "missing chapter never treats final stage as chapter four")
	request["chapter"] = 4
	request["role_effects"] = {"w": {"w_compatriots": 2}, "kingslayer": {"ks_usurp": 2}, "skull": {"sk_reunion": 2}}
	request["lv4_enabled"] = false
	## 第四层起所有候选都开放稀有度4，不需要请求自带Lv4资格。
	var open_ids: Array = []
	for candidate: Dictionary in engine.call("candidate_weights", request):
		open_ids.append(str(candidate["effect_id"]))
	_check(open_ids.has("w_compatriots_3") and open_ids.has("ks_usurp_3") and open_ids.has("sk_reunion_3"), "floor four opens III without lv4 flag")
	request["lv4_enabled"] = true
	for chapter: int in [1, 2, 3, 4]:
		request["chapter"] = chapter
		for seed_value: int in range(16):
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.seed = seed_value
			var generated: Dictionary = engine.call("generate", request, rng)
			for value: Variant in generated["effect_ids"]:
				var row: Dictionary = EffectCatalog.effect_row(str(value))
				_check(int(row.get("min_chapter", 0)) <= chapter, "generated reward/shop/event candidates honor chapter")

## 遗物来源与章节独立；真实场景回退必须先识别前三层商店路径。
func _collectibles(state: Node) -> void:
	for chapter: int in range(6):
		for source: String in ["general", "shop"]:
			var candidates: Array[Dictionary] = CollectibleCatalog.reward_rows(source, chapter)
			for id: String in ["C044", "C045"]:
				var found: bool = candidates.any(func(row: Dictionary) -> bool: return str(row["collectible_id"]) == id)
				_check(found == (chapter >= 4 and (id != "C044" or source == "shop")), "reinforcement relic source chapter isolation")
	for id: String in ["C044", "C045"]:
		var row: Dictionary = CollectibleCatalog.row(id)
		_check(bool(row.get("unique", false)) and bool(row.get("enabled", false)) and int(row.get("min_chapter", 0)) == 4, "relic unique enabled and chapter restricted")
		_check(str(row.get("acquisition_pool", "")) == ("shop" if id == "C044" else "general") and load(str(row["icon_path"])) is Texture2D, "relic source pool and loadable icon")
	## 目录规模随新藏品增长，这里只断言两件遗物带来的差值。
	var general_open: int = CollectibleCatalog.reward_rows("general", 4).size()
	var shop_open: int = CollectibleCatalog.reward_rows("shop", 4).size()
	state.collectibles = {"C044": 1, "C045": 1}
	for role: String in ["w", "kingslayer", "skull"]:
		_check(is_equal_approx(state.collectible_stat("support_interval_reduction", role), 2.0), "dispatch order reduces shared interval two seconds")
		_check(is_equal_approx(state.collectible_stat("support_squad_extra_members", role), 1.0), "roster expands every role squad by one")
	_check(CollectibleCatalog.reward_rows("general", 4).size() == general_open - 1 and CollectibleCatalog.reward_rows("shop", 4).size() == shop_open - 2, "owned new relics cannot repeat")
	state.collectibles.clear()
	var fixture: Node = Node.new()
	root.add_child(fixture)
	current_scene = fixture
	for chapter: int in [1, 2, 3, 4]:
		fixture.scene_file_path = "res://scene/chapter4/chapter4_shop_floor%d.tscn" % chapter
		_check(CollectibleCatalog.current_chapter() == chapter, "actual early shop scene overrides chapter4 folder")
		var candidates: Array[Dictionary] = CollectibleCatalog.reward_rows("shop")
		_check(candidates.size() == (shop_open if chapter == 4 else shop_open - 2), "implicit real shop chapter isolates new relics")
	fixture.scene_file_path = "res://scene/chapter4/chapter4_normal_1.tscn"
	_check(CollectibleCatalog.current_chapter() == 4 and CollectibleCatalog.reward_rows().size() == general_open, "real fourth layer reward enables both relics")
	fixture.scene_file_path = ""
	_check(CollectibleCatalog.current_chapter() == 0 and CollectibleCatalog.reward_rows().size() == general_open - 1, "unknown scene conservatively excludes restricted relics")
	current_scene = null
	fixture.free()

## 目录测试不推进真实游戏进度，不写永久银行文件。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.reset_run()
	_effects()
	_collectibles(state)
	state.reset_run()
	print("REINFORCEMENT_CATALOG_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 and checks > 0 else 1)
