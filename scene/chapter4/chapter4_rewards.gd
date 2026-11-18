## ===== 第四章战斗搜刮与独立经济状态 =====
extends RefCounted
class_name Chapter4Rewards

const CONFIG_PATH: String = "res://resources/config/chapter4_rewards.json"
const FALLBACK_PREFIX: String = "chapter4_fallback_"
const OPENING_FIXED: String = "surprise" ## 老档开局补给的固定选项：惊喜I与源石锭。
const OPENING_POOL: Array[String] = ["ingots", "common", "rare", "effects"] ## 另外两项从这里不重复抽取。
const OPENING_SURPRISE: String = "w_surprise_1"
static var _config: Dictionary = {} ## 可配置测试参数，首次使用读取。

## 读取唯一奖励配置；未定参数只作为开发测试值。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 各层以第四层同难度为基准，只调整基础币，遗物倍率随后统一计算。
static func chapter_base_ingots(tier: String, chapter: int = 4) -> int:
	var rules: Dictionary = config().get("tiers", {}).get(tier, {})
	var offsets: Dictionary = config().get("chapter_base_ingot_offsets", {})
	return maxi(0, int(rules.get("base_ingots", 0)) + int(offsets.get(str(clampi(chapter, 1, 5)), 0)))

## 第五层搜刮附加规则；其他层返回空表。
static func floor5_rules(chapter: int) -> Dictionary:
	if chapter < 5:
		return {}
	return config().get("floor5", {}) as Dictionary

## 效果稀有度覆盖表：第五层深度达到 late_depth 后换用独立表；空表沿用引擎默认（第四、五层前段读 effect_rarity_rates）。
static func effect_rarity_override(chapter: int, depth: int) -> Dictionary:
	var floor5: Dictionary = floor5_rules(chapter)
	if floor5.is_empty() or depth < int(floor5.get("late_depth", 5)):
		return {}
	return floor5.get("late_effect_rarity_rates", {}) as Dictionary

## 搜刮效果稀有度表：危机等级1起替换为逐档上调的表（第五层后段用独立后段表），0级沿用现行表。
static func crisis_rarity_rates(chapter: int, depth: int) -> Dictionary:
	var legacy: Dictionary = effect_rarity_override(chapter, depth)
	return CrisisLevel.rarity_rates(not legacy.is_empty(), legacy)

## 房间奖励种子：本局随机盐+房间结算名；同局重试结果不变，换局才重新随机。
static func room_seed(room_key: String) -> int:
	return hash("%d|%s|reward" % [BattleInterlude.run_salt(), room_key])

## 当前房间在本层路线中的深度；非路线房与直达试玩为0。
static func current_depth() -> int:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null or not tree.current_scene.has_method("_reward_depth"):
		return 0
	return int(tree.current_scene.call("_reward_depth"))

## 效果候选的唯一稀有度入口：搜刮、商店与事件都按请求的实际层与路线深度取表（depth<0取当前房间深度）。
static func apply_floor_rates(request: Dictionary, depth: int = -1) -> void:
	request["rarity_rates"] = crisis_rarity_rates(int(request.get("chapter", 0)), current_depth() if depth < 0 else depth)

## 关内掉落：本层敌方掉率倍率（第四、五层微调），未配置为1。
static func pickup_drop_scale(chapter: int) -> float:
	var drops: Dictionary = config().get("pickup_drops", {})
	return maxf(0.0, float((drops.get("chance_scale", {}) as Dictionary).get(str(chapter), 1.0)))

## 关内掉落：本层按道具类型的权重倍率，键为 PickupConfig.PickupType 整数；未配置为空表。
static func pickup_weight_scales(chapter: int) -> Dictionary:
	var result: Dictionary = {}
	var drops: Dictionary = config().get("pickup_drops", {})
	var scales: Dictionary = (drops.get("weight_scales", {}) as Dictionary).get(str(chapter), {})
	for key: Variant in scales:
		result[int(str(key))] = maxf(0.0, float(scales[key]))
	return result

## 关内掉落：博士接管插曲部署的编队掉率倍率，与房间倍率相乘。
static func takeover_drop_scale() -> float:
	var drops: Dictionary = config().get("pickup_drops", {})
	return maxf(0.0, float(drops.get("doctor_takeover_chance_scale", 1.0)))

