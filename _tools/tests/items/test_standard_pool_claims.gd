## ===== P5 奖励入口真实生成与领取：商店3/4/5、搜刮3/4、隐藏房5+4、C031追加3、抽奖事件、旧缓存 =====
## 运行: godot --headless --path . --script res://_tools/tests/items/test_standard_pool_claims.gd
##
## 走 Chapter4Shop / Chapter4Rewards / Chapter4Events 的正式后端（不手写候选），核对：
## 普通三选一抽到机制可正常购买且只扣一次款、未选不扣；领取资格请求与生成同尺寸同路径；
## 五选一入口仍等于旧特殊路径输出；缓存重复打开不重摇、饿死计数只更新一次；旧缓存照常领取。
extends "res://_tools/tests/support/test_harness.gd"

const MECHANIC_ENTRIES: Array[String] = ["ks_intercept_1", "ks_laceration_1", "sk_camouflage_1", "sk_withdrawal_1", "sk_redeployment_1"] ## 计划点名的低阶机制入口。

var state: Node = null ## GameState autoload。
var rewards: Script = null ## Chapter4Rewards（autoload 就绪后加载）。
var shop: Script = null ## Chapter4Shop。
var events: Script = null ## Chapter4Events。
var stub: Node = null ## 只提供 scene_file_path 的当前场景，让 current_chapter() 读到真实层号。


## 延迟到首帧，保证 autoload 已就绪。
func _initialize() -> void:
	_run.call_deferred()


## 记录一条断言。
## 切换“当前所在层”（商店与事件读取 current_chapter）。
func _set_floor(chapter: int) -> void:
	stub.scene_file_path = "res://scene/chapter4/chapter4_shop_floor%d.tscn" % chapter


## 新局：三人入队、充足源石锭。
func _fresh_run() -> void:
	state.call("reset_run")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	state.set("originium_ingots", 500)


## 效果是否为非数值（机制/独立/核心）。
func _is_mechanic(effect_id: String) -> bool:
	return str(EffectCatalog.effect_row(effect_id).get("kind", "")) != EffectCatalog.KIND_NUMERIC


## 与领取路径相同的资格集合。
func _legal(size: int, chapter: int, lv4: bool, max_rarity: int) -> Array[String]:
	var ids: Array[String] = []
	var request: Dictionary = {"chapter": chapter, "stage": "final", "pool_type": rewards.call("pool_type_for_size", size), "size": size, "role_effects": state.call("effect_table"), "unlocked": state.call("unlocked_roles"), "lv4_enabled": lv4, "max_rarity": max_rarity}
	for entry: Dictionary in EffectPoolEngine.candidate_weights(request):
		ids.append(str(entry["effect_id"]))
	return ids


## 往商店写入一个效果商品（价格取正式配置）。
func _put_effect_good(key: String, size: int) -> Dictionary:
	var good: Dictionary = {"id": "p5_g%d" % size, "ordinal": size, "kind": "effect", "sold": false, "size": size, "collectible_id": "", "base_price": int((shop.call("config") as Dictionary).get("prices", {}).get("effect%d" % size, 1))}
	((shop.call("state", key) as Dictionary)["goods"] as Array).append(good)
	return good


## 汇总入口。
func _run() -> void:
	state = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	shop = load("res://scene/chapter4/chapter4_shop.gd") as Script
	events = load("res://scene/chapter4/chapter4_events.gd") as Script
	stub = Node.new()
	root.add_child(stub)
	current_scene = stub
	await process_frame
	_check(EffectCatalog.ensure_loaded(), "注册表可加载")
	_shop_mechanic_purchase(4)
	_shop_mechanic_purchase(2)
	_shop_sizes()
	_loot_paths()
	_hidden_paths()
	_c031_path()
	_event_path()
	_legacy_cache()
	print("STANDARD_CLAIMS_CHECKS=%d FAILURES=%d" % [checks, failures])
	current_scene = null
	stub.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


