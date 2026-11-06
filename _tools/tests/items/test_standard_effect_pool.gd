## ===== 普通3/4效果池（P5 standard）性质回归 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_standard_effect_pool.gd
##
## 只驱动纯逻辑引擎，不读写正式进度。覆盖 docs/effects.md「效果池抽取算法」：
## growth/build 同结果、size4 前缀=size3、旧 slots/保底/保护参数无效、同池不同系列、
## 基础稀有度→角色防饿死(1/1/1.15/1.3)→同档等概率、无同角色0.8降权、硬资格仍生效。
## 分布数字只是同一引擎的抽样观察，不代表战斗覆盖。
extends "res://_tools/tests/support/test_harness.gd"

const MECHANIC_ENTRIES: Array[String] = ["ks_intercept_1", "ks_laceration_1", "sk_camouflage_1", "sk_withdrawal_1", "sk_redeployment_1"] ## P1–P3 新增低阶机制入口。



## 延迟到首帧，保证 autoload 已就绪。
func _initialize() -> void:
	call_deferred("_run")


## 记录一条断言。
## 固定种子随机源。
func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


## 三人全部入队。
func _all() -> Dictionary:
	return {"w": true, "kingslayer": true, "skull": true}


## 各角色都有稀有度4合法候选的后期构筑。
func _core3() -> Dictionary:
	return {"w": {"w_surprise": 3, "w_attack": 3}, "kingslayer": {"ks_wolf_fang": 3, "ks_attack": 3}, "skull": {"sk_bone_slash": 3, "sk_attack": 3}}


## 指定角色全系列满级（该角色不再有任何候选）。
func _maxed_roles(roles: Array[String]) -> Dictionary:
	var table: Dictionary = {"w": {}, "kingslayer": {}, "skull": {}}
	for value: Variant in EffectCatalog.all_series_ids():
		var series_id: String = str(value)
		var role: String = str(EffectCatalog.series_row(series_id).get("character", ""))
		if roles.has(role):
			(table[role] as Dictionary)[series_id] = EffectCatalog.levels_of(series_id).size()
	return table


## 前置规则：W 的不合法候选改投低级效果，碎骨可直出稀有度3以内的高等级，弑君者维持逐级。
func _prerequisite_cases() -> void:
	var none: Dictionary = {"w": {}, "kingslayer": {}, "skull": {}}
	var surprise_pools: int = 0
	var illegal: int = 0
	var repeats: int = 0
	for seed_value: int in range(400):
		var seen: Dictionary = {}
		for id: Variant in _gen(_request(4, 4, none), seed_value)["effect_ids"]:
			var row: Dictionary = EffectCatalog.effect_row(str(id))
			var series: String = str(row["series_id"])
			if seen.has(series):
				repeats += 1
			seen[series] = true
			if str(row["character"]) == "w" and not (EffectCatalog.series_row(series).get("requires", {}) as Dictionary).is_empty():
				illegal += 1
			if id == "w_surprise_1":
				surprise_pools += 1
	check(illegal == 0, "W effects that need the clown box never appear before Surprise I (%d)" % illegal)
	check(repeats == 0, "stand-ins respect the no-repeat series rule (%d)" % repeats)
	check(surprise_pools >= 200, "blocked W rolls turn into Surprise I, so it is easy to find later (%d of 400 pools)" % surprise_pools)
	print("PREREQ surprise pools %d/400" % surprise_pools)
	var boxed: Dictionary = {"w": {"w_surprise": 1}, "kingslayer": {}, "skull": {}}
	var ids: Array[String] = _ids(_request(3, 4, boxed))
	check(ids.has("w_decoy_1") and not ids.has("w_decoy_2") and not ids.has("w_surprise_3"), "W upgrades stay strict; a skipped level is replaced by the legal lower level")
	var decoy_lower: bool = false
	for entry: Dictionary in EffectPoolEngine._build_candidates("final", EffectPoolEngine.POOL_BUILD, _all(), boxed, false, 4, 0, true):
		if str(entry.get("stands_in_for", "")) == "w_decoy_2":
			decoy_lower = str(entry["effect_id"]) == "w_decoy_1" and int(entry["rarity"]) == 3
	check(decoy_lower, "a blocked Decoy II roll offers Decoy I from the rarity tier it was drawn in")
	var chained: Array[Dictionary] = EffectPoolEngine._build_candidates("final", EffectPoolEngine.POOL_BUILD, _all(), none, false, 4, 0, true)
	check(chained.any(func(entry: Dictionary) -> bool: return str(entry.get("stands_in_for", "")) == "w_handoff_1" and str(entry["effect_id"]) == "w_surprise_1"), "prerequisite chains resolve to the first missing effect")
	check(not _ids(_request(3, 1, none, {"max_rarity": 1})).has("w_surprise_1"), "a stand-in still obeys the floor rarity cap")
	var open: Array[String] = _ids(_request(3, 4, none, {"lv4_enabled": true}))
	check(open.has("sk_bone_slash_3") and open.has("sk_ambush_2") and open.has("sk_camouflage_2"), "skull can draw higher levels directly because it joins late")
	check(not open.has("sk_bone_slash_4") and not open.has("sk_ambush_3"), "skull rarity 4 levels still need the level below")
	check(not open.has("sk_high_ground_2"), "a direct drop cannot skip a crisis-locked lower level")
	check(not open.has("ks_wolf_fang_2") and not open.has("ks_raiders_1"), "kingslayer keeps its strict prerequisites without stand-ins")
	check(EffectCatalog.skipped_level_lines("sk_bone_slash", 0, 3).size() == 2 and EffectCatalog.skipped_level_lines("sk_bone_slash", 1, 3).size() == 1 and EffectCatalog.skipped_level_lines("sk_bone_slash", 2, 3).is_empty(), "details list only the levels the direct drop skipped")
	check(EffectCatalog.skipped_level_lines("sk_attack", 0, 3).is_empty(), "numeric levels stand alone in the details")