## 为房间生成一次奖励清单，同时冻结清场瞬间的据点快照。
## depth 为本层路线深度（直达试玩为0），第五层后段据此换用独立效果稀有度表。
static func ensure_loot(room_key: String, tier: String, captured: int, total: int, seed: int, chapter: int = 4, depth: int = 0) -> Dictionary:
	if GameState.chapter4_loot.has(room_key):
		return GameState.chapter4_loot[room_key] as Dictionary
	var loot: Dictionary = {"room_key": room_key, "tier": tier, "chapter": chapter, "depth": maxi(depth, 0), "captured": clampi(captured, 0, maxi(total, 0)), "total": maxi(total, 0), "seed": seed, "items": [], "abandoned": false}
	GameState.chapter4_loot[room_key] = loot
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed
	loot["clear_effects_applied"] = false
	loot["clear_heal"] = 0.0
	loot["clear_bonus_ingots"] = 0
	if tier in ["normal", "hard", "extreme", "hidden", "boss"]:
		loot["clear_heal"] = CollectibleCatalog.clear_heal(tier)
		var bonus: int = int(CollectibleCatalog.stat("clear_ingots")) + CollectibleCombat.clean_clear_ingots(GameState.get_tree())
		if CollectibleCatalog.has_owned("C020") and rng.randf() < float(CollectibleCatalog.parameter("C020", "chance")):
			bonus += int(CollectibleCatalog.parameter("C020", "ingots"))
		loot["clear_bonus_ingots"] = bonus
	if tier in ["reward", "battle_preparation"]:
		_add_collectible(loot, rng, false)
		if tier == "battle_preparation":
			_add_collectible(loot, rng, false, true)
		return loot
	if tier == "tutorial":
		## 新号开局奖励房：一次效果三选一，惊喜I由效果池教学例外补入。
		_add_effect(loot, 3, false, false)
		((loot["items"] as Array).back() as Dictionary)["tutorial_surprise"] = true
		return loot
	if tier == "opening":
		## 老档开局奖励房：三选一，选定后才生成具体奖励。
		_add_opening_choice(loot, rng)
		return loot
	var tiers: Dictionary = config().get("tiers", {})
	if not tiers.has(tier):
		return loot
	var rules: Dictionary = tiers[tier]
	if tier == "boss":
		## 前三层与第四层Boss：三池效果、一件通用藏品与基础币，整体强于同层高难；
		## 第四层首个五选一开放并保底稀有度4。第五层博士关底直接接终局，不发搜刮。
		if chapter >= 5:
			return loot
		var boss_sizes: Array = rules.get("effect_sizes", [5, 4, 4])
		for index: int in range(boss_sizes.size()):
			var floor4_lead: bool = chapter == 4 and index == 0
			_add_effect(loot, int(boss_sizes[index]), false, floor4_lead)
			if floor4_lead:
				((loot["items"] as Array).back() as Dictionary)["guaranteed_rarity"] = int(rules.get("floor4_guaranteed_rarity", 4))
		_add_collectible(loot, rng, false)
		loot["base_ingots"] = CrisisLevel.scale_ingots(CollectibleCatalog.base_ingots(chapter_base_ingots(tier, chapter), tier))
		loot["point_ingots"] = 0
		_add_currency(loot, int(loot["base_ingots"]) + int(loot["clear_bonus_ingots"]), false)
		_add_crisis_collectibles(loot, tier, chapter, seed)
		return loot
	if tier == "hidden":
		_add_strong_collectible(loot, rng, rules)
		_add_effect(loot, 5, false, true)
		var hidden_pool: Dictionary = (loot["items"] as Array).back() as Dictionary
		hidden_pool["guaranteed_rarity"] = int(rules.get("guaranteed_rarity", 4))
		## 危机等级5：隐藏五选一再保底一个稀有度3以上。
		var extra_guarantee: int = int(CrisisLevel.value("hidden_extra_guaranteed_rarity", 0))
		if extra_guarantee > 0:
			hidden_pool["extra_guaranteed_rarity"] = extra_guarantee
		_add_effect(loot, 4, false, false)
		loot["base_ingots"] = CrisisLevel.scale_ingots(CollectibleCatalog.base_ingots(chapter_base_ingots(tier, chapter), tier))
		loot["point_ingots"] = 0
		_add_currency(loot, int(loot["base_ingots"]) + int(loot["clear_bonus_ingots"]), false)
		_add_crisis_collectibles(loot, tier, chapter, seed)
		return loot
	var sizes: Array[int] = []
	if tier == "extreme":
		sizes.append(5)
		for _index: int in range(2):
			sizes.append(4 if rng.randf() < float(rules.get("four_chance", 0.5)) else 3)
	elif tier == "hard":
		for _index: int in range(2):
			sizes.append(5 if rng.randf() < float(rules.get("five_chance", 0.15)) else 4)
	else:
		for _index: int in range(2):
			sizes.append(4 if rng.randf() < float(rules.get("four_chance", 0.5)) else 3)
	## 第五层：普通／难图多一次四选一，高难多一件通用藏品（配置 floor5）。
	var floor5: Dictionary = floor5_rules(chapter)
	for extra: Variant in (floor5.get("extra_effect_sizes", {}) as Dictionary).get(tier, []):
		sizes.append(int(extra))
	for size: int in sizes:
		_add_effect(loot, size, false, tier == "extreme" and size == 5)
	for _index: int in range(int((floor5.get("extra_collectibles", {}) as Dictionary).get(tier, 0))):
		_add_collectible(loot, rng, false)
	var base_ingots: int = CrisisLevel.scale_ingots(CollectibleCatalog.base_ingots(chapter_base_ingots(tier, chapter), tier))
	## 战斗模式第三层门战：据点币与全占领奖励按 layer3_occupation 缩减（前三层的早层房间没有蓝门，total 为0不受影响）。
	var layer3: Dictionary = layer3_occupation(chapter, total)
	var point_ingots: int = int(layer3.get("point_ingots", rules.get("point_ingots", 0))) + int(CollectibleCatalog.stat("point_ingots"))
	loot["base_ingots"] = base_ingots
	loot["point_ingots"] = CrisisLevel.scale_ingots(int(loot["captured"]) * point_ingots)
	loot["c004_ingots"] = CollectibleCatalog.occupation_bonus(base_ingots + int(loot["point_ingots"]), tier)
	_add_currency(loot, base_ingots + int(loot["point_ingots"]) + int(loot["c004_ingots"]) + int(loot["clear_bonus_ingots"]), false)
	var all_captured: bool = total > 0 and int(loot["captured"]) == total
	loot["all_captured"] = all_captured
	if not all_captured:
		_add_crisis_collectibles(loot, tier, chapter, seed)
		return loot
	var special: String = "all" if tier == "extreme" else _roll_special(rules if layer3.is_empty() else layer3, rng)
	if not layer3.is_empty() and special == "all":
		special = "reduced"
	loot["special_type"] = special
	if special == "effect" or special == "all":
		## 危机5的特殊效果首池至少五选一，危机4起另加一次特殊四选一。
		var special_size: int = maxi(int(rules.get("special_size", 5)), int(CrisisLevel.value("special_min_effect_size", 0)))
		_add_effect(loot, special_size, true, true)
		var extra_special_size: int = int(CrisisLevel.value("special_extra_effect_size", 0))
		if extra_special_size > 0:
			_add_effect(loot, extra_special_size, true, true)
	if special in ["currency", "all", "reduced"]:
		var special_ingots: int = int(rules.get("special_ingots", 0)) + int(CrisisLevel.value("special_ingot_bonus", 0))
		if not layer3.is_empty():
			special_ingots = maxi(1, roundi(float(special_ingots) * float(layer3.get("special_ingot_scale", 1.0))))
		_add_currency(loot, special_ingots, true)
	if special in ["collectible", "all", "reduced"]:
		_add_collectible(loot, rng, true)
	## C031：全占领后在基础与特殊效果之后再给一次普通三选一（禁 Lv4），随清单快照冻结
	var bonus_size: int = CollectibleCatalog.bonus_effect_size()
	if bonus_size > 0:
		_add_effect(loot, bonus_size, true, false)
		((loot["items"] as Array).back() as Dictionary)["source_collectible"] = "C031"
	_add_crisis_collectibles(loot, tier, chapter, seed)
	return loot

