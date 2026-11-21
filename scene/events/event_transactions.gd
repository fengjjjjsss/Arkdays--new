## ===== 跨重试冻结的藏品交换、许愿与事件奖励交易 =====
extends RefCounted
class_name EventTransactions

const CONFIG_PATH: String = "res://resources/config/event_expansion.json" ## 事件概率、类别与投放边界。
const CENTURION_LEDGER: String = "run:centurion" ## 百夫长事件在chapter4_events中的本局账目：是否交出魔剑。
const STANDARD_LEDGER: String = "run:standard" ## 萨卡兹旗帜事件在chapter4_events中的本局账目：是否交还断旗。
static var _config: Dictionary = {} ## 配置缓存不保存单局结果。

## 读取统一配置，测试可检查分类但不需要写存档。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 交易账本复用事件房状态，重试保留，新局由GameState清空。
static func state(key: String) -> Dictionary:
	if not GameState.chapter4_events.has(key):
		GameState.chapter4_events[key] = {"resolved": false, "last_notice": ""}
	return GameState.chapter4_events[key]

## 同一房间独立随机流（含本局盐，换局重新随机），不消耗战斗随机序列。
static func _rng(key: String, chapter: int, salt: int) -> RandomNumberGenerator:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = Chapter4Rewards.room_seed(key) + chapter * 104729 + salt
	return random

## 交换分组完全由配置决定，未知稀有度不能参与交换。
static func _group(entry: Dictionary) -> String:
	var groups: Dictionary = config().get("exchange", {}).get("rarity_groups", {})
	for key: String in groups:
		if (groups[key] as Array).has(str(entry.get("rarity", ""))):
			return key
	return ""

## 返回本层通用、已实现、尚未持有且非兜底的真实候选；出现门槛按规则层（战斗模式为所在层）。
static func _new_rows(chapter: int) -> Array[Dictionary]:
	return CollectibleCatalog.reward_rows("general", RunMode.rule_floor(chapter))

## JSON数字按数值读取，避免Array.has将配置浮点数与章节整数视为不同类型。
static func _chapter_allowed(kind: String, chapter: int) -> bool:
	for value: Variant in config().get(kind, {}).get("chapters", []):
		if int(value) == chapter:
			return true
	return false

## 新藏品授予前重验来源与本层资格，过期冻结候选不扣除旧物。
static func _can_grant(id: String, chapter: int) -> bool:
	for entry: Dictionary in _new_rows(chapter):
		if str(entry["collectible_id"]) == id:
			return true
	return false

## 有稀有旧物与合法稀有新品时优先保留一个稀有交换，再填不同新品的实际选项。
static func offers(key: String, chapter: int) -> Array[Dictionary]:
	var record: Dictionary = state(key)
	if not _chapter_allowed("exchange", chapter):
		return []
	if not record.has("exchange_offers"):
		var candidates: Array[Dictionary] = []
		var random: RandomNumberGenerator = _rng(key, chapter, 11)
		var new_rows: Array[Dictionary] = _new_rows(chapter)
		for old_id: String in GameState.collectibles:
			var old: Dictionary = CollectibleCatalog.row(old_id)
			var group: String = _group(old)
			if int(GameState.collectibles[old_id]) <= 0 or not bool(old.get("enabled", false)) or bool(old.get("fallback_only", false)) or group.is_empty():
				continue
			for target: Dictionary in new_rows:
				if _group(target) == group:
					candidates.append({"give_id": old_id, "receive_id": str(target["collectible_id"]), "rarity_group": group, "order": random.randf()})
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["order"]) < float(b["order"]))
		var result: Array[Dictionary] = []
		var reserved: Array[String] = []
		for pair: Dictionary in candidates:
			if str(pair["rarity_group"]) == "rare":
				result.append(pair)
				reserved.append(str(pair["receive_id"]))
				break
		for group: String in ["ordinary","rare"]:
			for pair: Dictionary in candidates:
				if result.size() >= int(config()["exchange"]["offer_count"]):
					break
				if str(pair["rarity_group"]) == group and not reserved.has(str(pair["receive_id"])):
					result.append(pair)
					reserved.append(str(pair["receive_id"]))
		for index: int in range(result.size()-1,0,-1):
			var other: int = random.randi_range(0,index)
			var saved: Dictionary = result[index]
			result[index] = result[other]
			result[other] = saved
		for pair: Dictionary in result:
			pair.erase("rarity_group")
			pair.erase("order")
		record["exchange_offers"] = result
		record["exchange_chapter"] = chapter
	var copy: Array[Dictionary] = []
	for pair: Dictionary in record["exchange_offers"]:
		copy.append(pair.duplicate(true))
	return copy if int(record.get("exchange_chapter", 0)) == chapter else []