## E：商店普通三选一抽到机制（优先计划点名的截击I等）后可购买，扣款一次；非候选与重复购买不扣款。
func _shop_mechanic_purchase(chapter: int) -> void:
	_set_floor(chapter)
	var named: String = ""
	var any_mechanic: String = ""
	for attempt: int in range(300):
		_fresh_run()
		var key: String = "p5_shop_%d_%d" % [chapter, attempt]
		shop.call("ensure_shop", key, 7000 + attempt)
		var good: Dictionary = _put_effect_good(key, 3)
		var options: Array = shop.call("effect_options", key, str(good["id"]))
		var pick: String = ""
		for value: Variant in options:
			if MECHANIC_ENTRIES.has(str(value)):
				pick = str(value)
		if pick.is_empty():
			for value: Variant in options:
				if _is_mechanic(str(value)) and any_mechanic.is_empty():
					any_mechanic = str(value)
			continue
		named = pick
		var counters: Dictionary = (state.get("effect_pool_state") as Dictionary).duplicate(true)
		_check(shop.call("effect_options", key, str(good["id"])) == options and state.get("effect_pool_state") == counters, "第%d层商店缓存重复打开不重摇、计数不再更新" % chapter)
		_check(_legal(3, chapter, false, int(rewards.call("floor_max_rarity", chapter))).has(pick), "领取资格请求（同尺寸）认可 %s" % pick)
		var before: int = int(state.get("originium_ingots"))
		_check(not bool(shop.call("claim_effect", key, str(good["id"]), "w_attack_1" if not options.has("w_attack_1") else "sk_attack_9")), "非候选效果不能购买")
		_check(int(state.get("originium_ingots")) == before, "未选成不扣款")
		var cost: int = int(shop.call("price", good))
		_check(bool(shop.call("claim_effect", key, str(good["id"]), pick)), "第%d层商店三选一机制 %s 可正常购买" % [chapter, pick])
		_check(int(state.get("originium_ingots")) == before - cost, "只扣一次款（%d）" % cost)
		var row: Dictionary = EffectCatalog.effect_row(pick)
		_check(int(state.call("get_effect_level", str(row["character"]), str(row["series_id"]))) == int(row["level"]), "购买后获得效果等级")
		_check(not bool(shop.call("claim_effect", key, str(good["id"]), str(options[0]))) and int(state.get("originium_ingots")) == before - cost, "已售商品不能再买、不再扣款")
		break
	_check(not named.is_empty(), "第%d层300家固定种子商店中有三选一自然出现计划点名的低阶机制（%s）" % [chapter, named])
	print("STANDARD_SHOP_MECHANIC chapter=%d bought=%s" % [chapter, named])


## E：商店3/4/5都能真实生成并购买；五选一入口输出等于旧特殊路径直算结果。
func _shop_sizes() -> void:
	_set_floor(4)
	for size: int in [3, 4, 5]:
		_fresh_run()
		var key: String = "p5_shop_size_%d" % size
		shop.call("ensure_shop", key, 9100 + size)
		var good: Dictionary = _put_effect_good(key, size)
		var counters: Dictionary = (state.get("effect_pool_state") as Dictionary).duplicate(true)
		var shop_state: Dictionary = shop.call("state", key)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = int(shop_state["seed"]) + int(good["ordinal"]) * 104729 + int(shop_state["refresh_count"]) * 1000003
		var mirror: Dictionary = {"chapter": 4, "stage": "final", "pool_type": rewards.call("pool_type_for_size", size), "size": size, "role_effects": state.call("effect_table"), "unlocked": state.call("unlocked_roles"), "lv4_enabled": size == 5, "starvation": counters.get("starvation", {}), "max_rarity": 0}
		var expected: Array = EffectPoolEngine.generate(mirror, rng)["effect_ids"]
		var options: Array = shop.call("effect_options", key, str(good["id"]))
		_check(options == expected and options.size() == size, "商店%d选一入口与引擎%s路径同输入同结果" % [size, EffectPoolEngine.strategy_for_size(size)])
		var before: int = int(state.get("originium_ingots"))
		_check(bool(shop.call("claim_effect", key, str(good["id"]), str(options[options.size() - 1]))) and int(state.get("originium_ingots")) == before - int(shop.call("price", good)), "商店%d选一购买成功并按价扣款" % size)


## E：普通/困难搜刮的3/4（及困难概率5）逐池真实生成并领取，候选与领取资格一致。
func _loot_paths() -> void:
	var seen: Dictionary = {}
	for seed_value: int in range(40):
		_fresh_run()
		var tier: String = "normal" if seed_value % 2 == 0 else "hard"
		var key: String = "p5_loot_%d" % seed_value
		rewards.call("ensure_loot", key, tier, 0, 4, 31000 + seed_value, 4)
		for item: Dictionary in rewards.call("items", key):
			if str(item["kind"]) != "effect":
				continue
			var size: int = int(item["size"])
			var options: Array = rewards.call("effect_options", key, str(item["id"]))
			var legal: Array[String] = _legal(size, 4, bool(item["lv4_enabled"]), 0)
			var ok: bool = options.size() <= size and not options.is_empty()
			for value: Variant in options:
				ok = ok and legal.has(str(value))
			_check(ok, "%s搜刮%d选一候选都在同尺寸领取资格内" % [tier, size])
			_check(str(item["pool_type"]) == ("high_build" if size == 5 else "build"), "搜刮池类型只跟尺寸走")
			_check(bool(rewards.call("claim_effect", key, str(item["id"]), str(options[0]))), "%s搜刮%d选一领取成功" % [tier, size])
			seen[size] = int(seen.get(size, 0)) + 1
	_check(seen.has(3) and seen.has(4), "搜刮三选一与四选一都真实领取过（%s）" % str(seen))
	print("STANDARD_LOOT_SIZES %s" % str(seen))