## 战斗模式第三层门战的据点与全占领规则；不是第三层门战（层号不为3或没有蓝门）时返回空表。
static func layer3_occupation(chapter: int, total: int) -> Dictionary:
	if chapter != 3 or total <= 0:
		return {}
	return config().get("layer3_occupation", {}) as Dictionary

## Boss专属藏品掉落挂起后并入本房搜刮，每次掉落只追加一次，领取仍走普通藏品接口。
static func append_boss_drops(room_key: String) -> void:
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	if loot.is_empty() or bool(loot.get("abandoned", false)):
		return
	for boss_id: Variant in GameState.collectible_boss_claims:
		var claim: Dictionary = GameState.collectible_boss_claims[boss_id]
		if not bool(claim.get("pending_loot", false)) or str(claim.get("collectible_id", "")).is_empty():
			continue
		## 老档的待领取记录可能没有房间键，按原逻辑在本次搜刮补齐。
		if str(claim.get("loot_key", room_key)) != room_key:
			continue
		claim["pending_loot"] = false
		claim["loot_key"] = room_key
		var entry: Dictionary = _add(loot, "collectible", true)
		entry["collectible_id"] = str(claim["collectible_id"])
		entry["amount"] = 1
		entry["boss_drop"] = true

## 返回只读副本，领取及候选缓存必须走后端接口。
static func items(room_key: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	for entry: Dictionary in loot.get("items", []):
		result.append(entry.duplicate(true))
	return result

## 检查效果领奖顺序：上一池处理前不生成下一池。
static func effect_available(room_key: String, item_id: String) -> bool:
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	if bool(loot.get("abandoned", false)):
		return false
	for entry: Dictionary in loot.get("items", []):
		if str(entry["id"]) == item_id:
			return entry["kind"] == "effect" and not bool(entry["claimed"]) and not bool(entry["abandoned"])
		if entry["kind"] == "effect" and not bool(entry["claimed"]) and not bool(entry["abandoned"]):
			return false
	return false

## 前三层禁止稀有度4；第一层庞贝前额外限制为稀有度1，0代表第四层不限制。
static func floor_max_rarity(chapter: int, room_key: String = "") -> int:
	if chapter == 1 and not room_key.ends_with("floor1_4"):
		return 1
	return 3 if chapter in [1, 2, 3] else 0

## 旧缓存同样遵守当前层上限，不能靠重进房间领取旧稀有度4候选。
static func effect_allowed_for_floor(effect_id: String, chapter: int, room_key: String = "") -> bool:
	if effect_id.begins_with(FALLBACK_PREFIX):
		return true
	var cap: int = floor_max_rarity(chapter, room_key)
	var row: Dictionary = EffectCatalog.effect_row(effect_id)
	return not row.is_empty() and (cap <= 0 or int(row.get("rarity",0)) <= cap)


## 首次展开效果池时按当前已有效果抽取，返回后再次打开沿用缓存（饿死计数只在首次生成时更新）。
## 实际5候选走旧五选一（含隐藏房保底），3/4候选走普通池；路径由引擎按 size 判定。
static func effect_options(room_key: String, item_id: String) -> Array[String]:
	var result: Array[String] = []
	if not effect_available(room_key, item_id):
		return result
	var entry: Dictionary = _item(room_key, item_id)
	var chapter: int = int(GameState.chapter4_loot[room_key].get("chapter",CollectibleCatalog.current_chapter()))
	for cached: Variant in entry.get("options",[]):
		if not effect_allowed_for_floor(str(cached),chapter,room_key):
			entry.erase("options")
			break
	if not entry.has("options"):
		var loot: Dictionary = GameState.chapter4_loot[room_key]
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = int(loot["seed"]) + int(entry["ordinal"]) * 104729
		var counters: Dictionary = GameState.effect_pool_state
		EffectCatalog.ensure_loaded()
		var request: Dictionary = {"chapter": int(loot.get("chapter", CollectibleCatalog.current_chapter())), "stage": "final", "pool_type": entry["pool_type"], "size": entry["size"], "role_effects": GameState.effect_table(), "unlocked": GameState.unlocked_roles(), "lv4_enabled": entry["lv4_enabled"], "protection": counters.get("protection", {}), "lv4_protection": counters.get("lv4_protection", {}), "starvation": counters.get("starvation", {})}
		request["guaranteed_rarity"] = int(entry.get("guaranteed_rarity", 0))
		request["extra_guaranteed_rarity"] = int(entry.get("extra_guaranteed_rarity", 0))
		## 危机5的全占领五选一各槽按本层权重抽取，包括旧存档里尚未展开的候选。
		if bool(entry["special"]) and int(entry["size"]) >= 5 and CrisisLevel.current() == 5:
			var slots: Array[Dictionary] = []
			for _index: int in range(int(entry["size"])):
				slots.append({"min": 0, "high": false})
			request["slots"] = slots
			request.erase("guaranteed_rarity")
		apply_floor_rates(request, int(loot.get("depth", 0)))
		request["max_rarity"] = floor_max_rarity(int(request["chapter"]), room_key)
		var generated: Dictionary = EffectPoolEngine.generate(request, rng)
		var options: Array[String] = []
		for value: Variant in generated.get("effect_ids", []):
			options.append(str(value))
		## 新手教学例外（用户口径）：新号开局奖励房的教学池必有惊喜I，替换末位，独立于普通抽池算法与楼层稀有度上限；
		## 饿死计数仍按引擎原始结果更新。已有惊喜I时不再插入。
		if bool(entry.get("tutorial_surprise", false)) and not GameState.has_effect("w", "surprise"):
			options.erase("w_surprise_1")
			while options.size() >= int(entry["size"]):
				options.pop_back()
			options.append("w_surprise_1")
		## 池耗尽才用微量成长兜底。
		if options.is_empty():
			var roles: Array[String] = []
			var unlocked: Dictionary = GameState.unlocked_roles()
			for role: String in ["w", "kingslayer", "skull"]:
				if bool(unlocked.get(role, false)):
					roles.append(role)
			options.append(FALLBACK_PREFIX + roles[rng.randi_range(0, roles.size() - 1)])
		entry["options"] = options
		for key: String in ["protection", "lv4_protection", "starvation"]:
			GameState.effect_pool_state[key] = generated.get(key, {})
	for value: Variant in entry.get("options", []):
		result.append(str(value))
	MishaState.append_offer(result)
	return result

## 领取当前池中的一个效果；拒绝重复领取与非候选效果。
static func claim_effect(room_key: String, item_id: String, effect_id: String) -> bool:
	if not effect_available(room_key, item_id):
		return false
	var entry: Dictionary = _item(room_key, item_id)
	if not effect_options(room_key, item_id).has(effect_id):
		return false
	if effect_id.begins_with(FALLBACK_PREFIX):
		var role: String = effect_id.trim_prefix(FALLBACK_PREFIX)
		GameState.chapter4_fallback_counts[role] = int(GameState.chapter4_fallback_counts.get(role, 0)) + 1
	elif not GameState.grant_effect(effect_id):
		return false
	entry["claimed"] = true
	entry["selected_effect"] = effect_id
	return true

## 领取货币或藏品；效果必须通过选择接口领取。
static func claim_item(room_key: String, item_id: String) -> bool:
	var entry: Dictionary = _item(room_key, item_id)
	if entry.is_empty() or bool(entry["claimed"]) or bool(entry["abandoned"]):
		return false
	if entry["kind"] in ["event_heal","event_shield"]:
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		var actor: Node = null
		for member: Node in tree.get_nodes_in_group(&"player"):
			if GameState.role_of(member) == str(entry["role"]):
				actor = member
		if actor == null:
			return false
		if entry["kind"] == "event_heal":
			actor.call("receive_healing",float(entry["amount"]),false)
		else:
			actor.set("shield_cells",minf(float(GameState.get_max_shield_cells(GameState.role_of(actor))),float(actor.get("shield_cells"))+float(entry["amount"])))
			actor.emit_signal("shield_changed",float(actor.get("shield_cells")))
		var squad: Node = tree.current_scene.get_node_or_null("MainlineSquad")
		if squad != null:
			var members: Array[Node2D] = []
			for member: Node2D in squad.get("members"):
				members.append(member)
			GameState.capture_squad_checkpoint(members,GameState.squad_controlled_role)
	elif entry["kind"] == "currency":
		GameState.add_ingots(int(entry["amount"]), _currency_source(room_key, entry), _currency_detail(room_key, entry), room_key)
	elif entry["kind"] == "misha_growth":
		## 列出后又靠效果选择升满时，这一项折成源石锭。
		if not MishaState.grow():
			GameState.add_ingots(int(entry["amount"]), "米莎满级折算", "", room_key)
	elif entry["kind"] == "collectible":
		var collectible_id: String = str(entry["collectible_id"])
		var row: Dictionary = _collectible(collectible_id)
		if bool(row.get("unique", true)) and int(GameState.collectibles.get(collectible_id, 0)) > 0:
			collectible_id = "hot_water_kettle"
			entry["collectible_id"] = collectible_id
		CollectibleCatalog.grant(collectible_id)
	else:
		return false
	entry["claimed"] = true
	return true

## 搜刮源石锭的流水来源：插曲、米莎、事件、全占领特殊与普通搜刮分开记。
static func _currency_source(room_key: String, entry: Dictionary) -> String:
	var source: String = str(entry.get("source", ""))
	if source == "interlude":
		return "战斗插曲"
	if source == "misha_seize":
		return "米莎夺取"
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	if str(loot.get("tier", "")) == "event":
		return "事件奖励"
	if bool(entry.get("special", false)):
		return "全占领特殊"
	return "搜刮"

## 普通搜刮拆出层、难度、基础、据点与清房加成，便于核对异常收入。
static func _currency_detail(room_key: String, entry: Dictionary) -> String:
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	var detail: String = "第%d层 %s" % [int(loot.get("chapter", 0)), str(loot.get("tier", ""))]
	if not bool(entry.get("special", false)) and loot.has("base_ingots") and str(entry.get("source", "")).is_empty():
		detail += " 基础%d 据点%d/%d得%d 旧军饷%d 清房%d" % [int(loot.get("base_ingots", 0)), int(loot.get("captured", 0)), int(loot.get("total", 0)), int(loot.get("point_ingots", 0)), int(loot.get("c004_ingots", 0)), int(loot.get("clear_bonus_ingots", 0))]
	return detail

## 领取开局补给的一个选项：源石锭与惊喜I立即到账，藏品和效果池列入本房清单。
static func claim_opening(room_key: String, item_id: String, option: String) -> bool:
	var entry: Dictionary = _item(room_key, item_id)
	if entry.is_empty() or str(entry["kind"]) != "opening_choice" or bool(entry["claimed"]) or bool(entry["abandoned"]) or not (entry["options"] as Array).has(option):
		return false
	var loot: Dictionary = GameState.chapter4_loot[room_key]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(loot["seed"]) + 104729
	var rules: Dictionary = opening_rules()
	match option:
		OPENING_FIXED:
			if not GameState.has_effect("w", "surprise"):
				GameState.grant_effect(OPENING_SURPRISE)
			GameState.add_ingots(int(rules.get("surprise_ingots", 0)), "开局补给", "惊喜I固定项", room_key)
		"ingots":
			GameState.add_ingots(opening_ingots(), "开局补给", "源石锭选项", room_key)
		"common":
			for _index: int in range(int(rules.get("common_collectibles", 0))):
				_add_collectible(loot, rng, false, true, "普通")
		"rare":
			for _index: int in range(int(rules.get("rare_collectibles", 0))):
				_add_collectible(loot, rng, false, true, "稀有")
		"effects":
			for _index: int in range(int(rules.get("effect_picks", 0))):
				_add_effect(loot, int(rules.get("effect_size", 3)), false, false)
	entry["claimed"] = true
	entry["selected_option"] = option
	return true

## 老档开局补给参数。
static func opening_rules() -> Dictionary:
	return config().get("opening_choice", {}) as Dictionary

## 纯源石锭选项按危机等级递增；公式已含难度，不再套用危机源石锭倍率。
static func opening_ingots() -> int:
	var rules: Dictionary = opening_rules()
	return int(rules.get("base_ingots", 0)) + int(rules.get("ingots_per_crisis", 0)) * CrisisLevel.current()

## 开局补给选项的按钮文案。
static func opening_label(option: String) -> String:
	var rules: Dictionary = opening_rules()
	match option:
		OPENING_FIXED:
			return "%s + %d 源石锭" % [effect_label(OPENING_SURPRISE), int(rules.get("surprise_ingots", 0))]
		"ingots":
			return "%d 源石锭" % opening_ingots()
		"common":
			return "%d 件随机普通藏品" % int(rules.get("common_collectibles", 0))
		"rare":
			return "%d 件随机稀有藏品" % int(rules.get("rare_collectibles", 0))
	return "%d 次效果三选一" % int(rules.get("effect_picks", 0))

## 离开时放弃未领取项目，保留抽取缓存和已领取记录以防重试刷奖。
static func abandon(room_key: String) -> void:
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	if loot.is_empty():
		return
	loot["abandoned"] = true
	for entry: Dictionary in loot.get("items", []):
		if not bool(entry["claimed"]):
			entry["abandoned"] = true

## 默认效果与正式效果共用 UI 文案入口。
static func effect_label(effect_id: String) -> String:
	if effect_id.begins_with(FALLBACK_PREFIX):
		return "%s · 微量成长" % EffectCatalog.character_name(effect_id.trim_prefix(FALLBACK_PREFIX))
	return EffectCatalog.effect_label(effect_id)

## 默认效果不改动生成源，文案明确两项百分比加成。
static func effect_description(effect_id: String) -> String:
	if effect_id.begins_with(FALLBACK_PREFIX):
		return "攻速 +0.1%，移速 +0.1%。可重复叠加。"
	var row: Dictionary = EffectCatalog.effect_row(effect_id)
	var series_id: String = str(row.get("series_id", ""))
	var level: int = int(row.get("level", 0))
	var text: String = EffectCatalog.description_of(series_id, level)
	var lower: PackedStringArray = EffectCatalog.skipped_level_lines(series_id, GameState.owned_effect_level(str(row.get("character", "")), series_id), level)
	return text if lower.is_empty() else "%s\n\n低级效果：\n%s" % [text, "\n".join(lower)]

## 藏品名称读取配置。
static func collectible_label(collectible_id: String) -> String:
	return str(_collectible(collectible_id).get("display_name", collectible_id))

## 藏品说明读取配置。
static func collectible_description(collectible_id: String) -> String:
	return str(_collectible(collectible_id).get("description", ""))

## 藏品背景小字读取配置（只保留在数据里，当前不在任何界面显示）。
static func collectible_flavor(collectible_id: String) -> String:
	return str(_collectible(collectible_id).get("flavor_text", ""))

## 藏品图标路径读取配置。
static func collectible_icon(collectible_id: String) -> String:
	return str(_collectible(collectible_id).get("icon_path", ""))

## 从持久容器取一个项目的可写引用。
static func _item(room_key: String, item_id: String) -> Dictionary:
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {})
	for entry: Dictionary in loot.get("items", []):
		if str(entry["id"]) == item_id:
			return entry
	return {}

