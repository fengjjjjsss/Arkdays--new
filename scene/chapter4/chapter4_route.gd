## ===== Chapter four deterministic route framework (prototype descriptors) =====
class_name Chapter4Route
extends RefCounted

const REGISTRY_PATH: String = "res://resources/config/chapter4_rooms.json"
const SNAPSHOT_VERSION: int = 8 ## v8：事件池加入先行一步，旧版本按introduced_version保持原池。
const SECOND_SHOP_CHANCE: float = 0.5 ## v7：再安排一间不相邻商店的概率。
var _legacy_schedule: bool = false ## 兼容未加入商店的旧路线快照。
var _event_revision: int = SNAPSHOT_VERSION ## v3旧路线保留工坊与原随机序列。
var _events_enabled: bool = true ## 旧版快照保持原商店与战斗排程。
const ROOM_COUNT: int = 9

var depth: int = -1 ## Zero based current room; -1 before start.
var seed_value: int = 0 ## Seed fixes schedule and all candidate orderings.
var visited: Array[String] = [] ## Includes the current room; IDs never repeat.
var consumed_events: Dictionary = {} ## event_id -> depth与replacement_id，不占额外路线深度。
var occupation_clears: Array[String] = [] ## Unique rooms won by capturing every blue group in this run.
var _rooms: Dictionary = {} ## Runtime descriptors indexed by room ID.
var _pools: Dictionary = {} ## Seeded ordering of each room tier.
var _schedule: Array[String] = [] ## Future tiers are fixed before any branch choice.

## Load descriptors without installing an autoload or touching gameplay state.
func _init() -> void:
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	if not decoded is Dictionary:
		push_error("Chapter4Route: invalid room registry")
		return
	var entries: Array = (decoded as Dictionary).get("rooms", [])
	for entry: Variant in entries:
		if entry is Dictionary:
			var descriptor: Dictionary = entry as Dictionary
			_rooms[str(descriptor.get("id", ""))] = descriptor.duplicate(true)