## 原子验证并交换一件旧物，本房一次；返回值表示交易是否实际成功。
static func exchange(key: String, index: int, chapter: int) -> bool:
	var candidates: Array[Dictionary] = offers(key, chapter)
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or index < 0 or index >= candidates.size():
		return false
	var pair: Dictionary = candidates[index]
	var old_id: String = str(pair["give_id"])
	var new_id: String = str(pair["receive_id"])
	if int(GameState.collectibles.get(old_id, 0)) <= 0 or not _can_grant(new_id, chapter) or _group(CollectibleCatalog.row(old_id)) != _group(CollectibleCatalog.row(new_id)):
		return false
	var next: Dictionary = GameState.collectibles.duplicate(true)
	var remaining: int = int(next[old_id]) - 1
	if remaining <= 0:
		next.erase(old_id)
	else:
		next[old_id] = remaining
	Chapter4Events.queue_reward(key,"collectible",0,new_id)
	GameState.collectibles = next
	record["resolved"] = true
	record["selected_index"] = index
	record["last_notice"] = "以%s交换获得%s" % [CollectibleCatalog.row(old_id)["display_name"], CollectibleCatalog.row(new_id)["display_name"]]
	_sync_checkpoint()
	return true

## 按配置分类选取普通藏品，仍必须通过来源、章节与唯一性筛选。
static func _wish_candidate(kind: String, chapter: int, random: RandomNumberGenerator) -> String:
	var rules: Dictionary = config()["wish"]
	var allowed: Array = rules.get(kind + "_ids", [])
	var candidates: Array[String] = []
	for entry: Dictionary in _new_rows(chapter):
		var id: String = str(entry["collectible_id"])
		if allowed.has(id) and str(entry.get("rarity", "")) == str(rules["rarity"]):
			candidates.append(id)
	return candidates[random.randi_range(0, candidates.size() - 1)] if not candidates.is_empty() else ""

## 生成时冻结两件候选及35%双得结果；UI只读取选项，不接触隐藏随机结果。
static func wish_options(key: String, chapter: int) -> Array[Dictionary]:
	var record: Dictionary = state(key)
	if not _chapter_allowed("wish", chapter):
		return []
	if not record.has("wish_options"):
		var random: RandomNumberGenerator = _rng(key, chapter, 23)
		var survival: String = _wish_candidate("survival", chapter, random)
		var attack: String = _wish_candidate("attack", chapter, random)
		var result: Array[Dictionary] = []
		if not survival.is_empty():
			result.append({"kind": "survival", "collectible_ids": [survival]})
		if not attack.is_empty():
			result.append({"kind": "attack", "collectible_ids": [attack]})
		if not survival.is_empty() and not attack.is_empty() and survival != attack:
			result.append({"kind": "both", "collectible_ids": [survival, attack]})
		record["wish_options"] = result
		record["wish_chapter"] = chapter
		record["wish_both_success"] = random.randf() < clampf(float(config()["wish"]["both_chance"]), 0.0, 1.0)
	var copy: Array[Dictionary] = []
	for option: Dictionary in record["wish_options"]:
		copy.append(option.duplicate(true))
	return copy if int(record.get("wish_chapter", 0)) == chapter else []

## 一次选择即结案；双得失败仍返回true表示已结算，但不授予任何藏品。
static func choose_wish(key: String, index: int, chapter: int) -> bool:
	var candidates: Array[Dictionary] = wish_options(key, chapter)
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or index < 0 or index >= candidates.size():
		return false
	var option: Dictionary = candidates[index]
	for value: Variant in option["collectible_ids"]:
		if not _can_grant(str(value), chapter):
			return false
	var success: bool = str(option["kind"]) != "both" or bool(record["wish_both_success"])
	if success:
		for value: Variant in option["collectible_ids"]:
			Chapter4Events.queue_reward(key,"collectible",0,str(value))
	record["resolved"] = true
	record["selected_index"] = index
	record["wish_success"] = success
	record["last_notice"] = "许愿成功，获得藏品" if success else "许愿落空，没有获得藏品"
	_sync_checkpoint()
	return true