## 所有奖励项目采用一致字段，避免 UI 推断奖励类型。
static func _add(loot: Dictionary, kind: String, special: bool) -> Dictionary:
	var list: Array = loot["items"]
	var entry: Dictionary = {"id": "loot_%d" % list.size(), "ordinal": list.size(), "kind": kind, "claimed": false, "abandoned": false, "amount": 0, "collectible_id": "", "size": 0, "pool_type": "", "special": special, "lv4_enabled": false}
	list.append(entry)
	return entry

## 记录一池参数但推迟生成，确保前一次选择立即影响后续候选。
static func _add_effect(loot: Dictionary, size: int, special: bool, lv4_enabled: bool) -> void:
	var entry: Dictionary = _add(loot, "effect", special)
	entry["size"] = size
	entry["pool_type"] = pool_type_for_size(size)
	entry["lv4_enabled"] = lv4_enabled or bool(floor5_rules(int(loot.get("chapter", 4))).get("lv4_all_pools", false))

## 池类型只跟实际尺寸走：五选一保留旧 high_build，普通3/4统一 build 别名（Lv4资格另由 lv4_enabled 决定）。
static func pool_type_for_size(size: int) -> String:
	if EffectPoolEngine.strategy_for_size(size) == EffectPoolEngine.STRATEGY_SPECIAL5:
		return EffectPoolEngine.POOL_HIGH
	return EffectPoolEngine.POOL_BUILD