## E：隐藏房五选一保底稀有度4仍成立，紧随的四选一按普通规则（不开 Lv4）。
func _hidden_paths() -> void:
	for seed_value: int in range(8):
		_fresh_run()
		for id: String in ["w_surprise_1", "w_surprise_2", "w_surprise_3", "ks_wolf_fang_1", "ks_wolf_fang_2", "ks_wolf_fang_3", "sk_bone_slash_1", "sk_bone_slash_2", "sk_bone_slash_3"]:
			state.call("grant_effect", id)
		var key: String = "p5_hidden_%d" % seed_value
		rewards.call("ensure_loot", key, "hidden", 4, 4, 52000 + seed_value, 4)
		var effects: Array[Dictionary] = []
		for item: Dictionary in rewards.call("items", key):
			if str(item["kind"]) == "effect":
				effects.append(item)
		_check(effects.size() == 2 and int(effects[0]["size"]) == 5 and int(effects[1]["size"]) == 4, "隐藏房仍是五选一+四选一")
		if effects.size() != 2:
			continue
		var five: Array = rewards.call("effect_options", key, str(effects[0]["id"]))
		var has4: bool = false
		for value: Variant in five:
			has4 = has4 or int(EffectCatalog.effect_row(str(value)).get("rarity", 0)) == 4
		_check(five.size() == 5 and has4, "隐藏房五选一稀有度4保底（种子%d）" % seed_value)
		_check(bool(rewards.call("claim_effect", key, str(effects[0]["id"]), str(five[0]))), "隐藏房五选一领取")
		var four: Array = rewards.call("effect_options", key, str(effects[1]["id"]))
		var no4: bool = true
		for value: Variant in four:
			no4 = no4 and int(EffectCatalog.effect_row(str(value)).get("rarity", 0)) < 4
		_check(four.size() == 4 and no4 and str(effects[1]["pool_type"]) == "build", "隐藏房四选一走普通池且不开Lv4")
		_check(bool(rewards.call("claim_effect", key, str(effects[1]["id"]), str(four[3]))), "隐藏房四选一领取")


## E：C031 全占领追加三选一走普通池、禁 Lv4，按顺序在其他效果之后领取。
func _c031_path() -> void:
	var found: bool = false
	for seed_value: int in range(12):
		_fresh_run()
		(state.get("collectibles") as Dictionary)["C031"] = 1
		var key: String = "p5_c031_%d" % seed_value
		rewards.call("ensure_loot", key, "normal", 4, 4, 61000 + seed_value, 4)
		for item: Dictionary in rewards.call("items", key):
			if str(item["kind"]) != "effect":
				continue
			var options: Array = rewards.call("effect_options", key, str(item["id"]))
			if str(item.get("source_collectible", "")) == "C031":
				found = true
				var low: bool = true
				for value: Variant in options:
					low = low and int(EffectCatalog.effect_row(str(value)).get("rarity", 0)) < 4
				_check(int(item["size"]) == 3 and not bool(item["lv4_enabled"]) and str(item["pool_type"]) == "build" and low, "C031 追加三选一普通池且禁Lv4")
			_check(bool(rewards.call("claim_effect", key, str(item["id"]), str(options[0]))), "全占领清单效果逐项领取")
	_check(found, "C031 追加三选一真实生成")


## E：抽奖事件大奖三选一走普通池并可从搜刮清单领取。
func _event_path() -> void:
	for attempt: int in range(12):
		_event_path_case(attempt)


