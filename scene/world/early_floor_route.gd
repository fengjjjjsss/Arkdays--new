## ===== 前三层路线：只随机选图，不改写已有地图和剧情身份 =====
class_name EarlyFloorRoute
extends RefCounted

const REGISTRY: String = "res://resources/config/early_floor_rooms.json"
var chapter: int = 2 ## 第二层六房、第三层八房，含安全房与Boss。
var _events_enabled: bool = true ## v1旧快照保持原候选顺序。
const ROUTE_VERSION: int = 7 ## 剧情路线的当前版本。
const BATTLE_LAYER2_VERSION: int = 8 ## 战斗模式第二层降低混合节点战斗房权重。
const BATTLE_LAYER2_COMBAT_WEIGHT: float = 0.5 ## 普通、难图相对非战斗候选的单图权重。
var _route_version: int = ROUTE_VERSION ## v1/v2原路线，v3随机图，v4增加安全与跨层商店保底，v5商店可重复且更常出现，v6加入饮料机与先行一步，v7风蚀峡谷升为难图。
const SHOP_CHANCE: float = 0.4 ## v5：混合节点按种子以此概率把商店排进两个出口之一。
var prior_floor_shop: bool = false ## 第三层携带第二层实际走过的商店记录。
var _safe_deadline: int = 1 ## 本层混合节点内，按种子确定安全房最晚出现位置。
var seed_value: int = 0 ## 本层独立随机种子。
var visited: Array[String] = [] ## 当前房也计入，禁止重复。
var rooms: Array[Dictionary] = [] ## 当前章节独立候选池。

## 新路线二层随机普通首战，三层保留章首教学；旧快照重放原入口。
func start(floor_number: int, seed_number: int, events_enabled: bool = true, routing_version: int = ROUTE_VERSION, previous_floor_shop: bool = false) -> void:
	_events_enabled = events_enabled
	_route_version = routing_version
	prior_floor_shop = previous_floor_shop if floor_number == 3 else false
	chapter = floor_number
	var safe_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	safe_rng.seed = seed_number ^ 0x53414645
	_safe_deadline = safe_rng.randi_range(1 if chapter == 2 else 2, room_count() - 3)
	seed_value = seed_number
	visited.clear()
	rooms.clear()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	for row: Dictionary in data.get("rooms", []):
		## 新事件带introduced_version，旧版本快照的候选池与原序保持不变。
		if int(row["chapter"]) == chapter and (_events_enabled or str(row["tier"]) != "event") and int(row.get("introduced_version", 0)) <= _route_version:
			var entry: Dictionary = row.duplicate(true)
			entry["tier"] = _tier_at(entry, _route_version)
			rooms.append(entry)
	if chapter == 3:
		visited.append("chapter3_reward0")
	elif _route_version < 3:
		visited.append("floor2_street")
	else:
		var pool: Array[Dictionary] = []
		for row: Dictionary in rooms:
			if str(row["tier"]) == "normal":
				pool.append(row.duplicate(true))
		_order_pool(pool, 0)
		if not pool.is_empty():
			visited.append(str(pool[0]["id"]))

## 返回实际路线长度。
func room_count() -> int:
	return 6 if chapter == 2 else 8

## 按稳定身份读取脱离注册表的描述。
func descriptor(id: String) -> Dictionary:
	for row: Dictionary in rooms:
		if str(row["id"]) == id:
			return row.duplicate(true)
	return {}

## 当前位置描述，直接场景试玩不伪造正式路线。
func current_room() -> Dictionary:
	return descriptor(visited.back()) if not visited.is_empty() else {}

## 章首后首战随机普通，中段普通/难/安全事件选图，Boss前只随机一张高难。
func choices() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var next: int = visited.size()
	if next >= room_count():
		return result
	var required: String = "mixed"
	if chapter == 3 and next == 1 and _route_version < 3:
		return [descriptor("chapter3_sandridge")]
	if next == room_count() - 1:
		required = "boss"
	elif next == room_count() - 2:
		required = "extreme"
	elif _route_version < 3 and next == room_count() - 3:
		required = "hard"
	elif _route_version >= 3 and chapter == 3 and next == 1:
		required = "normal"
	if _route_version >= 4 and required == "mixed":
		if chapter == 3 and not prior_floor_shop and not has_visited_shop() and next == room_count() - 3:
			required = "shop"
		elif next >= _safe_deadline and not has_visited_safe_room():
			required = "safe"
	var pool: Array[Dictionary] = []
	for row: Dictionary in rooms:
		var tier: String = str(row["tier"])
		var id: String = str(row["id"])
		## v5商店可在同层再次出现，但不会连续两间都是商店。
		var repeatable: bool = _route_version >= 5 and tier == "shop" and str(descriptor(visited.back()).get("tier", "")) != "shop"
		if (visited.has(id) and not repeatable) or bool(row.get("entry_only", false)):
			continue
		## min_depth限定只在本层后段出现的事件（先行一步）。
		if int(row.get("min_depth", 0)) > next:
			continue
		if _route_version >= 5 and tier == "shop" and not repeatable:
			continue
		var reserved: bool = id.ends_with("_hard") or id.ends_with("_extreme")
		var mixed: bool = required == "mixed" and tier in ["normal", "hard", "reward", "shop", "event"]
		var fixed: bool = tier == required or (required == "safe" and tier in ["reward", "shop"])
		if _route_version < 3:
			mixed = required == "mixed" and not reserved and tier in ["normal", "hard", "extreme", "reward", "shop", "event"]
			fixed = (required in ["hard", "extreme"] and reserved and tier == required) or (required == "boss" and tier == required)
		if mixed or fixed:
			pool.append(row.duplicate(true))
	_order_pool(pool, next, _route_version == BATTLE_LAYER2_VERSION and required == "mixed")
	if _route_version >= 5 and required == "mixed":
		_promote_shop(pool, next)
	var limit: int = 1 if _route_version >= 3 and required in ["extreme", "normal"] else 2
	for row: Dictionary in pool:
		result.append(row)
		if result.size() == limit:
			break
	return result

