## ===== 效果池生成引擎回归：Eligibility / 五选一旧槽位与保底 / 权重 / 防饿死 / 去核心推荐 / 严格稀有度 / 系列互斥 / 确定性 =====
## P5：普通3/4候选的细节性质见 test_standard_effect_pool.gd，五选一逐项快照见 test_special5_effect_pool.gd。
## 运行: godot --headless --path . --script res://_tools/tests/items/test_effect_pool_engine.gd
##
## 引擎是纯逻辑（不读场景、不写 GameState），所以这里用固定种子反复驱动它做统计断言。
## 规格：docs/effects.md 第八~十九节 + 附录 A。
extends "res://_tools/tests/support/test_harness.gd"



func _initialize() -> void:
	call_deferred("_run")


func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _request(stage: String, pool_type: String, unlocked: Dictionary, role_effects: Dictionary,
		size: int = 3) -> Dictionary:
	return {
		"stage": stage, "pool_type": pool_type, "size": size,
		"unlocked": unlocked, "role_effects": role_effects,
		"protection": {}, "lv4_protection": {}, "starvation": {},
	}


func _all_unlocked() -> Dictionary:
	return {"w": true, "kingslayer": true, "skull": true}


func _count_character(results: Array, character: String) -> int:
	var total: int = 0
	for result: Dictionary in results:
		for effect_id: String in result.get("effect_ids", []):
			var row: Dictionary = EffectCatalog.effect_row(effect_id)
			if str(row.get("character", "")) == character:
				total += 1
	return total