## 普通请求（第四层奖励沿用 stage=final）。
func _request(size: int, chapter: int = 4, role_effects: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	var request: Dictionary = {"chapter": chapter, "stage": "final", "pool_type": EffectPoolEngine.POOL_BUILD, "size": size, "role_effects": role_effects, "unlocked": _all(), "lv4_enabled": false, "starvation": {}}
	for key: Variant in extra.keys():
		request[key] = extra[key]
	return request


## 一次生成（请求深拷贝，避免互相污染）。
func _gen(request: Dictionary, seed_value: int) -> Dictionary:
	return EffectPoolEngine.generate(request.duplicate(true), _rng(seed_value))


## 合法候选 id 集合。
func _ids(request: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for entry: Dictionary in EffectPoolEngine.candidate_weights(request):
		ids.append(str(entry["effect_id"]))
	return ids


## 效果行字段。
func _field(effect_id: String, key: String) -> String:
	return str(EffectCatalog.effect_row(effect_id).get(key, ""))


## 汇总入口。
func _run() -> void:
	await process_frame
	_check(EffectCatalog.ensure_loaded(), "注册表可加载")
	_test_aliases_and_prefix()
	_test_ignored_inputs()
	_test_entries_and_eligibility()
	_test_series_and_shapes()
	_test_role_weights()
	_test_starvation_updates()
	_test_shortage()
	_test_rarity_distribution()
	_prerequisite_cases()
	_test_lv4_switch()
	_report_shares()
	print("STANDARD_POOL_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


## 性质1/2：growth 与 build 同结果；同初始状态两份副本，size4 的前3项等于 size3。
func _test_aliases_and_prefix() -> void:
	var starved: Dictionary = {"w": 0, "kingslayer": 2, "skull": 3}
	var alias_same: int = 0
	var prefix_same: int = 0
	for index: int in range(300):
		var chapter: int = [2, 3, 4][index % 3]
		var build: Dictionary = _request(3, chapter, {}, {"starvation": starved, "max_rarity": 3 if chapter < 4 else 0})
		var growth: Dictionary = build.duplicate(true)
		growth["pool_type"] = EffectPoolEngine.POOL_GROWTH
		var high4: Dictionary = build.duplicate(true)
		high4["pool_type"] = EffectPoolEngine.POOL_HIGH
		high4["size"] = 4
		var three: Dictionary = _gen(build, 9000 + index)
		var four: Dictionary = _gen(high4, 9000 + index)
		if _gen(growth, 9000 + index) == three:
			alias_same += 1
		if (four["effect_ids"] as Array).slice(0, 3) == three["effect_ids"]:
			prefix_same += 1
	_check(alias_same == 300, "growth 与 build 同请求同种子结果与顺序完全相同（%d/300）" % alias_same)
	_check(prefix_same == 300, "实际4候选（即使旧 high_build）前3项与三选一一致（%d/300）" % prefix_same)
	_check(EffectPoolEngine.eligibility_pool(_request(4, 4, {}, {"pool_type": EffectPoolEngine.POOL_HIGH})) == EffectPoolEngine.POOL_BUILD, "实际4候选的资格池是普通池")
	_check(_ids(_request(3)) == _ids(_request(3, 4, {}, {"pool_type": EffectPoolEngine.POOL_GROWTH})), "growth/build 候选集合相同")
	_check(_ids(_request(3)) == _ids(_request(4, 4, {}, {"pool_type": EffectPoolEngine.POOL_HIGH})), "三选一与四选一候选集合相同")


## 性质3：普通请求塞 slots/min/high/guaranteed_rarity/旧保护计数/构筑标签，结果不变。
func _test_ignored_inputs() -> void:
	var same: int = 0
	for index: int in range(200):
		var plain: Dictionary = _request(4, 4, _core3(), {"lv4_enabled": index % 2 == 0})
		var noisy: Dictionary = plain.duplicate(true)
		noisy["slots"] = [{"min": 3, "high": true}, {"min": 3, "high": true}, {"min": 2, "high": true}, {"min": 3, "high": true}]
		noisy["guaranteed_rarity"] = 4
		noisy["protection"] = {"w_surprise": 999}
		noisy["lv4_protection"] = {"w_surprise": 999}
		noisy["tag_profile"] = {"攻击": 999}
		var a: Dictionary = _gen(plain, 300 + index)
		var b: Dictionary = _gen(noisy, 300 + index)
		if a == b and (b["forced"] as Array).is_empty() and int(b["degraded"]) == 0:
			same += 1
	_check(same == 200, "旧槽位/保底/保护/标签参数对普通池无效（%d/200）" % same)
	var request: Dictionary = _request(3, 3, {}, {"guaranteed_rarity": 4, "max_rarity": 3})
	for index: int in range(200):
		for id: Variant in _gen(request, index)["effect_ids"]:
			_check(int(_field(str(id), "rarity")) < 4, "guaranteed_rarity=4 不能把稀有度4塞进前三层普通池")


## A：空构筑三选一含低阶机制入口；跨系列前置、越级、章节上限仍是硬限制。
func _test_entries_and_eligibility() -> void:
	var empty_ids: Array[String] = _ids(_request(3))
	for id: String in MECHANIC_ENTRIES:
		_check(empty_ids.has(id), "空构筑三选一资格含 %s" % id)
	_check(not empty_ids.has("w_fuse_1") and not empty_ids.has("w_relay_1"), "引信/接力没有小丑盒子时不进候选")
	var with_box: Array[String] = _ids(_request(3, 4, {"w": {"w_surprise": 1}}))
	_check(with_box.has("w_fuse_1") and with_box.has("w_relay_1"), "有惊喜I后引信I/接力I进入候选")
	for id: String in empty_ids:
		var direct: int = mini(int(EffectCatalog.series_row(_field(id, "series_id")).get("max_direct_drop_level", 1)), 3)
		_check(int(_field(id, "level")) <= direct, "空构筑只出最高直出等级以内（%s）" % id)
	_check(not empty_ids.has("w_surprise_2"), "核心系列禁止跳级")
	var numeric_seen: bool = false
	var mechanic_seen: bool = false
	for id: String in empty_ids:
		if _field(id, "kind") == EffectCatalog.KIND_NUMERIC:
			numeric_seen = true
		else:
			mechanic_seen = true
	_check(numeric_seen and mechanic_seen, "数值与机制在同一普通资格池")
	for id: String in _ids(_request(3, 1, {}, {"max_rarity": 1})):
		_check(int(_field(id, "rarity")) == 1, "第一层庞贝前上限1：%s" % id)
	var owned: Array[String] = _ids(_request(3, 4, {"w": {"w_attack": 2}}))
	_check(not owned.has("w_attack_1") and not owned.has("w_attack_2") and owned.has("w_attack_3"), "已拥有同级/低级被过滤，合法更高升级可出现")
	var w_only: Dictionary = _request(3, 4, {}, {"unlocked": {"w": true, "kingslayer": false, "skull": false}})
	for id: String in _ids(w_only):
		_check(_field(id, "character") == "w", "未入队角色不进候选")


## 性质4/5：同池系列互不相同；允许同角色多系列、全数值、全机制、全低阶（无 min 槽）。
func _test_series_and_shapes() -> void:
	var duplicate_series: int = 0
	var same_role_multi: int = 0
	var all_numeric: int = 0
	var all_mechanic: int = 0
	var all_rarity1: int = 0
	for index: int in range(3000):
		var request: Dictionary = _request(3 + index % 2, 4, {}, {"stage": "trio_joined" if index % 3 == 0 else "final"})
		var ids: Array = _gen(request, 40000 + index)["effect_ids"]
		var series: Dictionary = {}
		var roles: Dictionary = {}
		var numeric: int = 0
		var rarity1: int = 0
		for value: Variant in ids:
			var id: String = str(value)
			if series.has(_field(id, "series_id")):
				duplicate_series += 1
			series[_field(id, "series_id")] = true
			roles[_field(id, "character")] = int(roles.get(_field(id, "character"), 0)) + 1
			numeric += 1 if _field(id, "kind") == EffectCatalog.KIND_NUMERIC else 0
			rarity1 += 1 if int(_field(id, "rarity")) == 1 else 0
		for count: Variant in roles.values():
			if int(count) >= 2:
				same_role_multi += 1
				break
		all_numeric += 1 if numeric == ids.size() else 0
		all_mechanic += 1 if numeric == 0 else 0
		all_rarity1 += 1 if rarity1 == ids.size() else 0
	_check(duplicate_series == 0, "同池没有同系列两个等级（重复%d）" % duplicate_series)
	_check(same_role_multi > 0, "允许同一角色占多个不同系列（%d池）" % same_role_multi)
	_check(all_numeric > 0 and all_mechanic > 0, "全数值池与全机制池都可合法出现（%d/%d）" % [all_numeric, all_mechanic])
	_check(all_rarity1 > 0, "三人刚集齐阶段也可全低阶，无最低档槽保底（%d池）" % all_rarity1)
	print("STANDARD_SHAPES pools=3000 same_role_multi=%d all_numeric=%d all_mechanic=%d all_rarity1=%d" % [same_role_multi, all_numeric, all_mechanic, all_rarity1])


## B：角色权重只有 1/1/1.15/1.3；普通池不乘0.8，旧五选一仍乘；同档效果等概率。
func _test_role_weights() -> void:
	var expected: Array[float] = [1.0, 1.0, 1.15, 1.3, 1.3]
	var none_chosen: Array[String] = []
	for misses: int in range(5):
		_check(is_equal_approx(EffectPoolEngine.role_weight("skull", none_chosen, {"skull": misses}, false), expected[misses]), "连续%d次未出现 → %.2f" % [misses, expected[misses]])
	var chosen: Array[String] = ["sk_attack_1", "sk_shield_1"]
	_check(is_equal_approx(EffectPoolEngine.role_weight("skull", chosen, {"skull": 3}, false), 1.3), "普通池本池已出现两次仍是1.3，不乘0.8")
	_check(is_equal_approx(EffectPoolEngine.role_weight("skull", chosen, {"skull": 3}, true), 1.3 * 0.64), "旧五选一同角色降权保持")
	var request: Dictionary = _request(3)
	var candidates: Array[Dictionary] = []
	for entry: Dictionary in EffectPoolEngine.candidate_weights(request):
		candidates.append(EffectCatalog.effect_row(str(entry["effect_id"])))
	var starvation: Dictionary = {"w": 0, "kingslayer": 1, "skull": 3}
	var counts: Dictionary = {}
	var per_effect: Dictionary = {}
	var trials: int = 30000
	var skull_chosen: Array[String] = ["sk_attack_1"]
	for index: int in range(trials):
		var pick: String = EffectPoolEngine._pick(candidates, skull_chosen, 2, _rng(70000 + index), starvation, false)
		counts[_field(pick, "character")] = int(counts.get(_field(pick, "character"), 0)) + 1
		if _field(pick, "character") == "w":
			per_effect[pick] = int(per_effect.get(pick, 0)) + 1
	var skull_share: float = float(counts.get("skull", 0)) / float(trials)
	_check(absf(skull_share - 1.3 / 3.3) < 0.012, "按1/1/1.3抽角色且已选碎骨不降权（碎骨 %.4f，期望 %.4f）" % [skull_share, 1.3 / 3.3])
	var w_total: int = int(counts.get("w", 0))
	var w_effects: int = per_effect.size()
	var worst: float = 0.0
	for value: Variant in per_effect.values():
		worst = maxf(worst, absf(float(value) / float(w_total) - 1.0 / float(w_effects)))
	_check(w_effects >= 3 and worst < 0.02, "W稀有度2的%d个效果等概率（最大偏差 %.4f）" % [w_effects, worst])


## B：整池结束后统一更新；出现清零、有候选才+1、无候选与未入队不累计、缓存外不重复。
func _test_starvation_updates() -> void:
	var request: Dictionary = _request(3, 4, _maxed_roles(["skull"]), {"starvation": {"w": 2, "kingslayer": 1, "skull": 2}, "unlocked": {"w": true, "kingslayer": true, "skull": true}})
	for index: int in range(40):
		var result: Dictionary = _gen(request, 500 + index)
		var appeared: Dictionary = {}
		for id: Variant in result["effect_ids"]:
			appeared[_field(str(id), "character")] = true
		var counters: Dictionary = result["starvation"]
		_check(int(counters.get("skull", -1)) == 2, "碎骨没有合法候选时不累计虚假饿死")
		for role: String in ["w", "kingslayer"]:
			var before: int = {"w": 2, "kingslayer": 1}[role]
			_check(int(counters.get(role, -1)) == (0 if appeared.has(role) else before + 1), "%s 出现清零/未出现+1" % role)
	var locked: Dictionary = _request(3, 4, {}, {"unlocked": {"w": true, "kingslayer": false, "skull": false}})
	_check(not (_gen(locked, 1)["starvation"] as Dictionary).has("kingslayer"), "未入队角色不记饿死")
	var exhausted: Dictionary = _request(3, 4, _maxed_roles(["w", "kingslayer", "skull"]), {"starvation": {"w": 1, "kingslayer": 1, "skull": 1}})
	var none: Dictionary = _gen(exhausted, 5)
	_check((none["effect_ids"] as Array).is_empty() and none["starvation"] == {"w": 1, "kingslayer": 1, "skull": 1}, "整池耗尽安全返回空且不产生无意义计数")


## A：不足3/4时返回实际数量，不重复系列、不越档补位。
func _test_shortage() -> void:
	var table: Dictionary = _maxed_roles(["kingslayer", "skull"])
	var w_full: Dictionary = _maxed_roles(["w"])
	var w_table: Dictionary = w_full["w"]
	var kept: Array[String] = ["w_attack", "w_defense"]
	for key: String in kept:
		w_table.erase(key)
	table["w"] = w_table
	var request: Dictionary = _request(4, 4, table)
	var legal: Array[String] = _ids(request)
	var series: Dictionary = {}
	for id: String in legal:
		series[_field(id, "series_id")] = true
	for index: int in range(50):
		var ids: Array = _gen(request, 800 + index)["effect_ids"]
		_check(ids.size() == series.size(), "只剩%d个系列时返回%d项不补位（实际%d）" % [series.size(), series.size(), ids.size()])


## C：受控输入下第一位抽到的稀有度档符合基础概率（各档都有合法候选；W 的低级代替效果仍算所抽档位）；章节表沿用既有阶段表。
func _test_rarity_distribution() -> void:
	var cases: Array = [[4, true, [10.0, 70.0, 18.0, CrisisLevel.floor4_rarity4_weight()]], [2, false, [10.0, 72.0, 18.0, 0.0]]]
	for spec: Array in cases:
		var chapter: int = int(spec[0])
		var request: Dictionary = _request(3, chapter, _core3(), {"lv4_enabled": bool(spec[1]), "max_rarity": 0 if chapter == 4 else 3})
		var counts: Array[int] = [0, 0, 0, 0, 0]
		var trials: int = 20000
		for index: int in range(trials):
			var first: String = str((_gen(request, 100000 + index)["log"] as Array)[0])
			counts[int(first.split("稀有度")[1].split(" ")[0])] += 1
		var weights: Array = spec[2]
		var total: float = 0.0
		for value: Variant in weights:
			total += float(value)
		for rarity: int in range(1, 5):
			var expected: float = float(weights[rarity - 1]) / total
			var actual: float = float(counts[rarity]) / float(trials)
			var sigma: float = sqrt(maxf(expected * (1.0 - expected), 1e-9) / float(trials))
			_check(absf(actual - expected) <= 4.0 * sigma + 0.001, "第%d层第一位稀有度%d %.4f≈%.4f" % [chapter, rarity, actual, expected])
		print("STANDARD_FIRST_SLOT_RARITY chapter=%d counts=%s" % [chapter, str(counts)])


## C：第四层起稀有度4恒开放，与请求资格无关；前三层禁令不变。
func _test_lv4_switch() -> void:
	var off: int = 0
	var on: int = 0
	var early: int = 0
	for index: int in range(4000):
		for id: Variant in _gen(_request(4, 4, _core3()), 200000 + index)["effect_ids"]:
			off += 1 if int(_field(str(id), "rarity")) == 4 else 0
		for id: Variant in _gen(_request(4, 4, _core3(), {"lv4_enabled": true}), 200000 + index)["effect_ids"]:
			on += 1 if int(_field(str(id), "rarity")) == 4 else 0
		for id: Variant in _gen(_request(4, 3, _core3(), {"lv4_enabled": true, "max_rarity": 3}), 200000 + index)["effect_ids"]:
			early += 1 if int(_field(str(id), "rarity")) == 4 else 0
	_check(off > 0, "第四层普通 lv4_enabled=false 同样可出现稀有度4（%d次/16000候选）" % off)
	_check(on > 0, "带 Lv4 资格的四选一可按基础概率出现稀有度4（%d次/16000候选）" % on)
	_check(early == 0, "前三层即使开 Lv4 也不出现稀有度4")
	print("STANDARD_LV4 special4_lv4_candidates=%d of 16000" % on)


## 观察数据：普通三选一中数值/机制占比与角色分布（报告用，不作为目标断言）。
func _report_shares() -> void:
	var specs: Dictionary = {"ch4_empty": _request(3, 4), "ch2_empty": _request(3, 2, {}, {"max_rarity": 3}), "ch4_mid": _request(3, 4, {"w": {"w_surprise": 1, "w_attack": 2}, "kingslayer": {"ks_attack": 1, "ks_intercept": 1}, "skull": {"sk_attack": 1}})}
	for key: Variant in specs.keys():
		var kinds: Dictionary = {}
		var roles: Dictionary = {}
		var rarities: Dictionary = {}
		var total: int = 0
		for index: int in range(5000):
			for id: Variant in _gen(specs[key] as Dictionary, 300000 + index)["effect_ids"]:
				var effect_id: String = str(id)
				kinds[_field(effect_id, "kind")] = int(kinds.get(_field(effect_id, "kind"), 0)) + 1
				roles[_field(effect_id, "character")] = int(roles.get(_field(effect_id, "character"), 0)) + 1
				rarities[_field(effect_id, "rarity")] = int(rarities.get(_field(effect_id, "rarity"), 0)) + 1
				total += 1
		print("STANDARD_SHARE %s candidates=%d kinds=%s roles=%s rarities=%s" % [str(key), total, str(kinds), str(roles), str(rarities)])
