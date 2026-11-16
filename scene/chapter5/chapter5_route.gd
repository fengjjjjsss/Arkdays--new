## ===== 第五层正式路线：十一房（初始房→九间选路房→Boss），每次出口给2—3个候选 =====
## 深度0是初始房、深度10是Boss；中间九房按 chapter5_rooms.json 的 route_rules 保底：
## 至少1商店、1奖励、2事件、1普通、1高难，其余类型随机。候选可以同类型，但战斗与事件房不重复
## （同组候选也不重复），商店与奖励这类安全房可在不同深度再次出现，同组至多两个安全房。
## 路线v2起最后一间选路房（Boss前一房）固定为 final_room_tier（商店），只给这一个出口；房间可配最早深度
## min_depth，introduced_version 高于路线版本的房间不进候选。v3 起总房数由十二减为十一（legacy_room_count 保留旧值），
## 旧v1/v2快照按原规则与原房数重放，候选不变。
## 候选由种子与已走房间决定，重试、读档重放结果不变；只要按候选前进，任何一条路线都满足保底。
## 注册表 requires_collectible 标注的专属事件房（萨卡兹魔剑→百夫长）只在开局时持有该藏品的路线出现，
## 且在同类型中优先抽取；开局持有清单 held_gates 随快照保存，中途得失藏品不改变重放候选。
class_name Chapter5Route
extends Chapter4Route

const REGISTRY: String = "res://resources/config/chapter5_rooms.json"
const ROUTE_VERSION: int = 3 ## 第五层路线快照版本，独立于第四层；v2 起最后一房固定商店、事件房有最早深度；v3 起少一间选路房。
const START_ID: String = "c5_start"
const BOSS_ID: String = "c5_boss"
const LEVEL_BASE: int = 36 ## 全局房间序号：第四层终局（27+8）之后的第五层初始房，选路房按深度递增。
const SAFE_TIERS: Array[String] = ["shop", "reward"]
const ROUTE_TIERS: Array[String] = ["normal", "hard", "extreme", "event", "shop", "reward"]
var rules: Dictionary = {} ## 注册表 route_rules：房数、候选数、保底、上限、权重与最早深度。
var rules_version: int = ROUTE_VERSION ## 本路线遵循的规则版本；旧快照重放时沿用快照版本。
var held_gates: Array[String] = [] ## 开局时持有、能开启专属事件房的藏品ID（已排序）。
var boss_jump_depth: int = -1 ## 米莎被夺走时所在深度：该房出口只通Boss；-1为未发生。

## 父类构造先读第四层注册表，这里换成第五层房间与路线规则。
func _init() -> void:
	_rooms.clear()
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(registry_path()))
	if not decoded is Dictionary:
		push_error("Chapter5Route: invalid room registry " + registry_path())
		return
	rules = ((decoded as Dictionary).get("route_rules", {}) as Dictionary).duplicate(true)
	for entry: Variant in (decoded as Dictionary).get("rooms", []):
		if entry is Dictionary:
			var descriptor: Dictionary = entry as Dictionary
			_rooms[str(descriptor.get("id", ""))] = descriptor.duplicate(true)

## 新路线从初始房开始；第四层的旧版参数只为保持同签名，第五层不使用。
func start(p_seed_value: int, legacy: bool = false, events_enabled: bool = true, event_revision: int = SNAPSHOT_VERSION) -> void:
	seed_value = p_seed_value
	rules_version = route_version()
	visited.clear()
	held_gates.clear()
	boss_jump_depth = -1
	consumed_events.clear()
	occupation_clears.clear()
	_pools.clear()
	_schedule.clear()
	visited.append(start_id())
	depth = 0

## 本路线的房间注册表；战斗模式第三层覆盖。
func registry_path() -> String:
	return REGISTRY

## 初始房ID。
func start_id() -> String:
	return START_ID

## 本路线最后一房（Boss）的房间ID；第三层按本局抽到的干员选房。
func boss_id() -> String:
	return BOSS_ID

## 快照里记录的层号，读档时用来区分不同层的路线。
func floor_number() -> int:
	return 5

## 新路线采用的规则版本。
func route_version() -> int:
	return ROUTE_VERSION

## 新路线开局时按实际持有的藏品开启专属事件房；之后只随快照重放，不再读取当前库存。
func open_collectible_gates() -> void:
	held_gates.clear()
	for room_id: String in _rooms:
		var gate: String = str((_rooms[room_id] as Dictionary).get("requires_collectible", ""))
		if not gate.is_empty() and not held_gates.has(gate) and GameState.has_collectible(gate):
			held_gates.append(gate)
	held_gates.sort()

## 米莎被夺走：当前房的出口改为只通Boss，余下选路房全部跳过；重复调用不改变首次深度。
func jump_to_boss() -> void:
	if boss_jump_depth < 0:
		boss_jump_depth = depth

## 含初始房与Boss的总房数。
func room_count() -> int:
	return room_count_for(rules_version)