## Preselect a feasible schedule and shuffle each pool with an isolated RNG.
func start(p_seed_value: int, legacy: bool = false, events_enabled: bool = true, event_revision: int = SNAPSHOT_VERSION) -> void:
	_event_revision = 1 if legacy else (2 if not events_enabled else event_revision)
	_legacy_schedule = legacy
	_events_enabled = events_enabled and not legacy
	seed_value = p_seed_value
	depth = -1
	visited.clear()
	consumed_events.clear()
	occupation_clears.clear()
	_pools.clear()
	_schedule.clear()
	for index: int in range(room_count() - 3):
		_schedule.append("normal")
	_schedule.append_array(["special", "reward", "boss"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var hard_count: int = rng.randi_range(3, 4) if _event_revision < 5 else rng.randi_range(2, 3)
	var hard_positions: Array = range(2, room_count() - 3)
	_shuffle(hard_positions, rng)
	for index: int in range(hard_count):
		_schedule[int(hard_positions[index])] = "hard"
	var reward_chance: float = 0.60 if _event_revision == 5 else 0.40
	var extra_reward: bool = rng.randi_range(0, 1) == 1 if _event_revision < 5 else rng.randf() < reward_chance
	if extra_reward:
		var reward_positions: Array = []
		for index: int in range(1, room_count() - 3):
			if _schedule[index] == "normal":
				reward_positions.append(index)
		_schedule[int(reward_positions[rng.randi_range(0, reward_positions.size() - 1)])] = "reward"
	for tier: String in ["normal", "hard", "special", "reward", "boss", "shop"]:
		var pool: Array = []
		for room_id: String in _rooms:
			var room: Dictionary = _rooms[room_id]
			if not bool(room.get("route_pool", true)):
				continue
			var room_tier: String = str(room.get("tier", ""))
			if room_tier == tier or (tier == "special" and room_tier in ["extreme", "hidden"]):
				pool.append(room_id)
		# Canonical sorting makes registry entry order irrelevant to saved seeds.
		pool.sort()
		_shuffle(pool, rng)
		_pools[tier] = pool
	if not legacy:
		var shop_positions: Array[int] = []
		for index: int in range(1, room_count() - 3):
			if _schedule[index] == "normal":
				shop_positions.append(index)
		if not shop_positions.is_empty() and not (_pools.get("shop", []) as Array).is_empty():
			var first_shop: int = shop_positions[rng.randi_range(0, shop_positions.size() - 1)]
			_schedule[first_shop] = "shop"
			if _event_revision >= 7:
				_place_second_shop(first_shop)
	if _events_enabled:
		_install_event_schedule()
	var initial_pool: Array = _pools.get("normal", [])
	if not initial_pool.is_empty():
		visited.append(str(initial_pool[0]))
		depth = 0

## v7：独立随机源决定是否再开一间商店，只占普通槽且不与第一间相邻；不扰动旧排程随机序列。
func _place_second_shop(first_shop: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x53484f50
	if rng.randf() >= SECOND_SHOP_CHANCE:
		return
	var positions: Array[int] = []
	for index: int in range(1, room_count() - 3):
		if _schedule[index] == "normal" and absi(index - first_shop) > 1:
			positions.append(index)
	if not positions.is_empty():
		_schedule[positions[rng.randi_range(0, positions.size() - 1)]] = "shop"

## 返回本局选路房数；旧快照保持十房，新局九房，均不含章首。
func room_count() -> int:
	return 10 if _event_revision < 5 else ROOM_COUNT

## 中前段概率用一个战斗槽投放事件；不覆盖商店、奖励与固定尾段。
func _install_event_schedule() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	var rules: Dictionary = registry.get("event_rules", {})
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x4e564e54
	var event_pool: Array = []
	for room_id: String in _rooms:
		var entry: Dictionary = _rooms[room_id]
		var introduced: int = int(entry.get("introduced_version", 3))
		var retired: int = int(entry.get("retired_version", 999))
		if str(entry.get("tier", "")) == "event" and _event_revision >= introduced and _event_revision < retired:
			event_pool.append(room_id)
	event_pool.sort()
	_shuffle(event_pool, rng)
	_pools["event"] = event_pool
	var first: int = clampi(int(rules.get("depth_min", 1)), 1, room_count() - 4)
	var last: int = clampi(6 if _event_revision < 5 else int(rules.get("depth_max", 5)), first, room_count() - 4)
	var positions: Array[int] = []
	for index: int in range(first, last + 1):
		if _schedule[index] in ["normal", "hard"]:
			positions.append(index)
	var chance: float = 0.35 if _event_revision < 5 else (0.40 if _event_revision == 5 else float(rules.get("chance", 0.60)))
	if not event_pool.is_empty() and not positions.is_empty() and rng.randf() < clampf(chance, 0.0, 1.0):
		_schedule[positions[rng.randi_range(0, positions.size() - 1)]] = "event"

## 争执替换当前事件槽，保留消费历史并为固定尾段预留另一张高难图。
## 不增加depth、不消耗下一个正常选路槽；重复操作不会再次换图。
func replace_current_event_with_extreme() -> Dictionary:
	var room: Dictionary = current_room()
	var event_id: String = str(room.get("id", ""))
	if str(room.get("tier", "")) != "event" or consumed_events.has(event_id):
		return {}
	var reserved: String = ""
	for value: Variant in _pools.get("special", []):
		var id: String = str(value)
		if str(_rooms[id].get("tier", "")) == "extreme" and not visited.has(id):
			reserved = id
			break
	for value: Variant in _pools.get("special", []):
		var id: String = str(value)
		if str(_rooms[id].get("tier", "")) == "extreme" and id != reserved and not visited.has(id):
			consumed_events[event_id] = {"depth": depth, "replacement_id": id}
			visited[depth] = id
			return (_rooms[id] as Dictionary).duplicate(true)
	return {}
## Return a detached descriptor so callers cannot mutate the registry.
func current_room() -> Dictionary:
	if depth < 0 or visited.is_empty():
		return {}
	return (_rooms[visited.back()] as Dictionary).duplicate(true)

## Offer two unused maps where possible; the final boss has one incoming choice.
func choices() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if depth < 0 or depth >= room_count() - 1:
		return result
	if depth == room_count() - 3 and str(current_room().get("id", "")) == "hidden":
		result.append((_rooms["reward_3"] as Dictionary).duplicate(true))
		return result
	var tier: String = _schedule[depth + 1]
	if tier == "special":
		for candidate: Variant in _pools.get("special", []):
			var candidate_id: String = str(candidate)
			if str(_rooms[candidate_id]["tier"]) == "extreme" and not visited.has(candidate_id):
				result.append((_rooms[candidate_id] as Dictionary).duplicate(true))
				break
		if occupation_clears.size() >= 2:
			result.append((_rooms["hidden"] as Dictionary).duplicate(true))
		return result
	var pool: Array = _pools.get(tier, [])
	for candidate: Variant in pool:
		var room_id: String = str(candidate)
		# Reserve terminal supplies for the fixed reward-before-Boss slot.
		if room_id == "reward_3" and depth < room_count() - 3:
			continue
		if room_id == "hidden" and occupation_clears.size() < 2:
			continue
		## min_depth限定只在本层后段出现的事件（先行一步）。
		if int(_rooms[room_id].get("min_depth", 0)) > depth + 1:
			continue
		## 商店可在同一路线再次出现（v7第二间商店）；其余房间不重复。
		if (not visited.has(room_id) or tier == "shop") and not consumed_events.has(room_id):
			result.append((_rooms[room_id] as Dictionary).duplicate(true))
			if result.size() == 2:
				break
	return result

## Count only a real occupation victory in the current combat room, once per ID.
func record_completion(room_id: String, reason: String) -> void:
	if reason != "occupation" or occupation_clears.has(room_id):
		return
	var room: Dictionary = current_room()
	if str(room.get("id", "")) == room_id and str(room.get("tier", "")) in ["normal", "hard", "extreme"] and int(room.get("blue_gates", 0)) > 0:
		occupation_clears.append(room_id)

## Advance only through an offered choice; rejected IDs leave the entire state intact.
func choose(room_id: String) -> bool:
	for descriptor: Dictionary in choices():
		if str(descriptor["id"]) == room_id:
			visited.append(room_id)
			depth += 1
			return true
	return false

## Persist a replayable route rather than RNG internals; retries cannot reroll choices.
func capture() -> Dictionary:
	return {"version": 1 if _legacy_schedule else (_event_revision if _events_enabled else 2), "seed_value": seed_value, "depth": depth, "visited": visited.duplicate(), "occupation_clears": occupation_clears.duplicate(), "consumed_events": consumed_events.duplicate(true)}

## 校验并重放整条路线；事件原位替换也作为合法历史重放，失败不污染当前状态。
func restore(data: Dictionary) -> bool:
	var saved_version: Variant = data.get("version", null)
	if not _is_integer(saved_version) or int(saved_version) not in [1, 2, 3, 4, 5, 6, 7, SNAPSHOT_VERSION]:
		return false
	var saved_seed: Variant = data.get("seed_value", null)
	var saved_depth: Variant = data.get("depth", null)
	var saved_visited: Variant = data.get("visited", null)
	var saved_clears: Variant = data.get("occupation_clears", [])
	var saved_events: Variant = data.get("consumed_events", {})
	if not _is_integer(saved_seed) or not _is_integer(saved_depth) or not saved_visited is Array or not saved_clears is Array or not saved_events is Dictionary:
		return false
	var ids: Array = saved_visited as Array
	var event_history: Dictionary = saved_events as Dictionary
	var restored_depth: int = int(saved_depth)
	if restored_depth < -1 or restored_depth >= (10 if int(saved_version) < 5 else ROOM_COUNT) or ids.size() != restored_depth + 1:
		return false
	if int(saved_version) < 3 and not event_history.is_empty():
		return false
	var by_depth: Dictionary = {}
	for event_id: Variant in event_history:
		var entry: Variant = event_history[event_id]
		if not event_id is String or not _rooms.has(event_id) or str(_rooms[event_id].get("tier", "")) != "event" or not entry is Dictionary:
			return false
		var event_depth: Variant = entry.get("depth", null)
		var replacement: Variant = entry.get("replacement_id", null)
		if not _is_integer(event_depth) or int(event_depth) < 1 or int(event_depth) > (6 if int(saved_version) < 5 else ROOM_COUNT - 4) or int(event_depth) > restored_depth or by_depth.has(int(event_depth)):
			return false
		if not replacement is String or not _rooms.has(replacement) or str(_rooms[replacement].get("tier", "")) != "extreme" or ids[int(event_depth)] != replacement or ids.has(event_id):
			return false
		by_depth[int(event_depth)] = str(event_id)
	var unique_clears: Dictionary = {}
	for clear_id: Variant in saved_clears:
		if not clear_id is String or unique_clears.has(clear_id) or not ids.has(clear_id) or not _rooms.has(clear_id) or not str(_rooms[clear_id].get("tier", "")) in ["normal", "hard", "extreme"]:
			return false
		unique_clears[clear_id] = true
	var candidate: RefCounted = (get_script() as Script).new() as RefCounted
	candidate.call("start", int(saved_seed), int(saved_version) == 1, int(saved_version) >= 3, int(saved_version))
	if restored_depth == -1:
		candidate.set("depth", -1)
		(candidate.get("visited") as Array).clear()
		(candidate.get("_pools") as Dictionary).clear()
		(candidate.get("_schedule") as Array).clear()
	else:
		for index: int in range(ids.size()):
			if not ids[index] is String:
				return false
			var room_id: String = str(ids[index])
			if index == 0:
				if str(candidate.call("current_room").get("id", "")) != room_id:
					return false
			elif by_depth.has(index):
				if not bool(candidate.call("choose", str(by_depth[index]))):
					return false
				var replaced: Dictionary = candidate.call("replace_current_event_with_extreme")
				if str(replaced.get("id", "")) != room_id:
					return false
			elif not bool(candidate.call("choose", room_id)):
				return false
			if unique_clears.has(room_id):
				candidate.call("record_completion", room_id, "occupation")
	_legacy_schedule = bool(candidate.get("_legacy_schedule"))
	_events_enabled = bool(candidate.get("_events_enabled"))
	_event_revision = int(candidate.get("_event_revision"))
	seed_value = int(candidate.get("seed_value"))
	depth = int(candidate.get("depth"))
	visited.assign(candidate.get("visited"))
	occupation_clears.assign(candidate.get("occupation_clears"))
	consumed_events = (candidate.get("consumed_events") as Dictionary).duplicate(true)
	_pools = (candidate.get("_pools") as Dictionary).duplicate(true)
	_schedule.assign(candidate.get("_schedule"))
	return true
## JSON round trips store integral numbers as floats; reject fractional values.
func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(float(value)) and float(value) == floor(float(value)))

## Fisher-Yates uses only the local generator and never changes global randomness.
func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for index: int in range(values.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var value: Variant = values[index]
		values[index] = values[other]
		values[other] = value
