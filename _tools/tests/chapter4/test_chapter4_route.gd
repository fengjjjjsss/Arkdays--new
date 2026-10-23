## ===== Deterministic chapter-four route regression =====
## Run: godot --headless --path . --script res://_tools/tests/chapter4/test_chapter4_route.gd
extends SceneTree

const ROUTE_SCRIPT: Script = preload("res://scene/chapter4/chapter4_route.gd")
var _checks: int = 0 ## Aggregated assertions, printed only at completion.
var _failures: int = 0 ## Any failed assertion makes the process fail.
var _completed_paths: int = 0 ## Actual nine-room routes checked.
var _seen_rooms: Dictionary = {} ## Ensure seed coverage reaches every descriptor.
var _hard_counts: Dictionary = {} ## Both supported hard-room totals must occur.
var _early_rewards: Dictionary = {} ## Both optional early reward schedules must occur.

## Defer until autoload setup completes; the route itself never uses autoloads.
func _initialize() -> void:
	call_deferred("_run")

## Collect failures without hiding a failing exit status.
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("CHAPTER4_ROUTE_FAIL: " + label)

## Validate registry, terminal states, malformed saves and many actual branch paths.
func _run() -> void:
	_test_registry()
	_test_hidden_seventh_slot()
	_test_idle_and_invalid_saves()
	for route_seed: int in range(256):
		for strategy: int in range(2):
			var route: RefCounted = ROUTE_SCRIPT.new() as RefCounted
			route.call("start", route_seed)
			for room_depth: int in range(9):
				if strategy == 1:
					route.call("record_completion", str(route.call("current_room")["id"]), "occupation")
				_check_room(route)
				_check_snapshot(route)
				var options: Array[Dictionary] = route.call("choices")
				if options.is_empty():
					break
				_check(bool(route.call("choose", str(options[strategy % options.size()]["id"]))), "offered branch accepted")
			_check_complete(route)
	# Exhaustive recursion checks every offered alternative, not just two preferred paths.
	for route_seed: int in range(12):
		var route: RefCounted = ROUTE_SCRIPT.new() as RefCounted
		route.call("start", route_seed)
		_explore(route)
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROUTE_SCRIPT.REGISTRY_PATH))
	var expected_ids: Array[String] = []
	for entry: Dictionary in registry["rooms"]:
		if not bool(entry.get("route_pool", true)):
			continue
		if str(entry["tier"]) == "event" and (int(entry.get("introduced_version", 3)) > ROUTE_SCRIPT.SNAPSHOT_VERSION or int(entry.get("retired_version", 999)) <= ROUTE_SCRIPT.SNAPSHOT_VERSION):
			continue
		expected_ids.append(str(entry["id"]))
	var reached_ids: Array = _seen_rooms.keys()
	expected_ids.sort()
	reached_ids.sort()
	_check(reached_ids == expected_ids, "all currently active descriptor IDs reached")
	_check(_hard_counts.has(2) and _hard_counts.has(3), "both hard-room counts exercised")
	_check(_early_rewards.has(0) and _early_rewards.has(1), "early reward present and absent exercised")
	_test_detached_data()
	_test_global_rng()
	print("CHAPTER4_ROUTE_PASS: checks=%d failures=%d completed_paths=%d seeds=256 exhaustive_seeds=12 rooms=%d" % [_checks, _failures, _completed_paths, _seen_rooms.size()])
	quit(0 if _failures == 0 else 1)