## 指定规则版本的总房数：v3 起读 room_count，旧版本读 legacy_room_count。
func room_count_for(version: int) -> int:
	return int(rules.get("room_count", 11)) if version >= 3 else int(rules.get("legacy_room_count", 12))

## 第五层没有“争执换高难”事件，事件槽不被替换。
func replace_current_event_with_extreme() -> Dictionary:
	return {}

## 本房出口候选：最后一间选路房只通Boss，v2 起它本身固定为商店；其余深度给2—3个满足保底可行性的候选。
func choices() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if depth < 0 or depth >= room_count() - 1:
		return result
	if boss_jump_depth >= 0 and depth >= boss_jump_depth:
		if depth == boss_jump_depth and _rooms.has(boss_id()):
			result.append((_rooms[boss_id()] as Dictionary).duplicate(true))
		return result
	var slot: int = depth + 1
	if slot == room_count() - 1:
		if _rooms.has(boss_id()):
			result.append((_rooms[boss_id()] as Dictionary).duplicate(true))
		return result
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = ("%d|%s" % [seed_value, "|".join(PackedStringArray(visited))]).hash()
	var final_tier: String = final_room_tier()
	if slot == final_slot() and not final_tier.is_empty():
		var none: Array[String] = []
		var fixed: String = _pick_room(final_tier, none, slot, rng)
		if not fixed.is_empty():
			result.append((_rooms[fixed] as Dictionary).duplicate(true))
		return result
	var counts: Dictionary = _planned_counts()
	## remaining：本房之后、Boss之前还剩的可选选路房数（固定的最后一房不计）。
	var remaining: int = room_count() - 2 - slot - (0 if final_tier.is_empty() else 1)
	var allowed: Array[String] = []
	for tier: String in ROUTE_TIERS:
		if tier_allowed(tier, slot, counts, remaining):
			allowed.append(tier)
	var options: Array = rules.get("options", [2, 3]) as Array
	var want: int = int(options[1]) if rng.randf() < float(rules.get("three_option_chance", 0.5)) else int(options[0])
	var max_safe: int = int(rules.get("max_safe_options", 2))
	var picked: Array[String] = []
	var safe: int = 0
	while result.size() < want and not allowed.is_empty():
		var tier: String = _weighted_tier(allowed, counts, remaining, rng)
		if tier in SAFE_TIERS and safe >= max_safe:
			allowed.erase(tier)
			continue
		var room_id: String = _pick_room(tier, picked, slot, rng)
		if room_id.is_empty():
			allowed.erase(tier)
			continue
		picked.append(room_id)
		if tier in SAFE_TIERS:
			safe += 1
		result.append((_rooms[room_id] as Dictionary).duplicate(true))
	return result

## 最后一间选路房固定的类型；v1 路线或未配置时为空。
func final_room_tier() -> String:
	return str(rules.get("final_room_tier", "")) if rules_version >= 2 else ""

## 最后一间选路房的深度（Boss前一房）。
func final_slot() -> int:
	return room_count() - 2

## 已走房间加上预留的固定最后一房，供上限与保底可行性判断。
func _planned_counts() -> Dictionary:
	var counts: Dictionary = tier_counts()
	var final_tier: String = final_room_tier()
	if not final_tier.is_empty() and depth + 1 < final_slot():
		counts[final_tier] = int(counts.get(final_tier, 0)) + 1
	return counts

## 已走选路房（不含初始房）的类型计数。
func tier_counts() -> Dictionary:
	var counts: Dictionary = {}
	for index: int in range(1, visited.size()):
		var tier: String = str((_rooms.get(visited[index], {}) as Dictionary).get("tier", ""))
		counts[tier] = int(counts.get(tier, 0)) + 1
	return counts

## 选了该类型后剩余房数仍能补齐所有保底，且不超上限、不早于最早深度、安全房不连续同类。
func tier_allowed(tier: String, slot: int, counts: Dictionary, remaining: int) -> bool:
	if int(counts.get(tier, 0)) >= int((rules.get("caps", {}) as Dictionary).get(tier, 99)):
		return false
	if slot < int((rules.get("min_depth", {}) as Dictionary).get(tier, 1)):
		return false
	if tier in SAFE_TIERS and visited.size() > 1 and str((_rooms.get(visited.back(), {}) as Dictionary).get("tier", "")) == tier:
		return false
	if tier in SAFE_TIERS and tier == final_room_tier() and slot == final_slot() - 1:
		return false
	return missing_after(tier, counts) <= remaining

## 假设本房选了该类型，之后还缺多少个保底房。
func missing_after(tier: String, counts: Dictionary) -> int:
	var missing: int = 0
	var required: Dictionary = rules.get("required", {}) as Dictionary
	for key: Variant in required:
		var have: int = int(counts.get(str(key), 0)) + (1 if str(key) == tier else 0)
		missing += maxi(0, int(required[key]) - have)
	return missing