## 决斗等事件冻结一件通用高档藏品，无合法候选时返回空字符串而非假奖励。
static func freeze_collectible(key: String, chapter: int, rare: bool = true) -> String:
	var record: Dictionary = state(key)
	if record.has("collectible_id"):
		return str(record["collectible_id"]) if int(record.get("collectible_chapter", 0)) == chapter else ""
	var candidates: Array[Dictionary] = []
	var rarities: Array = config()["rare_reward"]["rarities"]
	for entry: Dictionary in _new_rows(chapter):
		if not rare or rarities.has(str(entry.get("rarity", ""))):
			candidates.append(entry)
	var random: RandomNumberGenerator = _rng(key, chapter, 37)
	var id: String = str(candidates[random.randi_range(0, candidates.size() - 1)]["collectible_id"]) if not candidates.is_empty() else ""
	record["collectible_id"] = id
	record["collectible_chapter"] = chapter
	return id

## 单次领取已冻结的通用藏品，重复或已拥有时不重复授予。
static func claim_collectible(key: String, chapter: int) -> bool:
	var record: Dictionary = state(key)
	var id: String = str(record.get("collectible_id", ""))
	if bool(record.get("resolved", false)) or int(record.get("collectible_chapter", 0)) != chapter or id.is_empty() or not _can_grant(id, chapter):
		return false
	Chapter4Events.queue_reward(key,"collectible",0,id)
	record["resolved"] = true
	record["last_notice"] = "获得：" + str(CollectibleCatalog.row(id)["display_name"])
	_sync_checkpoint()
	return true

## 饮料机三选一：主控生命上限+1并回满、全队回血或全队回盾；选择即结案，不重复领取。
static func choose_drink(key: String, index: int, members: Array, controlled: Node, chapter: int) -> bool:
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or not _chapter_allowed("drink", chapter) or index < 0 or index > 2:
		return false
	var rules: Dictionary = config()["drink"]
	var standing: Array[Node] = []
	for member: Node in members:
		if is_instance_valid(member) and member.get("is_downed") != true and float(member.get("current_hp")) > 0.0:
			standing.append(member)
	if standing.is_empty() or (index == 0 and not standing.has(controlled)):
		return false
	if index == 0:
		var role: String = GameState.role_of(controlled)
		GameState.role_max_health_bonus[role] = int(GameState.role_max_health_bonus.get(role, 0)) + int(rules["max_health"])
		controlled.set("current_hp", float(controlled.call("get_max_health")))
		controlled.emit_signal("hp_changed", float(controlled.get("current_hp")))
		record["last_notice"] = "生命上限+%d，生命已回满" % int(rules["max_health"])
	elif index == 1:
		for member: Node in standing:
			member.call("receive_healing", float(rules["heal"]), false)
		record["last_notice"] = "全队恢复生命"
	else:
		for member: Node in standing:
			var maximum: float = float(GameState.get_max_shield_cells(GameState.role_of(member)))
			member.set("shield_cells", minf(maximum, float(member.get("shield_cells")) + float(rules["shield"])))
			member.emit_signal("shield_changed", float(member.get("shield_cells")))
		record["last_notice"] = "全队恢复护盾"
	record["resolved"] = true
	record["selected_index"] = index
	return true

## 先行一步：一名站立队员暂离，本层Boss开战前归队；同一时间只允许一人在外，一房一次。
static func scout_depart(key: String, role: String, chapter: int) -> bool:
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or not _chapter_allowed("scout", chapter) or not scout_role_allowed(role, chapter) or not GameState.scout_away_role().is_empty():
		return false
	var return_floor: int = RunMode.rule_floor(chapter)
	if scout_return_scene(return_floor).is_empty():
		return false
	GameState.chapter4_events[GameState.SCOUT_LEDGER] = {"role": role, "from_key": key, "return_floor": return_floor, "return_phase": "boss", "returned": false, "seed": randi()}
	record["resolved"] = true
	record["scout_role"] = role
	record["last_notice"] = "%s先行一步" % EffectCatalog.character_name(GameState.normalize_role(role))
	return true

## 该内容章的先行一步能否派出这名队员：event_expansion.json 的 scout.excluded_roles 按内容章排除（第4章内容即第四层不派碎骨）。
static func scout_role_allowed(role: String, chapter: int) -> bool:
	if role.is_empty():
		return false
	var excluded: Array = (config().get("scout", {}).get("excluded_roles", {}) as Dictionary).get(str(chapter), []) as Array
	for value: Variant in excluded:
		if GameState.normalize_role(str(value)) == GameState.normalize_role(role):
			return false
	return true

## 本层Boss的统一身份路径；战斗模式的随机Boss由RunMode.canonical归为同一节点。
static func scout_return_scene(floor_number: int) -> String:
	var paths: Array = _scout_boss_scenes(floor_number)
	return str(paths[0]) if not paths.is_empty() else ""

