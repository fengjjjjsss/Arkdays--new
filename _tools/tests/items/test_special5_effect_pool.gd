## ===== 五选一行为回归：资格过滤、确定性、请求隔离和耗尽 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_special5_effect_pool.gd
##
## 覆盖隐藏房（稀有度4保底）、高难基础、困难概率、全占领、商店五选一，以及前三层禁令、
## 单角色、显式槽位、候选耗尽等边界。每组固定请求×固定种子，逐项比较候选顺序、
extends "res://_tools/tests/support/test_harness.gd"

const SEEDS: Array[int] = [1, 7, 42, 1001, 20261019, 99991] ## 每组请求的固定种子。


## 延迟到首帧，保证 autoload 已就绪。
func _initialize() -> void:
	call_deferred("_run")


## 记录一条断言。
## 三人全部入队。
func _all() -> Dictionary:
	return {"w": true, "kingslayer": true, "skull": true}


## 核心III与攻击III均已满足的中后期构筑（Lv4 前置齐备）。
func _core3() -> Dictionary:
	return {"w": {"w_surprise": 3, "w_attack": 3}, "kingslayer": {"ks_wolf_fang": 3, "ks_attack": 3}, "skull": {"sk_bone_slash": 3, "sk_attack": 3}}


## 少量低阶构筑。
func _mid() -> Dictionary:
	return {"w": {"w_surprise": 1, "w_attack": 2}, "kingslayer": {"ks_attack": 1}, "skull": {}}


## 全系列满级：候选完全耗尽；keep_role 非空时该角色保持空构筑（部分档位耗尽）。
func _maxed(keep_role: String = "") -> Dictionary:
	var table: Dictionary = {"w": {}, "kingslayer": {}, "skull": {}}
	for value: Variant in EffectCatalog.all_series_ids():
		var series_id: String = str(value)
		var role: String = str(EffectCatalog.series_row(series_id).get("character", ""))
		if role == keep_role or not table.has(role):
			continue
		(table[role] as Dictionary)[series_id] = EffectCatalog.levels_of(series_id).size()
	return table


## 组装一份五选一请求；extra 覆盖默认字段。
func _five(chapter: int, lv4: bool, role_effects: Dictionary, extra: Dictionary = {}) -> Dictionary:
	var request: Dictionary = {"chapter": chapter, "stage": "final", "pool_type": EffectPoolEngine.POOL_HIGH, "size": 5, "role_effects": role_effects, "unlocked": _all(), "lv4_enabled": lv4, "protection": {}, "lv4_protection": {}, "starvation": {}}
	for key: Variant in extra.keys():
		request[key] = extra[key]
	return request


## 固定输入组：名称 → 请求。
func _cases() -> Dictionary:
	var starved: Dictionary = {"w": 0, "kingslayer": 2, "skull": 3}
	return {
		"hidden_ch4_core3": _five(4, true, _core3(), {"guaranteed_rarity": 4, "starvation": starved}),
		"hidden_ch4_empty": _five(4, true, {}, {"guaranteed_rarity": 4}),
		"extreme_base_ch4": _five(4, true, _mid(), {"starvation": starved}),
		"hard_roll_ch4_lv4_off": _five(4, false, _mid()),
		"hard_roll_ch2": _five(2, false, {}, {"max_rarity": 3, "unlocked": {"w": true, "kingslayer": true, "skull": false}}),
		"hard_roll_ch3": _five(3, false, _mid(), {"max_rarity": 3, "starvation": starved}),
		"all_capture_ch4": _five(4, true, {}, {"starvation": {"w": 1, "kingslayer": 1, "skull": 0}}),
		"all_capture_ch3": _five(3, true, _core3(), {"max_rarity": 3}),
		"shop_ch4": _five(4, true, _mid(), {"max_rarity": 0, "starvation": starved}),
		"shop_ch1": _five(1, true, {}, {"max_rarity": 1}),
		"ban_ch1_guaranteed4": _five(1, true, _core3(), {"guaranteed_rarity": 4}),
		"ban_ch2_guaranteed4": _five(2, true, _core3(), {"guaranteed_rarity": 4}),
		"ban_ch3_guaranteed4": _five(3, true, _core3(), {"guaranteed_rarity": 4}),
		"only_w_ch4": _five(4, true, _mid(), {"unlocked": {"w": true, "kingslayer": false, "skull": false}}),
		"late_stage_dev": _five(0, false, {}, {"stage": "late"}),
		"explicit_slots": _five(4, true, _core3(), {"slots": [{"min": 3, "high": true}, {"min": 2, "high": false}, {"min": 0, "high": true}, {"min": 3, "high": false}, {"min": 1, "high": false}]}),
		"exhausted_all": _five(4, true, _maxed()),
		"exhausted_except_skull": _five(4, true, _maxed("skull"), {"guaranteed_rarity": 4, "starvation": starved}),
	}