## 按权重抽类型；尚缺保底的类型随剩余房数减少而加权，最后几房自然收束到保底。
func _weighted_tier(allowed: Array[String], counts: Dictionary, remaining: int, rng: RandomNumberGenerator) -> String:
	var weights: Dictionary = rules.get("weights_v%d" % rules_version, rules.get("weights", {})) as Dictionary
	var required: Dictionary = rules.get("required", {}) as Dictionary
	var missing: int = missing_after("", counts)
	var total: float = 0.0
	var table: Array[float] = []
	for tier: String in allowed:
		var weight: float = float(weights.get(tier, 1.0))
		if int(counts.get(tier, 0)) < int(required.get(tier, 0)):
			weight *= 1.0 + 3.0 * float(missing) / float(remaining + 1)
		table.append(weight)
		total += weight
	var roll: float = rng.randf() * total
	for index: int in range(allowed.size()):
		roll -= table[index]
		if roll <= 0.0:
			return allowed[index]
	return str(allowed.back())

## 该类型下可选的房间：战斗与事件本路线未走过，同组候选不重复；v2 起还要达到房间最早深度、
## 且房间引入版本不高于路线版本。按ID排序后用本深度随机源抽取。
func _pick_room(tier: String, picked: Array[String], slot: int, rng: RandomNumberGenerator) -> String:
	var pool: Array[String] = []
	for room_id: String in _rooms:
		var room: Dictionary = _rooms[room_id] as Dictionary
		if str(room.get("tier", "")) != tier or not bool(room.get("route_pool", true)) or picked.has(room_id):
			continue
		if int(room.get("introduced_version", 1)) > rules_version:
			continue
		if rules_version >= 2 and slot < int(room.get("min_depth", 0)):
			continue
		if tier not in SAFE_TIERS and visited.has(room_id):
			continue
		var gate: String = str(room.get("requires_collectible", ""))
		if not gate.is_empty() and not held_gates.has(gate):
			continue
		pool.append(room_id)
	if pool.is_empty():
		return ""
	## 已开启的专属事件房在同类型中优先：开局持有对应藏品就能在首个事件候选里遇到。
	var gated: Array[String] = []
	for room_id: String in pool:
		if not str((_rooms[room_id] as Dictionary).get("requires_collectible", "")).is_empty():
			gated.append(room_id)
	if not gated.is_empty():
		pool = gated
	pool.sort()
	return pool[rng.randi_range(0, pool.size() - 1)]

## 只保存可重放的路线身份；候选由种子与已走房间重新推导。
func capture() -> Dictionary:
	var snapshot: Dictionary = {"version": rules_version, "floor": floor_number(), "seed_value": seed_value, "depth": depth, "visited": visited.duplicate(), "occupation_clears": occupation_clears.duplicate(), "held_gates": held_gates.duplicate()}
	if boss_jump_depth >= 0:
		snapshot["boss_jump_depth"] = boss_jump_depth
	return snapshot

## 校验并按候选逐房重放；任何一步不是当时的合法候选都拒绝，失败不污染当前状态。
func restore(data: Dictionary) -> bool:
	var saved_version: int = int(data.get("version", -1))
	if saved_version < 1 or saved_version > route_version() or int(data.get("floor", 0)) != floor_number():
		return false
	var saved_seed: Variant = data.get("seed_value", null)
	var saved_depth: Variant = data.get("depth", null)
	var saved_visited: Variant = data.get("visited", null)
	var saved_clears: Variant = data.get("occupation_clears", [])
	var saved_gates: Variant = data.get("held_gates", [])
	if not _is_integer(saved_seed) or not _is_integer(saved_depth) or not saved_visited is Array or not saved_clears is Array or not saved_gates is Array:
		return false
	var ids: Array = saved_visited as Array
	if int(saved_depth) < 0 or int(saved_depth) >= room_count_for(saved_version) or ids.size() != int(saved_depth) + 1 or ids.is_empty() or str(ids[0]) != start_id():
		return false
	var candidate: Chapter5Route = (get_script() as Script).new() as Chapter5Route
	candidate.start(int(saved_seed))
	candidate.rules_version = saved_version
	candidate.boss_jump_depth = int(data.get("boss_jump_depth", -1))
	for gate: Variant in saved_gates:
		if not gate is String:
			return false
		candidate.held_gates.append(str(gate))
	for index: int in range(1, ids.size()):
		if not ids[index] is String or not candidate.choose(str(ids[index])):
			return false
	for clear_id: Variant in saved_clears:
		if not clear_id is String or not ids.has(clear_id):
			return false
		candidate.occupation_clears.append(str(clear_id))
	seed_value = candidate.seed_value
	rules_version = candidate.rules_version
	held_gates.assign(candidate.held_gates)
	boss_jump_depth = candidate.boss_jump_depth
	depth = candidate.depth
	visited.assign(candidate.visited)
	occupation_clears.assign(candidate.occupation_clears)
	consumed_events.clear()
	return true