## 配置按规则层列出实际关底身份，第三层的两种关底都可归队。
static func _scout_boss_scenes(floor_number: int) -> Array:
	var table: String = "battle_return_scenes" if RunMode.is_battle() else "return_scenes"
	return config().get("scout", {}).get(table, {}).get(str(floor_number), []) as Array

## 老账目return_floor指向下一层；兼容迁到原所在层Boss，已跨层时仍在旧初始房兜底归队。
static func _scout_boss_floor(record: Dictionary) -> int:
	var floor_number: int = int(record.get("return_floor", 0))
	return floor_number if str(record.get("return_phase", "")) == "boss" else floor_number - 1

## 旧版中断局已越过Boss时允许在原定初始房结清，不让队员永久留在场外。
static func _scout_legacy_scene(floor_number: int) -> String:
	var table: String = "legacy_battle_return_scenes" if RunMode.is_battle() else "legacy_return_scenes"
	return str(config().get("scout", {}).get(table, {}).get(str(floor_number), ""))

## 当前房间是否为暂离队员的归队点；新账目只认本层Boss，旧账目保留跨层兜底。
static func scout_returns_here(scene_path: String) -> bool:
	if GameState.scout_away_role().is_empty():
		return false
	var record: Dictionary = GameState.chapter4_events[GameState.SCOUT_LEDGER]
	if _scout_boss_scenes(_scout_boss_floor(record)).has(RunMode.canonical(scene_path)):
		return true
	return not record.has("return_phase") and _scout_legacy_scene(int(record.get("return_floor", 0))) == scene_path

## 本次归队带回的奖励是否属于当前Boss；重进Boss房时仍可领取尚未处理的同一份奖励。
static func scout_boss_loot_here(scene_path: String) -> String:
	var record: Dictionary = GameState.chapter4_events.get(GameState.SCOUT_LEDGER, {})
	if not bool(record.get("returned", false)) or not bool(record.get("returned_at_boss", false)):
		return ""
	if str(record.get("return_scene", "")) != RunMode.canonical(scene_path):
		return ""
	return str(record.get("loot_key", ""))

## 归队即结清账目，并冻结带回的一件通用藏品与一次效果选择；重进房间不重发。
static func scout_return(scene_path: String = "") -> String:
	if GameState.scout_away_role().is_empty():
		return ""
	var record: Dictionary = GameState.chapter4_events[GameState.SCOUT_LEDGER]
	var at_boss: bool = _scout_boss_scenes(_scout_boss_floor(record)).has(RunMode.canonical(scene_path))
	var floor_number: int = _scout_boss_floor(record) if at_boss else int(record.get("return_floor", 0))
	var loot_key: String = scout_boss_loot_key(floor_number) if at_boss else scout_loot_key(floor_number)
	record["returned"] = true
	record["returned_at_boss"] = at_boss
	record["return_scene"] = RunMode.canonical(scene_path)
	record["loot_key"] = loot_key
	if GameState.chapter4_loot.has(loot_key):
		return loot_key
	GameState.chapter4_loot[loot_key] = {"tier": "event", "seed": int(record.get("seed", 0)) ^ loot_key.hash(), "chapter": floor_number, "items": [], "abandoned": false}
	## 搜刮记规则层；藏品资格按内容章节换算（战斗模式第三层的内容章节是第2章）。
	var content_chapter: int = int(RunMode.LAYER_CHAPTERS.get(floor_number, floor_number)) if RunMode.is_battle() else floor_number
	var collectible_id: String = freeze_collectible(loot_key, content_chapter, false)
	if not collectible_id.is_empty():
		Chapter4Events.queue_reward(loot_key, "collectible", 0, collectible_id)
	Chapter4Events.queue_reward(loot_key, "effect")
	var effect: Dictionary = (GameState.chapter4_loot[loot_key]["items"] as Array).back()
	## 不预填候选：首次展开时按当时构筑与该层稀有度上限生成，之后沿用缓存。
	effect.erase("options")
	effect["size"] = maxi(int(config()["scout"]["effect_choices"]), int(CrisisLevel.value("scout_effect_choices", 0)))
	return loot_key

## Boss前归队使用独立身份，避免同层旧版跨层归队奖励占用新奖励的位置。
static func scout_boss_loot_key(floor_number: int) -> String:
	return "scout:boss:%d" % floor_number

## 旧版初始房归队搜刮的稳定键，仅用于老账目兜底。
static func scout_loot_key(floor_number: int) -> String:
	return "scout:%d" % floor_number

## 归队提示使用暂离角色的显示名。
static func scout_return_notice() -> String:
	var record: Dictionary = GameState.chapter4_events.get(GameState.SCOUT_LEDGER, {})
	return "%s归队，带回了一些东西" % EffectCatalog.character_name(GameState.normalize_role(str(record.get("role", ""))))