## 首房与每个节点使用同一稳定排序及独立随机源，重试不重新抽图。
func _order_pool(pool: Array[Dictionary], depth: int, weighted: bool = false) -> void:
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["id"]) < str(b["id"]))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value + depth * 104729
	if weighted:
		var weights: PackedFloat32Array = PackedFloat32Array()
		for row: Dictionary in pool:
			weights.append(BATTLE_LAYER2_COMBAT_WEIGHT if str(row["tier"]) in ["normal", "hard"] else 1.0)
		var ordered: Array[Dictionary] = []
		while not pool.is_empty():
			var index: int = rng.rand_weighted(weights)
			ordered.append(pool[index])
			pool.remove_at(index)
			weights.remove_at(index)
		pool.assign(ordered)
		return
	for index: int in range(pool.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var item: Dictionary = pool[index]
		pool[index] = pool[other]
		pool[other] = item

## v5：按本节点独立种子判定，命中时把商店提到首位，保证出现在出口中。
func _promote_shop(pool: Array[Dictionary], depth: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (seed_value ^ 0x53484f50) + depth * 7919
	if rng.randf() >= SHOP_CHANCE:
		return
	for index: int in range(pool.size()):
		if str(pool[index]["tier"]) == "shop":
			var shop: Dictionary = pool[index]
			pool.remove_at(index)
			pool.insert(0, shop)
			return

## 只把实际走过的商店计入跨层保障，不把展示但未选择的候选计入。
func has_visited_shop() -> bool:
	for id: String in visited:
		if str(descriptor(id).get("tier", "")) == "shop":
			return true
	return false

## 每层保障额外休整房；章首教学与可能发生战斗的事件不算安全房。
func has_visited_safe_room() -> bool:
	for id: String in visited:
		var row: Dictionary = descriptor(id)
		if not bool(row.get("entry_only", false)) and str(row.get("tier", "")) in ["reward", "shop"]:
			return true
	return false

## 只允许走实际展示的出口，防止越级、重复和重入。
func choose(id: String) -> bool:
	for row: Dictionary in choices():
		if str(row["id"]) == id:
			visited.append(id)
			return true
	return false

## 快照通过种子和实际选择重放，不保存全局随机数状态。
func capture() -> Dictionary:
	var snapshot: Dictionary = {"version": _route_version, "chapter": chapter, "seed_value": seed_value, "visited": visited.duplicate()}
	if _route_version >= 3:
		snapshot["events_enabled"] = _events_enabled
	if _route_version >= 4:
		snapshot["prior_floor_shop"] = prior_floor_shop
	return snapshot

## 校验后原子恢复，非法快照不破坏当前路线。
func restore(data: Dictionary) -> bool:
	if not _is_integer(data.get("version")) or int(data["version"]) not in [1, 2, 3, 4, 5, 6, 7, BATTLE_LAYER2_VERSION] or not _is_integer(data.get("chapter")) or int(data["chapter"]) not in [2, 3] or not _is_integer(data.get("seed_value")) or not data.get("visited") is Array:
		return false
	if int(data["version"]) == BATTLE_LAYER2_VERSION and int(data["chapter"]) != 3:
		return false
	var ids: Array = data["visited"]
	var candidate: EarlyFloorRoute = EarlyFloorRoute.new()
	if int(data["version"]) >= 3 and not data.get("events_enabled", true) is bool:
		return false
	var enabled_events: bool = bool(data.get("events_enabled", true)) if int(data["version"]) >= 3 else int(data["version"]) >= 2
	if int(data["version"]) >= 4 and not data.get("prior_floor_shop", false) is bool:
		return false
	candidate.start(int(data["chapter"]), int(data["seed_value"]), enabled_events, int(data["version"]), bool(data.get("prior_floor_shop", false)))
	if ids.is_empty() or ids.size() > candidate.room_count() or ids[0] != candidate.visited[0]:
		return false
	for index: int in range(1, ids.size()):
		if not ids[index] is String or not candidate.choose(str(ids[index])):
			return false
	_events_enabled = candidate._events_enabled
	_route_version = candidate._route_version
	prior_floor_shop = candidate.prior_floor_shop
	_safe_deadline = candidate._safe_deadline
	chapter = candidate.chapter
	seed_value = candidate.seed_value
	visited.assign(candidate.visited)
	rooms.assign(candidate.rooms)
	return true

## JSON将整型还原为浮点；只接受无小数的有限整数。
func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(float(value)) and float(value) == floor(float(value)))

## 直达旧地图也使用注册表的新难度分类，奖励与路线标签保持一致。
static func tier_for_path(path: String) -> String:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	for row: Dictionary in data.get("rooms", []):
		if str(row.get("scene_path", "")) == path:
			return _tier_at(row, ROUTE_VERSION)
	return "normal"

## 房间在某个路线版本下的难度档：v7起读 tier_v7（风蚀峡谷加编为难图），旧快照沿用原 tier 以便照原样重放。
static func _tier_at(row: Dictionary, version: int) -> String:
	if version >= 7 and row.has("tier_v7"):
		return str(row["tier_v7"])
	return str(row.get("tier", "normal"))