## Eligible hidden rooms share the seventh slot with extreme rooms and retain the final tail.
func _test_hidden_seventh_slot() -> void:
	var found: bool = false
	for route_seed: int in range(256):
		var route: Chapter4Route = Chapter4Route.new()
		route.start(route_seed)
		while route.depth < 5:
			route.record_completion(str(route.current_room()["id"]), "occupation")
			route.choose(str(route.choices()[0]["id"]))
		route.record_completion(str(route.current_room()["id"]), "occupation")
		var options: Array[Dictionary] = route.choices()
		var offers_hidden: bool = false
		var offers_extreme: bool = false
		for choice: Dictionary in options:
			offers_hidden = offers_hidden or str(choice["tier"]) == "hidden"
			offers_extreme = offers_extreme or str(choice["tier"]) == "extreme"
		if not offers_hidden:
			continue
		found = true
		_check(offers_extreme, "eligible hidden and extreme offered as parallel seventh room")
		_check(route.choose("hidden") and route.depth == 6, "hidden occupies seventh slot without extra route depth")
		_check(route.choose(str(route.choices()[0]["id"])) and route.depth == 7 and str(route.current_room()["tier"]) == "reward", "hidden followed by eighth reward")
		_check(route.choose(str(route.choices()[0]["id"])) and route.depth == 8 and str(route.current_room()["tier"]) == "boss", "reward followed by ninth Boss")
		break
	_check(found, "eligible hidden parallel branch reached")

## Enumerate the full binary route tree and restore the parent after each branch.
func _explore(route: RefCounted) -> void:
	route.call("record_completion", str(route.call("current_room")["id"]), "occupation")
	_check_room(route)
	var options: Array[Dictionary] = route.call("choices")
	if options.is_empty():
		_check_complete(route)
		return
	var snapshot: Dictionary = route.call("capture")
	for option: Dictionary in options:
		_check(bool(route.call("choose", str(option["id"]))), "exhaustive branch accepted")
		_explore(route)
		_check(bool(route.call("restore", snapshot)), "parent branch restored")
		_check(route.call("choices") == options, "parent options unchanged")

## Check restrictions at each real room and reject unavailable IDs without mutation.
func _check_room(route: RefCounted) -> void:
	var room: Dictionary = route.call("current_room")
	var room_depth: int = int(route.get("depth"))
	var visits: Array[String] = route.get("visited")
	var tier: String = str(room.get("tier", ""))
	_seen_rooms[str(room.get("id", ""))] = true
	_check(visits.size() == room_depth + 1, "depth agrees with visited")
	_check(str(room.get("id", "")) == visits.back(), "visited includes current room")
	_check(ResourceLoader.exists(str(room.get("scene_path", ""))), "descriptor resolves to a saved scene")
	if room_depth < 2:
		_check(tier in ["normal", "reward", "shop", "event"], "first two rooms cannot be hard or special")
	if room_depth < 6:
		_check(tier in ["normal", "hard", "reward", "shop", "event"], "early rooms cannot be extreme hidden or boss")
	elif room_depth == 6:
		_check(tier in ["extreme", "hidden"], "seventh room extreme or hidden")
	elif room_depth == 7:
		_check(tier == "reward", "eighth room reward")
	else:
		_check(tier == "boss", "ninth room boss")
	var options: Array[Dictionary] = route.call("choices")
	var expected_options: int = 0 if room_depth == 8 else (1 if room_depth == 7 or (room_depth == 6 and str(room["id"]) == "hidden") or (room_depth == 5 and route.get("occupation_clears").size() < 2) else 2)
	if not options.is_empty() and str(options[0]["tier"]) == "shop":
		expected_options = 1
	_check(options.size() == expected_options, "two choices whenever enough unused maps remain")
	for option: Dictionary in options:
		_check(not visits.has(str(option["id"])) or str(option["tier"]) == "shop", "option map is unused")
	var before: Dictionary = route.call("capture")
	_check(not bool(route.call("choose", "missing_room")), "unknown choice rejected")
	_check(not bool(route.call("choose", str(room["id"]))), "current room rejected")
	_check(route.call("capture") == before and route.call("choices") == options, "invalid choice is atomic")