## 固定一项加两项随机，随房间清单冻结，重试不重抽；对应藏品已抽空的选项不进候选。
static func _add_opening_choice(loot: Dictionary, rng: RandomNumberGenerator) -> void:
	var pool: Array[String] = []
	for option: String in OPENING_POOL:
		if _opening_offerable(option, int(loot.get("chapter", 1))):
			pool.append(option)
	var options: Array[String] = [OPENING_FIXED]
	for _index: int in range(mini(2, pool.size())):
		options.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	var entry: Dictionary = _add(loot, "opening_choice", false)
	entry["options"] = options

## 藏品选项要求本层可投放的同稀有度藏品足够发放。
static func _opening_offerable(option: String, chapter: int) -> bool:
	var rarity: String = {"common": "普通", "rare": "稀有"}.get(option, "")
	if rarity.is_empty():
		return true
	var count: int = 0
	for row: Dictionary in CollectibleCatalog.reward_rows("general", chapter):
		if str(row.get("rarity", "")) == rarity and CollectibleCatalog.reward_weight(row) > 0.0:
			count += 1
	return count >= int(opening_rules().get(option + "_collectibles", 1))

## 基础及据点币合并展示，特殊币单独展示。
static func _add_currency(loot: Dictionary, amount: int, special: bool) -> void:
	var entry: Dictionary = _add(loot, "currency", special)
	entry["amount"] = maxi(amount, 0)