## 本局仍持有百夫长认得的萨卡兹魔剑。
static func centurion_sword_held() -> bool:
	var sword: String = str(config().get("centurion", {}).get("collectible_id", ""))
	return not sword.is_empty() and int(GameState.collectibles.get(sword, 0)) > 0

## 百夫长二选一：交出魔剑则失去该藏品、关底百夫长驰援；留下魔剑则站立队员生命回满、关底不驰援。一房一次。
static func centurion_choose(key: String, pledge: bool, members: Array, chapter: int) -> bool:
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or not _chapter_allowed("centurion", chapter) or not centurion_sword_held():
		return false
	if pledge:
		var next: Dictionary = GameState.collectibles.duplicate(true)
		next.erase(str(config()["centurion"]["collectible_id"]))
		GameState.collectibles = next
		record["last_notice"] = "百夫长收下魔剑，会在决战时赶来"
	else:
		for member: Node in members:
			if is_instance_valid(member) and member.get("is_downed") != true and float(member.get("current_hp")) > 0.0:
				member.set("current_hp", float(member.call("get_max_health")))
				member.emit_signal("hp_changed", float(member.get("current_hp")))
		record["last_notice"] = "全队生命已回满"
	GameState.chapter4_events[CENTURION_LEDGER] = {"pledged": pledge, "from_key": key}
	record["resolved"] = true
	record["centurion_pledged"] = pledge
	_sync_checkpoint()
	return true

## 本局是否已在百夫长事件中交出魔剑；博士关底据此决定百夫长是否驰援。
static func centurion_pledged() -> bool:
	var record: Variant = GameState.chapter4_events.get(CENTURION_LEDGER, {})
	return record is Dictionary and bool((record as Dictionary).get("pledged", false))

## 本局仍持有萨卡兹们要拿回的断旗。
static func standard_held() -> bool:
	var banner: String = str(config().get("standard", {}).get("collectible_id", ""))
	return not banner.is_empty() and int(GameState.collectibles.get(banner, 0)) > 0

## 萨卡兹旗帜二选一：交还断旗则失去该藏品、W的同胞直接升到III、博士战开场立起战旗；留下断旗则站立队员生命回满。一房一次。
static func standard_choose(key: String, give_back: bool, members: Array, chapter: int) -> bool:
	var record: Dictionary = state(key)
	if bool(record.get("resolved", false)) or not _chapter_allowed("standard", chapter) or not standard_held():
		return false
	var rules: Dictionary = config()["standard"]
	if give_back:
		var next: Dictionary = GameState.collectibles.duplicate(true)
		next.erase(str(rules["collectible_id"]))
		GameState.collectibles = next
		## 事件直接给到指定等级（只升不降），不走效果池的逐级与危机门槛。
		var series: String = str(rules["effect_series"])
		var levels: Dictionary = GameState.get_role_effects("w")
		levels[series] = maxi(int(levels.get(series, 0)), int(rules["effect_level"]))
		GameState.role_effect_levels[GameState.normalize_role("w")] = levels
		record["last_notice"] = "萨卡兹们收回断旗，W获得同胞III，决战时会立起战旗"
	else:
		for member: Node in members:
			if is_instance_valid(member) and member.get("is_downed") != true and float(member.get("current_hp")) > 0.0:
				member.set("current_hp", float(member.call("get_max_health")))
				member.emit_signal("hp_changed", float(member.get("current_hp")))
		record["last_notice"] = "全队生命已回满"
	GameState.chapter4_events[STANDARD_LEDGER] = {"returned": give_back, "from_key": key}
	record["resolved"] = true
	record["standard_returned"] = give_back
	_sync_checkpoint()
	return true

## 本局是否已在萨卡兹旗帜事件中交还断旗；博士关底据此在开场立起战旗。
static func standard_returned() -> bool:
	var record: Variant = GameState.chapter4_events.get(STANDARD_LEDGER, {})
	return record is Dictionary and bool((record as Dictionary).get("returned", false))

## 博士战开场战旗的持续秒数。
static func standard_banner_seconds() -> float:
	return float(config().get("standard", {}).get("banner_seconds", 60.0))

## 库存不在死亡回滚范围，仍同步检查点显式副本并截断容量，避免未来恢复旧物。
static func _sync_checkpoint() -> void:
	if GameState.room_checkpoint.has("hp"):
		GameState.room_checkpoint["collectibles"] = GameState.collectibles.duplicate(true)
	GameState.apply_collectible_capacity()
