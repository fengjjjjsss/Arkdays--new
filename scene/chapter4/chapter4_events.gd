## ===== 事件交易：持久账目、效果升降与无限付费抽奖 =====
extends RefCounted
class_name Chapter4Events

const CONFIG: String = "res://resources/config/chapter4_events.json" ## 事件数值唯一来源。
static var _rules: Dictionary = {} ## 配置缓存不保存单局结果。

## 按需读取数值，UI与交易共用。
static func config() -> Dictionary:
	if _rules.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
		if parsed is Dictionary:
			_rules = parsed as Dictionary
	return _rules

## 同一房间账目只建一次，重进不重摇已落定的结果。
static func state(key: String) -> Dictionary:
	if not GameState.chapter4_events.has(key):
		GameState.chapter4_events[key] = {"resolved":false, "restructured":false, "draws":0, "history":[], "pending":[], "last_notice":""}
	return GameState.chapter4_events[key]

## 找出当前所有已获得的完整效果系列，顺序稳定以便场景陈列。
static func owned_series() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for role: String in ["w", "kingslayer", "skull"]:
		var owned: Dictionary = GameState.get_role_effects(role)
		var names: Array = owned.keys()
		names.sort()
		for value: Variant in names:
			var series: String = str(value)
			var level: int = int(owned[series])
			if level > 0 and not EffectCatalog.level_row(series, level).is_empty():
				result.append({"role":role,"series":series,"level":level,"id":EffectCatalog.effect_id(role,series,level)})
	return result

## 可移除负面的当前系列；不将正面系列或已处理系列列入收费服务。
static func cleansable_series() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for row: Dictionary in owned_series():
		if GameState.can_cleanse_effect(str(row["role"]), str(row["series"])):
			result.append(row)
	return result