## 危机等级额外藏品：排在清单末尾，独立随机源不扰动既有序列；与同页已列藏品不重复。
static func _add_crisis_collectibles(loot: Dictionary, tier: String, chapter: int, seed: int) -> void:
	var crisis_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	crisis_rng.seed = seed ^ 0x43524953
	for _index: int in range(CrisisLevel.roll_extra_collectibles(chapter, tier, crisis_rng)):
		_add_collectible(loot, crisis_rng, false, true)
		((loot["items"] as Array).back() as Dictionary)["source"] = "crisis"

## 从未拥有的非重复藏品与可重复藏品中随机选择，池耗尽时回退热水壶；distinct 时跳过同页已列的藏品，rarity 非空时只抽该稀有度。
static func _add_collectible(loot: Dictionary, rng: RandomNumberGenerator, special: bool, distinct: bool = false, rarity: String = "") -> void:
	var listed: Dictionary = {}
	if distinct:
		for item: Dictionary in loot.get("items", []):
			if str(item.get("kind", "")) == "collectible":
				listed[str(item.get("collectible_id", ""))] = true
	var candidates: Array[Dictionary] = []
	var weight_total: float = 0.0
	for row: Dictionary in CollectibleCatalog.reward_rows("general", int(loot.get("chapter", CollectibleCatalog.current_chapter()))):
		var weight: float = CollectibleCatalog.reward_weight(row)
		if listed.has(str(row["collectible_id"])) or (not rarity.is_empty() and str(row.get("rarity", "")) != rarity):
			continue
		if weight > 0.0:
			candidates.append(row)
			weight_total += weight
	var selected: String = "hot_water_kettle"
	var roll: float = rng.randf() * weight_total
	for row: Dictionary in candidates:
		roll -= CollectibleCatalog.reward_weight(row)
		if roll <= 0.0:
			selected = str(row["collectible_id"])
			break
	var entry: Dictionary = _add(loot, "collectible", special)
	entry["collectible_id"] = selected
	entry["amount"] = 1