func _run() -> void:
	await process_frame
	_check(EffectCatalog.ensure_loaded(), "注册表可加载")

	_test_slots()
	_test_eligibility()
	_test_determinism()
	_test_rarity_floor()
	_test_weights()
	_test_starvation()
	_test_core_protection()
	_test_lv4_force()
	_test_degradation()
	_test_floor4_rates()

	print("POOL_ENGINE_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


# ---------------------------------------------------------------- 槽位

## 旧五选一与调试调用仍使用 default_slots（普通3/4不读它）。
func _test_slots() -> void:
	var late: Array = EffectPoolEngine.default_slots("late", EffectPoolEngine.POOL_HIGH, 4)
	_check(late.size() == 4 and int((late[0] as Dictionary).get("min", -1)) == 0
		and int((late[1] as Dictionary).get("min", -1)) == 2
		and int((late[2] as Dictionary).get("min", -1)) == 3
		and int((late[3] as Dictionary).get("min", -1)) == 3, "后期四选一 = 0/2/3/3")
	var final_slots: Array = EffectPoolEngine.default_slots("final", EffectPoolEngine.POOL_HIGH, 4)
	_check(bool((final_slots[3] as Dictionary).get("high", false)), "最终阶段最后一个槽是高阶槽")
	var joined: Array = EffectPoolEngine.default_slots("trio_joined", EffectPoolEngine.POOL_BUILD, 3)
	_check(int((joined[2] as Dictionary).get("min", -1)) == 2, "三人刚集齐：最后一槽至少 Lv2")
	var chapter_one: Array = EffectPoolEngine.default_slots("chapter1", EffectPoolEngine.POOL_GROWTH, 3)
	_check(int((chapter_one[0] as Dictionary).get("min", -1)) == 0, "第一章没有保底槽")


# ---------------------------------------------------------------- Eligibility

func _test_eligibility() -> void:
	## Lv4 未开启：任何池都不许出现 Lv4
	var request: Dictionary = _request("late", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {})
	var found_lv4: bool = false
	for index: int in range(40):
		var result: Dictionary = EffectPoolEngine.generate(request, _rng(index + 1))
		for effect_id: String in result.get("effect_ids", []):
			if int(EffectCatalog.effect_row(effect_id).get("rarity", 0)) >= 4:
				found_lv4 = true
	_check(not found_lv4, "Lv4 未开启时不会出现在任何候选里")

	## 未解锁的角色不参与
	var only_w: Dictionary = {"w": true, "kingslayer": false, "skull": false}
	var other_found: bool = false
	for index: int in range(30):
		var result: Dictionary = EffectPoolEngine.generate(
			_request("late", EffectPoolEngine.POOL_BUILD, only_w, {}), _rng(100 + index))
		for effect_id: String in result.get("effect_ids", []):
			if str(EffectCatalog.effect_row(effect_id).get("character", "")) != "w":
				other_found = true
	_check(not other_found, "只解锁 W 时不会出现其他角色的词条")

	## P5 规则变化：growth 只是普通池别名，与 build 同结果，数值与机制共用资格（原断言“成长池只出纯数值”作废）
	var growth_has_mechanic: bool = false
	var alias_identical: bool = true
	for index: int in range(30):
		var result: Dictionary = EffectPoolEngine.generate(
			_request("late", EffectPoolEngine.POOL_GROWTH, _all_unlocked(), {}), _rng(200 + index))
		var build: Dictionary = EffectPoolEngine.generate(
			_request("late", EffectPoolEngine.POOL_BUILD, _all_unlocked(), {}), _rng(200 + index))
		alias_identical = alias_identical and result == build
		for effect_id: String in result.get("effect_ids", []):
			if str(EffectCatalog.effect_row(effect_id).get("kind", "")) != EffectCatalog.KIND_NUMERIC:
				growth_has_mechanic = true
	_check(growth_has_mechanic and alias_identical, "成长池与构筑池同结果且可出机制")

	## 追赶区：第一章最多直出 I，后期可到 III
	var ids_chapter_one: Array = _eligible_ids("chapter1", {})
	var ids_late: Array = _eligible_ids("late", {})
	_check(not ids_chapter_one.has("w_attack_2") and not ids_chapter_one.has("w_attack_3"),
		"第一章不能直出攻击II/III")
	_check(ids_late.has("w_attack_2") and ids_late.has("w_attack_3"), "后期可以直出攻击II/III")
	_check(not ids_late.has("w_attack_4") and not ids_late.has("w_attack_5"), "未拥有攻击III 时不能直出 IV/V")

	## 投资区：已有攻击III 时，只能顺序拿 IV（后期），V 仍需先拿 IV
	var owned_three: Dictionary = {"w": {"w_attack": 3}}
	var ids_from_three: Array = _eligible_ids("late", owned_three)
	_check(ids_from_three.has("w_attack_4") and not ids_from_three.has("w_attack_5"),
		"已有攻击III 时只能拿到攻击IV（顺序）")
	_check(not ids_from_three.has("w_attack_1"), "覆盖式：已有更高等级时不再出低等级")

	## 核心系列严格逐级：惊喜I 合法性由 stage 决定（min_stage 1），惊喜II 必须已有 I
	var ids_no_surprise: Array = _eligible_ids("trio_joined", {})
	_check(ids_no_surprise.has("w_surprise_1") and not ids_no_surprise.has("w_surprise_2"),
		"核心系列禁止跳级（没有惊喜I 就没有惊喜II）")


## 用"权重查询"把某个阶段/已有效果下的合法 effect_id 列出来（比反复随机更直接）。
func _eligible_ids(stage: String, role_effects: Dictionary) -> Array:
	var weights: Array = EffectPoolEngine.candidate_weights(_request(stage, EffectPoolEngine.POOL_BUILD,
		_all_unlocked(), role_effects))
	var ids: Array = []
	for entry: Dictionary in weights:
		ids.append(str(entry.get("effect_id", "")))
	var growth: Array = EffectPoolEngine.candidate_weights(_request(stage, EffectPoolEngine.POOL_GROWTH,
		_all_unlocked(), role_effects))
	for entry: Dictionary in growth:
		ids.append(str(entry.get("effect_id", "")))
	return ids


# ---------------------------------------------------------------- 确定性

func _test_determinism() -> void:
	var request: Dictionary = _request("late", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 4)
	var first: Dictionary = EffectPoolEngine.generate(request, _rng(7))
	var second: Dictionary = EffectPoolEngine.generate(request, _rng(7))
	_check(first.get("effect_ids") == second.get("effect_ids"), "同种子同请求 → 同结果（可回归）")
	var third: Dictionary = EffectPoolEngine.generate(request, _rng(8))
	_check(third.get("effect_ids") != first.get("effect_ids") or first.get("effect_ids").size() == 0,
		"不同种子通常会给出不同结果")


# ---------------------------------------------------------------- 稀有度保底

func _test_rarity_floor() -> void:
	## P5：旧槽位只留给实际五选一。三人中期五选一 = 2 普通 / 1 至少 Lv2 / 2 至少 Lv3
	var request: Dictionary = _request("trio_mid", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 5)
	var violated: int = 0
	var generated: int = 0
	var unfloored_four: int = 0
	for index: int in range(120):
		var four: Dictionary = EffectPoolEngine.generate(_request("trio_mid", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 4), _rng(300 + index))
		var four_three: int = 0
		for effect_id: String in four.get("effect_ids", []):
			four_three += 1 if int(EffectCatalog.effect_row(effect_id).get("rarity", 0)) >= 3 else 0
		unfloored_four += 1 if four_three == 0 else 0
		var result: Dictionary = EffectPoolEngine.generate(request, _rng(300 + index))
		var ids: Array = result.get("effect_ids", [])
		if ids.size() < 5:
			continue
		generated += 1
		var rarities: Array = []
		for effect_id: String in ids:
			rarities.append(int(EffectCatalog.effect_row(effect_id).get("rarity", 0)))
		rarities.sort()
		## 至少一个 ≥3 且至少两个 ≥2（槽位 2/3 的保底）
		var at_least_two: int = 0
		var at_least_three: int = 0
		for value: Variant in rarities:
			if int(value) >= 2:
				at_least_two += 1
			if int(value) >= 3:
				at_least_three += 1
		if at_least_three < 2 or at_least_two < 3:
			violated += 1
	_check(generated > 20, "三人中期五选一能稳定生成满池（%d 次）" % generated)
	_check(violated == 0, "五选一旧保底槽生效：至少 Lv3 ×2、至少 Lv2 ×3（违反 %d 次）" % violated)
	_check(unfloored_four > 0, "实际四选一不再有隐藏 Lv3 保底槽（无 Lv3 的四选一 %d 次）" % unfloored_four)


# ---------------------------------------------------------------- 权重

func _test_weights() -> void:
	var plain: Dictionary = _request("final",EffectPoolEngine.POOL_BUILD,_all_unlocked(),{},4)
	var boosted: Dictionary = plain.duplicate(true)
	boosted["tag_profile"] = {"攻击":999,"破防":999}
	boosted["protection"] = {"w_surprise":999}
	boosted["lv4_protection"] = {"w_surprise":999}
	for index: int in range(40):
		_check(EffectPoolEngine.generate(plain,_rng(index))["effect_ids"] == EffectPoolEngine.generate(boosted,_rng(index))["effect_ids"],"构筑标签与旧保护计数不影响抽取")
	_check(EffectPoolEngine.weight_for("w_attack_1",plain) == EffectPoolEngine.weight_for("w_surprise_1",boosted),"同档效果无核心或系列推荐倍率")



func _test_starvation() -> void:
	var request: Dictionary = _request("late", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 4)
	var base_results: Array = []
	for index: int in range(200):
		base_results.append(EffectPoolEngine.generate(request, _rng(500 + index)))
	var base_skull: int = _count_character(base_results, "skull")
	var starved_request: Dictionary = _request("late", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 4)
	starved_request["starvation"] = {"skull": 3}
	var starved_results: Array = []
	for index: int in range(200):
		starved_results.append(EffectPoolEngine.generate(starved_request, _rng(500 + index)))
	var starved_skull: int = _count_character(starved_results, "skull")
	_check(starved_skull > base_skull,
		"连续缺席后碎骨出现次数上升（%d → %d）" % [base_skull, starved_skull])
	## 出现即清零 / 未出现则 +1
	var appeared_request: Dictionary = _request("late", EffectPoolEngine.POOL_HIGH, _all_unlocked(), {}, 4)
	appeared_request["starvation"] = {"w": 0, "kingslayer": 0, "skull": 0}
	var result: Dictionary = EffectPoolEngine.generate(appeared_request, _rng(11))
	var starvation: Dictionary = result.get("starvation", {})
	var zeroed: bool = false
	for effect_id: String in result.get("effect_ids", []):
		var character: String = str(EffectCatalog.effect_row(effect_id).get("character", ""))
		if int(starvation.get(character, -1)) == 0:
			zeroed = true
	_check(zeroed, "出现的角色计数清零")


# ---------------------------------------------------------------- 核心保护

func _test_core_protection() -> void:
	for index: int in range(100):
		var request: Dictionary = _request("final",EffectPoolEngine.POOL_BUILD,_all_unlocked(),{},4)
		var result: Dictionary = EffectPoolEngine.generate(request,_rng(index+700))
		var series: Array[String] = []
		for id: String in result["effect_ids"]:
			var key: String = str(EffectCatalog.effect_row(id)["series_id"])
			_check(not series.has(key),"同池不重复同系列的不同等级")
			series.append(key)
		_check(result["protection"].is_empty() and result["lv4_protection"].is_empty(),"旧核心保护计数不再累积")



func _test_lv4_force() -> void:
	for chapter: int in [2,3,4]:
		var request: Dictionary = _request("final",EffectPoolEngine.POOL_HIGH,_all_unlocked(),{"w":{"w_surprise":3}},5)
		request["chapter"] = chapter
		request["lv4_enabled"] = true
		request["lv4_protection"] = {"w_surprise":999}
		var result: Dictionary = EffectPoolEngine.generate(request,_rng(31))
		_check(result["forced"].is_empty(),"核心IV无论错过多少次也不强制出现")
		request["guaranteed_rarity"] = 4
		result = EffectPoolEngine.generate(request,_rng(31))
		if chapter < 4:
			for id: String in result["effect_ids"]:
				_check(int(EffectCatalog.effect_row(id)["rarity"]) < 4,"前三层硬限制不被保底绕过")
		else:
			_check(not result["forced"].is_empty(),"第四层隐藏房专属稀有度保底保留")
	var available: Array[int] = [1,2,3,4]
	var rng: RandomNumberGenerator = _rng(2026)
	for index: int in range(500):
		var rarity: int = EffectPoolEngine._roll_rarity("chapter1",0,false,false,rng,available)
		_check(rarity == 1 or rarity == 2,"严格稀有度随机不选择0权重档位")
	var request: Dictionary = _request("final",EffectPoolEngine.POOL_BUILD,_all_unlocked(),{})
	var candidates: Array[Dictionary] = []
	for value: Dictionary in EffectPoolEngine.candidate_weights(request):
		candidates.append(EffectCatalog.effect_row(str(value["effect_id"])))
	for index: int in range(100):
		var pick: String = EffectPoolEngine._pick(candidates,[],2,_rng(index),{})
		_check(not pick.is_empty() and int(EffectCatalog.effect_row(pick)["rarity"]) == 2,"抽中2严格只出稀有度2")



func _test_degradation() -> void:
	## 旧五选一：第一章没有 Lv3 内容，但强制要一个"至少 Lv3"的槽 → 必须降级且仍能填满
	var request: Dictionary = _request("chapter1", EffectPoolEngine.POOL_BUILD, _all_unlocked(), {}, 5)
	request["slots"] = [{"min": 3, "high": false}, {"min": 0, "high": false}, {"min": 0, "high": false}, {"min": 0, "high": false}, {"min": 0, "high": false}]
	var result: Dictionary = EffectPoolEngine.generate(request, _rng(41))
	_check(int(result.get("degraded", 0)) >= 1, "五选一无合法候选时记录降级")
	_check((result.get("effect_ids", []) as Array).size() == 5, "五选一降级后仍然填满整池")
	## 普通三选一：slots 被忽略，不记降级
	request["size"] = 3
	var standard: Dictionary = EffectPoolEngine.generate(request, _rng(41))
	_check(int(standard.get("degraded", -1)) == 0 and (standard.get("effect_ids", []) as Array).size() == 3, "普通池忽略槽位、无降级")


## 第四层普通槽2%只在有合法候选时参与，前三层及旧阶段表保持不变。
func _test_floor4_rates() -> void:
	var rng: RandomNumberGenerator = _rng(20261018)
	var available: Array[int] = [1,2,3,4]
	var counts: Array[int] = [0,0,0,0,0]
	for index: int in range(10000):
		counts[EffectPoolEngine._roll_rarity("final",0,false,true,rng,available,4)] += 1
	for rarity: int in range(1,5):
		var expected: int = [0,1000,7000,1800,200][rarity]
		_check(absi(counts[rarity]-expected) < 150,"第四层独立权重10/70/18/2统计匹配")
	_check(int(EffectCatalog.rarity_rates("final")["2"]) == 72,"前三层基础阶段权重未被第四层改写")
	print("FLOOR4_RARITY_SAMPLE ",counts)