## Check both in-memory and serialized retry snapshots preserve all offered choices.
func _check_snapshot(route: RefCounted) -> void:
	var snapshot: Dictionary = route.call("capture")
	var recovered: RefCounted = ROUTE_SCRIPT.new() as RefCounted
	_check(bool(recovered.call("restore", snapshot)), "in-memory snapshot accepted")
	_check(recovered.call("capture") == snapshot, "in-memory snapshot exact")
	_check(recovered.call("current_room") == route.call("current_room"), "snapshot current room stable")
	_check(recovered.call("choices") == route.call("choices"), "retry never rerolls")
	var decoded: Variant = JSON.parse_string(JSON.stringify(snapshot))
	_check(bool(recovered.call("restore", decoded as Dictionary)), "JSON snapshot accepted")
	_check(recovered.call("choices") == route.call("choices"), "JSON branch options stable")

## Inspect actual visited descriptors after the full route, then validate terminal restore.
func _check_complete(route: RefCounted) -> void:
	var visits: Array[String] = route.get("visited")
	var hard_count: int = 0
	var shop_count: int = 0
	var early_reward_count: int = 0
	var variants: Dictionary = {}
	var route_copy: RefCounted = ROUTE_SCRIPT.new() as RefCounted
	route_copy.call("start", int(route.get("seed_value")))
	for index: int in range(visits.size()):
		if index > 0:
			_check(bool(route_copy.call("choose", visits[index])), "completed history replays")
		var room: Dictionary = route_copy.call("current_room")
		if route.get("occupation_clears").has(str(room["id"])):
			route_copy.call("record_completion", str(room["id"]), "occupation")
		var tier: String = str(room["tier"])
		if index < 6:
			hard_count += 1 if tier == "hard" else 0
			early_reward_count += 1 if tier == "reward" else 0
			shop_count += 1 if tier == "shop" else 0
		if tier == "shop":
			_check(index in range(1,6) and str(room["id"]) == "shop_floor4", "only floor4 shop replaces one early battle")
		_check(not variants.has(room["scene_path"]) or tier == "shop", "no repeated saved scene path")
		variants[room["scene_path"]] = true
	_check(visits.size() == 9, "exactly nine visited rooms")
	_check(shop_count in [1, 2], "one shop, optionally a second non-adjacent shop, replaces combat")
	_check(hard_count in [1, 2, 3], "early event may replace one of two or three hard rooms")
	_check(early_reward_count <= 1, "at most one early reward")
	_hard_counts[hard_count] = true
	_early_rewards[early_reward_count] = true
	var snapshot: Dictionary = route.call("capture")
	_check((route.call("choices") as Array).is_empty(), "finished route has no next option")
	_check(not bool(route.call("choose", "boss")), "cannot advance past boss")
	_check(route.call("capture") == snapshot, "terminal choose keeps state")
	_check(bool(route_copy.call("restore", snapshot)), "terminal snapshot restores")
	_check((route_copy.call("choices") as Array).is_empty(), "restored terminal state remains finished")
	_completed_paths += 1

## Verify 18 runtime descriptors and the declared blue/red gate budgets.
func _test_registry() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter4_rooms.json"))
	var entries: Array = data["rooms"]
	var counts: Dictionary = {}
	var ids: Dictionary = {}
	var variants: Dictionary = {}
	_check(not entries.is_empty(), "registry contains authored rooms")
	for entry: Dictionary in entries:
		var tier: String = str(entry["tier"])
		var blue: int = int(entry["blue_gates"])
		var red: int = int(entry["red_gates"])
		counts[tier] = int(counts.get(tier, 0)) + 1
		_check(not ids.has(entry["id"]), "registry IDs unique")
		_check(not variants.has(entry["scene_path"]), "registry saved scene paths unique")
		ids[entry["id"]] = true
		variants[entry["scene_path"]] = true
		_check(entry.has("title") and entry.has("scene_path") and entry.has("encounter_path"), "descriptor fields")
		_check(ResourceLoader.exists(str(entry["scene_path"])) and (tier == "shop" or ResourceLoader.exists(str(entry["encounter_path"]))), "saved scene and encounter exist")
		_check(not bool(entry["prototype"]), "all registry rooms have implemented gameplay")
		if tier == "normal":
			_check(blue == 4 and red in [1, 2], "normal gate budget")
		elif tier == "hard":
			_check(blue in [4, 5, 6] and red in [1, 2], "hard gate budget")
		elif tier == "extreme":
			_check((blue == 6 and red == 2) if entry["id"] == "extreme_1" else (blue == 4 and red == 1), "extreme gate budget")
		elif tier == "boss":
			_check(blue == 6 and red == 1, "authored Boss layout gate budget")
		else:
			_check(blue == 0 and red == 0, "non-door room budget")
	for required: String in ["normal", "hard", "extreme", "hidden", "boss", "reward", "shop", "event"]:
		_check(int(counts.get(required, 0)) > 0, "required route tier present: " + required)