## 普通与困难全占领奖励按独立权重随机。
static func _roll_special(rules: Dictionary, rng: RandomNumberGenerator) -> String:
	var weights: Dictionary = rules.get("special_weights", {})
	var total: float = 0.0
	for key: String in ["currency", "effect", "collectible"]:
		total += maxf(float(weights.get(key, 0.0)), 0.0)
	var roll: float = rng.randf() * total
	for key: String in ["currency", "effect", "collectible"]:
		roll -= maxf(float(weights.get(key, 0.0)), 0.0)
		if roll < 0.0:
			return key
	return "currency"

## 按 ID 查藏品配置；正式池扩展后不需要 UI 改结构。
static func _collectible(collectible_id: String) -> Dictionary:
	return CollectibleCatalog.row(collectible_id)
## 黑蓑优先从配置的强藏品中抽未持有项，耗尽后沿用普通池耗尽规则。
static func _add_strong_collectible(loot: Dictionary, rng: RandomNumberGenerator, rules: Dictionary) -> void:
	var allowed: Array = rules.get("strong_collectible_ids", [])
	var candidates: Array[String] = []
	for row: Dictionary in CollectibleCatalog.reward_rows():
		var id: String = str(row["collectible_id"])
		if allowed.has(id):
			candidates.append(id)
	if candidates.is_empty():
		_add_collectible(loot, rng, false)
		return
	var entry: Dictionary = _add(loot, "collectible", false)
	entry["collectible_id"] = candidates[rng.randi_range(0, candidates.size() - 1)]
	entry["amount"] = 1