## 给单次交易使用独立种子，不改变战斗暴击或掉落随机序列。
static func random_for(key: String, ordinal: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = Chapter4Rewards.room_seed(key) + ordinal * 104729
	return rng

## 事件首次生成效果候选时读取并写回共享计数；冻结候选的浏览和领取不调用此入口。
static func generate_effect_pool(request: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var counters: Dictionary = GameState.effect_pool_state
	var shared_request: Dictionary = request.duplicate(true)
	if not shared_request.has("rarity_rates"):
		Chapter4Rewards.apply_floor_rates(shared_request)
	for counter: String in ["protection", "lv4_protection", "starvation"]:
		shared_request[counter] = counters.get(counter, {})
	var generated: Dictionary = EffectPoolEngine.generate(shared_request, rng)
	for counter: String in ["protection", "lv4_protection", "starvation"]:
		GameState.effect_pool_state[counter] = generated.get(counter, {})
	return generated

## 付血直接扣生命、不消耗护盾，也不能令任意站立队员倒地。
static func can_pay_health(members: Array) -> bool:
	var cost: float = float(config()["dispute"]["health_cost"])
	var standing: int = 0
	for member: Node in members:
		if member.get("is_downed") == true:
			continue
		standing += 1
		if float(member.get("current_hp")) <= cost:
			return false
	return standing > 0

## 交易先验证全队，再原子扣血发币，不接伤害入口避免无敌/护盾改变价格。
static func exchange_health(key: String, members: Array, chapter: int = 4) -> bool:
	var record: Dictionary = state(key)
	if bool(record["resolved"]) or not can_pay_health(members):
		return false
	var rules: Dictionary = config()["dispute"]
	var cost: float = float(rules["health_cost"])
	for member: Node in members:
		if member.get("is_downed") != true:
			member.set("current_hp", float(member.get("current_hp")) - cost)
			member.emit_signal("hp_changed", float(member.get("current_hp")))
	var amount: int = int(rules["ingots_by_chapter"].get(str(chapter), rules["ingots_by_chapter"]["4"]))
	queue_reward(key,"currency",amount)
	record["resolved"] = true
	record["last_notice"] = "交出补给：各失去%.1f生命，获得%d源石锭" % [cost,amount]
	return true

## 工匠仅移除指定系列的负面，保留等级；重复或无效选择不扣费。
static func wash(key: String, role: String, series: String) -> bool:
	var cost: int = int(config()["workshop"]["wash_price"])
	if GameState.originium_ingots < cost or not GameState.cleanse_effect(role, series):
		return false
	GameState.add_ingots(-cost, "事件移除效果负面", series, key)
	state(key)["last_notice"] = "已移除该系列负面，花费%d源石锭" % cost
	return true

## 合法升降对象必须为不同系列；升满级的系列不进入升级列表。
static func restructure_pairs() -> Array[Dictionary]:
	var owned: Array[Dictionary] = owned_series()
	var result: Array[Dictionary] = []
	for up: Dictionary in owned:
		var next: int = EffectCatalog.next_level(str(up["series"]),int(up["level"]))
		if next <= 0 or not PermanentUnlocks.effect_available(str(up["series"]),next) or not EffectCatalog.crisis_allowed(str(up["series"]),next):
			continue
		## 第一层工坊重构同样不把效果升到稀有度2以上。
		var cap: int = Chapter4Rewards.floor_max_rarity(CollectibleCatalog.current_chapter())
		if cap > 0 and EffectCatalog.rarity(str(up["series"]),next) > cap:
			continue
		for down: Dictionary in owned:
			if str(up["series"]) != str(down["series"]):
				result.append({"up":up,"down":down,"next":next})
	return result

## 免费重构仅使用一次，I级降级移除；等级变化不经只升不降的授予接口。
static func restructure(key: String) -> Dictionary:
	var record: Dictionary = state(key)
	if bool(record["restructured"]):
		return {}
	var pairs: Array[Dictionary] = restructure_pairs()
	if pairs.is_empty():
		return {}
	var pair: Dictionary = pairs[random_for(key,0).randi_range(0,pairs.size()-1)]
	var up: Dictionary = pair["up"]
	var down: Dictionary = pair["down"]
	var upgraded_id: String = EffectCatalog.effect_id(str(up["role"]),str(up["series"]),int(pair["next"]))
	queue_reward(key,"effect",0,"",[upgraded_id])
	var downgrades: Dictionary = GameState.get_role_effects(str(down["role"]))
	var lower: int = int(down["level"]) - 1
	if lower <= 0:
		downgrades.erase(str(down["series"]))
	else:
		downgrades[str(down["series"])] = lower
	GameState.role_effect_levels[str(down["role"])] = downgrades
	record["restructured"] = true
	record["restructure_result"] = pair.duplicate(true)
	record["last_notice"] = "↑ %s   ↓ %s" % [Chapter4Rewards.effect_label(str(up["id"])), Chapter4Rewards.effect_label(str(down["id"]))]
	_checkpoint_effects()
	return pair

## 验证完付款能力才扣钱；大奖未领取时不能继续投币。chapter为抽奖摊所在层，缺省按当前场景识别。
static func draw(key: String, actor: Node, forced_kind: String = "", chapter: int = 0) -> Dictionary:
	var record: Dictionary = state(key)
	var rules: Dictionary = config()["lottery"]
	var price: int = int(rules["price"])
	if has_unclaimed(key) or GameState.originium_ingots < price or actor == null:
		return {}
	var rng: RandomNumberGenerator = random_for(key,int(record["draws"]) + 1)
	var weights: Dictionary = rules["weights"]
	var total: float = 0.0
	for value: Variant in weights.values():
		total += maxf(0.0,float(value))
	var roll: float = rng.randf() * total
	var kind: String = "empty"
	for value: Variant in weights.keys():
		roll -= maxf(0.0,float(weights[value]))
		if roll < 0.0:
			kind = str(value)
			break
	if not forced_kind.is_empty() and OS.has_feature("debug") and weights.has(forced_kind):
		kind = forced_kind
	GameState.add_ingots(-price, "抽奖投币", "", key)
	record["draws"] = int(record["draws"]) + 1
	var result: Dictionary = {"kind":kind,"ordinal":record["draws"],"cost":price}
	if kind == "jackpot":
		## 大奖按抽奖摊所在层取候选与权重。
		var floor_index: int = chapter if chapter > 0 else maxi(4, CollectibleCatalog.current_chapter())
		var request: Dictionary = {"chapter":floor_index,"stage":"final","pool_type":"build","size":int(rules["choices"]),"lv4_enabled":false,"role_effects":GameState.effect_table(),"unlocked":GameState.unlocked_roles()}
		var generated: Dictionary = generate_effect_pool(request,rng)
		record["pending"] = generated.get("effect_ids",[]).duplicate()
		if (record["pending"] as Array).is_empty():
			record["pending"] = [Chapter4Rewards.FALLBACK_PREFIX + GameState.squad_controlled_role]
		queue_reward(key,"effect",0,"",record["pending"])
		record["pending"] = []
		record["last_notice"] = "大奖！打开搜刮领取一个效果"
	elif kind == "ingot":
		queue_reward(key,"currency",int(rules["ingots"]))
		record["last_notice"] = "小奖：%d源石锭" % int(rules["ingots"])
	elif kind == "heal":
		queue_reward(key,"event_heal",float(rules["heal"]),GameState.role_of(actor))
		record["last_notice"] = "获得医疗补给"
	elif kind == "shield":
		queue_reward(key,"event_shield",float(rules["shield"]),GameState.role_of(actor))
		record["last_notice"] = "获得护盾补给"
	else:
		record["last_notice"] = "空罐头……再试一次？"
	(record["history"] as Array).append(result)
	return result

## 领取大奖必须来自冻结候选，只能拿一件；不足三项不填假选项。
static func claim_jackpot(key: String, id: String) -> bool:
	var record: Dictionary = state(key)
	if not (record["pending"] as Array).has(id):
		return false
	if id.begins_with(Chapter4Rewards.FALLBACK_PREFIX):
		var role: String = GameState.normalize_role(id.trim_prefix(Chapter4Rewards.FALLBACK_PREFIX))
		GameState.chapter4_fallback_counts[role] = int(GameState.chapter4_fallback_counts.get(role,0)) + 1
	elif not GameState.grant_effect(id):
		return false
	record["pending"] = []
	record["last_notice"] = "获得：" + Chapter4Rewards.effect_label(id)
	_checkpoint_effects()
	return true

## 主动移除/降级覆盖当前检查点，防止只增不减合并逻辑把代价抹掉。
static func _checkpoint_effects() -> void:
	GameState.room_checkpoint["role_effects"] = GameState.role_effect_levels.duplicate(true)
	GameState.apply_collectible_capacity()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for actor: Node in tree.get_nodes_in_group(&"player"):
		var role: String = GameState.role_of(actor)
		var capacity: int = GameState.get_skill_capacity(role)
		var field: String = "bomb_cells" if role == "w" else "dodge_charges" if role == "kingslayer" else "grenade_charges"
		var current: int = int(actor.get(field))
		if current >= 0:
			actor.set(field,mini(current,capacity))
		if actor.has_method("get_max_health"):
			actor.set("current_hp",minf(float(actor.get("current_hp")),float(actor.call("get_max_health"))))
			actor.emit_signal("hp_changed",float(actor.get("current_hp")))

## 事件沿用搜刮的持久清单；已冻结的效果候选随同项目保存。
static func queue_reward(key: String, kind: String, amount: float = 0.0, id: String = "", options: Array = []) -> void:
	if not GameState.chapter4_loot.has(key):
		GameState.chapter4_loot[key] = {"tier":"event","seed":key.hash(),"chapter":CollectibleCatalog.current_chapter(),"items":[],"abandoned":false}
	var loot: Dictionary = GameState.chapter4_loot[key]
	var entries: Array = loot["items"]
	var entry: Dictionary = {"id":"event_%d" % entries.size(),"ordinal":entries.size(),"kind":kind,"claimed":false,"abandoned":false,"amount":amount,"collectible_id":id,"role":id,"size":options.size(),"pool_type":"build","special":false,"lv4_enabled":false}
	if kind == "effect":
		entry["options"] = options.duplicate()
	entries.append(entry)

## 尚有奖品时先处理当前搜刮，不能借重复投币覆盖冻结候选。
static func has_unclaimed(key: String) -> bool:
	for item: Dictionary in Chapter4Rewards.items(key):
		if not bool(item["claimed"]) and not bool(item["abandoned"]):
			return true
	return false