## Reject malformed saves atomically and support an unstarted snapshot.
func _test_idle_and_invalid_saves() -> void:
	var route: RefCounted = ROUTE_SCRIPT.new() as RefCounted
	_check((route.call("current_room") as Dictionary).is_empty(), "new route no current room")
	_check((route.call("choices") as Array).is_empty(), "new route no choices")
	var idle: Dictionary = route.call("capture")
	route.call("start", -773)
	_check(bool(route.call("restore", idle)), "idle snapshot accepted")
	_check(route.call("capture") == idle, "idle snapshot exact")
	route.call("start", -773)
	var baseline: Dictionary = route.call("capture")
	var bad_saves: Array[Dictionary] = [{}, {"version": 999}, {"version": {}}, {"version": 1.5}]
	for key: String in ["depth", "seed_value", "visited"]:
		var missing: Dictionary = baseline.duplicate(true)
		missing.erase(key)
		bad_saves.append(missing)
	var wrong_room: Dictionary = baseline.duplicate(true)
	wrong_room["visited"] = ["boss"]
	bad_saves.append(wrong_room)
	var mismatch: Dictionary = baseline.duplicate(true)
	mismatch["depth"] = 4
	bad_saves.append(mismatch)
	var fractional: Dictionary = baseline.duplicate(true)
	fractional["depth"] = 0.5
	bad_saves.append(fractional)
	var bad_id: Dictionary = baseline.duplicate(true)
	bad_id["visited"] = [17]
	bad_saves.append(bad_id)
	for bad: Dictionary in bad_saves:
		_check(not bool(route.call("restore", bad)), "malformed snapshot rejected")
		_check(route.call("capture") == baseline, "failed restore atomic")

## Consumers may modify returned dictionaries and snapshots without changing the route.
func _test_detached_data() -> void:
	var route: RefCounted = ROUTE_SCRIPT.new() as RefCounted
	route.call("start", 77)
	var baseline: Dictionary = route.call("capture")
	var original: Dictionary = route.call("current_room")
	var room: Dictionary = route.call("current_room")
	room["title"] = "edited"
	var options: Array[Dictionary] = route.call("choices")
	var original_options: Array[Dictionary] = route.call("choices")
	options[0]["id"] = "edited"
	var snapshot: Dictionary = route.call("capture")
	(snapshot["visited"] as Array).clear()
	_check(route.call("current_room") == original, "current descriptor detached")
	_check(route.call("choices") == original_options, "options detached")
	_check(route.call("capture") == baseline, "snapshot history detached")
	route.call("start", 77)
	_check(route.call("capture") == baseline, "same seed restart exact")

## Route construction must not consume randomness used by combat or rewards.
func _test_global_rng() -> void:
	seed(991)
	var expected: int = randi()
	seed(991)
	var route: RefCounted = ROUTE_SCRIPT.new() as RefCounted
	route.call("start", 111)
	_check(randi() == expected, "global RNG untouched")