## 多个固定种子核对共享计数影响候选，覆盖重复浏览、拒绝投币与领取。
func _event_path_case(attempt: int) -> void:
	_set_floor(4)
	_fresh_run()
	var actor: Node = Node.new()
	var key: String = "p5_event_lottery_%d" % attempt
	var initial: Dictionary = {"w": 0, "kingslayer": 2, "skull": 9}
	(state.get("effect_pool_state") as Dictionary)["starvation"] = initial.duplicate()
	var rng: RandomNumberGenerator = events.call("random_for", key, 1)
	rng.randf() ## 抽奖种类掷骰仍先消费一次，随后才抽效果候选。
	var expected: Dictionary = EffectPoolEngine.generate({"chapter": 4, "stage": "final", "pool_type": "build", "size": 3, "lv4_enabled": false, "role_effects": state.call("effect_table"), "unlocked": state.call("unlocked_roles"), "starvation": initial}, rng)
	var result: Dictionary = events.call("draw", key, actor, "jackpot")
	actor.free()
	_check(str(result.get("kind", "")) == "jackpot", "调试强制大奖")
	var entry: Dictionary = {}
	for item: Dictionary in rewards.call("items", key):
		if str(item["kind"]) == "effect":
			entry = item
	var options: Array = rewards.call("effect_options", key, str(entry.get("id", "")))
	var legal: Array[String] = _legal(3, 4, false, 0)
	var ok: bool = not options.is_empty() and options.size() <= 3
	for value: Variant in options:
		ok = ok and legal.has(str(value))
	_check(ok, "抽奖三选一候选都是普通池合法效果")
	_check(options == expected["effect_ids"], "抽奖使用生成前共享防饿死计数，与同随机流引擎结果一致")
	_check((state.get("effect_pool_state") as Dictionary)["starvation"] == expected["starvation"], "抽奖首次生成后写回共享防饿死计数")
	var frozen: Dictionary = (state.get("effect_pool_state") as Dictionary).duplicate(true)
	_check(rewards.call("effect_options", key, str(entry["id"])) == options and state.get("effect_pool_state") == frozen, "事件缓存浏览不重摇、不重复更新计数")
	var blocked_actor: Node = Node.new()
	_check((events.call("draw", key, blocked_actor, "jackpot") as Dictionary).is_empty() and state.get("effect_pool_state") == frozen, "未领奖时再次投币被拒，不更新计数")
	blocked_actor.free()
	_check(bool(rewards.call("claim_effect", key, str(entry.get("id", "")), str(options[0]))), "抽奖效果从搜刮清单领取")
	_check(state.get("effect_pool_state") == frozen, "领取事件候选不重复更新计数")


## 7.4：已冻结的旧候选（旧 growth 纯数值三选一、旧 high_build 四选一）不重摇，照常领取。
func _legacy_cache() -> void:
	_fresh_run()
	var key: String = "p5_legacy_cache"
	(state.get("chapter4_loot") as Dictionary)[key] = {"tier": "normal", "seed": 1, "chapter": 4, "items": [
		{"id": "loot_0", "ordinal": 0, "kind": "effect", "claimed": false, "abandoned": false, "amount": 0, "collectible_id": "", "size": 3, "pool_type": "growth", "special": false, "lv4_enabled": false, "options": ["w_attack_1", "ks_defense_1", "sk_capacity_1"]},
		{"id": "loot_1", "ordinal": 1, "kind": "effect", "claimed": false, "abandoned": false, "amount": 0, "collectible_id": "", "size": 4, "pool_type": "high_build", "special": true, "lv4_enabled": true, "options": ["w_decoy_1", "ks_tread_1", "sk_supply_1", "w_jackpot_1"]}], "abandoned": false}
	var counters: Dictionary = (state.get("effect_pool_state") as Dictionary).duplicate(true)
	var first: Array = rewards.call("effect_options", key, "loot_0")
	_check(first == ["w_attack_1", "ks_defense_1", "sk_capacity_1"] and state.get("effect_pool_state") == counters, "旧 growth 缓存不重摇、不更新计数")
	_check(bool(rewards.call("claim_effect", key, "loot_0", "ks_defense_1")), "旧缓存数值候选照常领取")
	var second: Array = rewards.call("effect_options", key, "loot_1")
	_check(second == ["w_decoy_1", "ks_tread_1", "sk_supply_1", "w_jackpot_1"], "旧 high_build 四选一缓存不重摇")
	_check(bool(rewards.call("claim_effect", key, "loot_1", "w_decoy_1")), "旧特殊四选一缓存照常领取")
	var shop_key: String = "p5_legacy_shop"
	_set_floor(4)
	shop.call("ensure_shop", shop_key, 4242)
	var good: Dictionary = _put_effect_good(shop_key, 3)
	good["options"] = ["w_defense_1", "ks_capacity_1", "sk_shield_1"]
	var before: int = int(state.get("originium_ingots"))
	_check(shop.call("effect_options", shop_key, str(good["id"])) == ["w_defense_1", "ks_capacity_1", "sk_shield_1"], "旧商店缓存不重摇")
	_check(bool(shop.call("claim_effect", shop_key, str(good["id"]), "sk_shield_1")) and int(state.get("originium_ingots")) == before - int(shop.call("price", good)), "旧商店缓存照常购买")
