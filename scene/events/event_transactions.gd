## ===== 跨重试冻结的藏品交换、许愿与事件奖励交易 =====
extends RefCounted
class_name EventTransactions

const CONFIG_PATH: String = "res://resources/config/event_expansion.json" ## 事件概率、类别与投放边界。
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

## 同一房间独立随机流，不消耗战斗随机序列。
static func _rng(key: String, chapter: int, salt: int) -> RandomNumberGenerator:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = key.hash() + chapter * 104729 + salt
	return random

## 交换分组完全由配置决定，未知稀有度不能参与交换。
static func _group(entry: Dictionary) -> String:
	var groups: Dictionary = config().get("exchange", {}).get("rarity_groups", {})
	for key: String in groups:
		if (groups[key] as Array).has(str(entry.get("rarity", ""))):
			return key
	return ""

## 返回本层通用、已实现、尚未持有且非兜底的真实候选。
static func _new_rows(chapter: int) -> Array[Dictionary]:
	return CollectibleCatalog.reward_rows("general", chapter)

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

## 库存不在死亡回滚范围，仍同步检查点显式副本并截断容量，避免未来恢复旧物。
static func _sync_checkpoint() -> void:
	if GameState.room_checkpoint.has("hp"):
		GameState.room_checkpoint["collectibles"] = GameState.collectibles.duplicate(true)
	GameState.apply_collectible_capacity()
