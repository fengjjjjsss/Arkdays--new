## ===== 第五层独立选路（测试性质）：只从 4普通／4难／3高难 中挑本条路线未走过的图 =====
## 只服务 F6/F1 直达的单图试玩；正式十一房路线见 chapter5_route.gd，这里不把11图变成每局必走11房：
## 默认每房出口给两张未走图（下一难度档优先：普通→难→高难，高难之后仍取高难，档内走完再取任意未走图），
## 全部走完回开始界面。显式路径串（难度名或房间ID）用于自动验证与开发入口串联，走完路径串即回开始界面。
## 状态存在 GameState.chapter5_route_state：随换房保留、随中断局保存与继续、reset_run（新局/切档）清空；
## 同房重试不重复登记；从F1/F6直达、而不是从上一房出口进入的图视为新路线起点。
extends RefCounted

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
const NEXT_TIER: Dictionary = {"normal": "hard", "hard": "extreme", "extreme": "extreme"} ## 默认下一档。
const TITLE_EXIT: Dictionary = {"id": "return_title", "title": "返回开始界面", "tier": "reward", "scene_path": "res://scene/title_screen.tscn"}

## 当前路线：visited 已走图（按顺序）、offered 上一房出口提供的候选、plan 显式路径串。
static func state() -> Dictionary:
	var route: Dictionary = GameState.chapter5_route_state
	for key: String in ["visited", "offered", "plan"]:
		if not route.get(key) is Array:
			route[key] = []
	return route

## 设定显式路径串（每项是 normal/hard/extreme 或 c5_ 房间ID，第0项是起点图），同时清空已走记录。
static func set_plan(plan: Array) -> void:
	clear()
	state()["plan"] = plan.duplicate()

## 清除整条路线（含路径串）。
static func clear() -> void:
	GameState.chapter5_route_state.clear()

## 进入一张第五层图：同图重试不重复登记；不是上一房出口候选的图视为新路线起点。
static func enter(room_id: String) -> void:
	var route: Dictionary = state()
	var visited: Array = route["visited"] as Array
	if not visited.is_empty() and str(visited.back()) == room_id:
		return
	if not (route["offered"] as Array).has(room_id):
		visited.clear()
	visited.append(room_id)
	route["offered"] = []

## 注册表中的第五层战斗地图（普通/难/高难）；正式路线的初始房、Boss与安全房不进入试玩选路。
static func rooms() -> Array:
	var registry: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var result: Array = []
	if registry is Dictionary:
		for row: Variant in (registry as Dictionary).get("rooms", []):
			if NEXT_TIER.has(str((row as Dictionary).get("tier", ""))):
				result.append(row)
	return result

## 本房出口候选（至多两项）；同一路线状态下重复调用结果相同（出口配置与提交时一致）。
static func choices(room_id: String) -> Array[Dictionary]:
	var route: Dictionary = state()
	var visited: Array = route["visited"] as Array
	var plan: Array = route["plan"] as Array
	var wanted: String = ""
	if not plan.is_empty():
		if visited.size() >= plan.size():
			route["offered"] = []
			return [TITLE_EXIT.duplicate(true)]
		wanted = str(plan[visited.size()])
	var current_tier: String = "normal"
	var unvisited: Array[Dictionary] = []
	for value: Variant in rooms():
		var entry: Dictionary = value as Dictionary
		if str(entry["id"]) == room_id:
			current_tier = str(entry["tier"])
		if not visited.has(str(entry["id"])):
			unvisited.append(entry)
	var pool: Array[Dictionary] = []
	var tier: String = wanted if not wanted.is_empty() else str(NEXT_TIER.get(current_tier, "extreme"))
	for entry: Dictionary in unvisited:
		if str(entry["id"]) == tier or str(entry["tier"]) == tier:
			pool.append(entry)
	if pool.is_empty() and wanted.is_empty():
		pool = unvisited
	if pool.is_empty():
		route["offered"] = []
		return [TITLE_EXIT.duplicate(true)]
	var salt: String = "|".join(PackedStringArray(visited))
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (salt + str(a["id"])).hash() < (salt + str(b["id"])).hash())
	var result: Array[Dictionary] = []
	var offered: Array = []
	for entry: Dictionary in pool.slice(0, 2):
		var option: Dictionary = entry.duplicate(true)
		option["title"] = "试玩 · " + str(option.get("title", ""))
		result.append(option)
		offered.append(str(entry["id"]))
	route["offered"] = offered
	return result