## 把一次生成规范化为可逐字比较的字符串（含随机数状态，确认消费次数一致）。
func _canonical(request: Dictionary, seed_value: int) -> String:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var result: Dictionary = EffectPoolEngine.generate(request.duplicate(true), rng)
	var record: Dictionary = {
		"effect_ids": result.get("effect_ids", []),
		"forced": result.get("forced", []),
		"degraded": result.get("degraded", 0),
		"log": result.get("log", []),
		"starvation": result.get("starvation", {}),
		"protection": result.get("protection", {}),
		"lv4_protection": result.get("lv4_protection", {}),
		"candidate_count": result.get("candidate_count", 0),
		"rng_state": str(rng.state),
	}
	return JSON.stringify(record, "", true)


## 当前目录里允许进 high_build 的全部效果等级。
func _run() -> void:
	await process_frame
	_check(EffectCatalog.ensure_loaded(), "registry loads")
	var cases: Dictionary = _cases()
	for name: Variant in cases.keys():
		var request: Dictionary = cases[name]
		var original: Dictionary = request.duplicate(true)
		for seed_value: int in SEEDS:
			var first: String = _canonical(request, seed_value)
			_check(first == _canonical(request, seed_value), str(name) + " same seed repeats complete output and RNG state")
			_check(request == original, str(name) + " generation does not mutate caller request")
			var result: Dictionary = JSON.parse_string(first)
			var ids: Array = result["effect_ids"]
			_check(ids.size() <= int(request["size"]), str(name) + " candidate count bounded")
			var seen: Dictionary = {}
			for value: Variant in ids:
				var row: Dictionary = EffectCatalog.effect_row(str(value))
				_check(not row.is_empty(), str(name) + " actual catalog entry")
				var series: String = str(row.get("series_id", ""))
				_check(not seen.has(series), str(name) + " each series offered once")
				seen[series] = true
				_check(bool((request["unlocked"] as Dictionary).get(str(row.get("character", "")), false)), str(name) + " locked roles excluded")
				if int(request.get("chapter", 0)) in [1, 2, 3] or not bool(request.get("lv4_enabled", false)):
					_check(int(row.get("rarity", 0)) < 4, str(name) + " rarity-four gate respected")
			if str(name) == "exhausted_all":
				_check(ids.is_empty(), "fully owned catalog has no further candidates")
	_test_real_entries()
	print("SPECIAL5_POOL_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


## Exercise actual callers and the requested hidden-room guarantee.
func _test_real_entries() -> void:
	_check(EffectPoolEngine.strategy_for_size(5) == EffectPoolEngine.STRATEGY_SPECIAL5, "实际5候选使用旧五选一路径")
	_check(EffectPoolEngine.strategy_for_size(4) == EffectPoolEngine.STRATEGY_STANDARD, "实际4候选即使旧 high_build 也走普通路径")
	_check(EffectPoolEngine.strategy_for_size(3) == EffectPoolEngine.STRATEGY_STANDARD, "实际3候选走普通路径")
	var hidden: Dictionary = _five(4, true, _core3(), {"guaranteed_rarity": 4})
	for seed_value: int in SEEDS:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed_value
		var result: Dictionary = EffectPoolEngine.generate(hidden, rng)
		var has4: bool = false
		for id: Variant in result.get("effect_ids", []):
			has4 = has4 or int(EffectCatalog.effect_row(str(id)).get("rarity", 0)) == 4
		_check(has4 and (result.get("effect_ids", []) as Array).size() == 5, "隐藏房五选一稀有度4保底仍成立（种子%d）" % seed_value)
