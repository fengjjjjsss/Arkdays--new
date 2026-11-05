## ===== 隐藏房解锁：占领胜利、路线筛选、重试与开发直达 =====
extends "res://_tools/tests/support/test_harness.gd"

## Defer project classes until autoload initialization completes.
func _initialize() -> void:
	_run.call_deferred()

## Record every independent failure.
## Query candidate IDs without depending on their seeded order.
func _has_hidden(route: RefCounted) -> bool:
	for choice: Dictionary in route.call("choices"):
		if str(choice["id"]) == "hidden":
			return true
	return false

## Reach the seventh room with exactly the requested prior occupation wins.
func _seventh(seed_value: int, wins: int) -> RefCounted:
	var route: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
	route.call("start", seed_value)
	for index: int in range(int(route.call("room_count")) - 4):
		var room: Dictionary = route.call("current_room")
		if route.get("occupation_clears").size() < wins:
			route.call("record_completion", str(room["id"]), "occupation")
		else:
			route.call("record_completion", str(room["id"]), "clear")
		var options: Array = route.call("choices")
		route.call("choose", str(options[0]["id"]))
	return route

## Verify locked pools, real late victory, checkpoint rollback and DevMenu bypass.
func _run() -> void:
	var selected: RefCounted = null
	var unlocked_seen: bool = false
	for seed_value: int in range(64):
		for wins: int in range(3):
			var route: RefCounted = _seventh(seed_value, wins)
			## 奖励、商店、事件房不算占领；战斗房不足的种子达不到要求的胜场，按实际胜场判断。
			var actual_wins: int = route.get("occupation_clears").size()
			_check(route.call("choices").size() == (1 if actual_wins < 2 else 2), "locked special has one extreme; unlocked has extreme and hidden")
			if actual_wins >= 2:
				_check(_has_hidden(route), "every eligible seed offers hidden alongside extreme")
			if actual_wins < 2:
				_check(not _has_hidden(route) and not route.call("choose", "hidden"), "zero or one occupation cannot enter hidden")
			else:
				unlocked_seen = unlocked_seen or _has_hidden(route)
			var snapshot: Dictionary = route.call("capture")
			var copy: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
			_check(copy.call("restore", JSON.parse_string(JSON.stringify(snapshot))) and copy.call("choices") == route.call("choices"), "JSON preserves unlock history and seeded exits")
			if wins == 1 and str(route.call("current_room")["tier"]) != "reward":
				copy.call("record_completion", str(copy.call("current_room")["id"]), "occupation")
				if _has_hidden(copy):
					selected = route
	_check(unlocked_seen and selected != null, "eligible hidden appears for some seeds")
	var room_id: String = str(selected.call("current_room")["id"])
	var before: Dictionary = selected.call("capture")
	selected.call("record_completion", room_id, "debug")
	_check(selected.call("capture") == before, "debug skips never count")
	selected.call("record_completion", "missing_room", "occupation")
	_check(selected.call("capture") == before, "noncurrent rooms never count")
	var invalid: Dictionary = before.duplicate(true)
	invalid["occupation_clears"].append(invalid["occupation_clears"][0])
	_check(not selected.call("restore", invalid) and selected.call("capture") == before, "duplicate saved achievements rejected atomically")
	invalid = before.duplicate(true)
	invalid["occupation_clears"] = ["hidden"]
	_check(not selected.call("restore", invalid) and selected.call("capture") == before, "unvisited hidden cannot manufacture eligibility")
	var legacy: Dictionary = before.duplicate(true)
	legacy.erase("occupation_clears")
	var legacy_route: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
	_check(legacy_route.call("restore", legacy) and legacy_route.get("occupation_clears").is_empty() and not _has_hidden(legacy_route), "old ordinary route saves migrate with zero achievements")
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("chapter4_route_state", before)
	var room: Node2D = (load(str(selected.call("current_room")["scene_path"])) as PackedScene).instantiate()
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	for setup_frame: int in range(8):
		await process_frame
		await physics_frame
	_check(gs.get("room_checkpoint").get("chapter4_route", {}) == before, "real UI captures entry progress before victory")
	_check(not bool(room.get("standalone_preview")) and not _has_hidden(room.get("route")), "actual seventh room begins with hidden exits filtered")
	var battle: Node = room.get_node("WaveSpawner")
	var doors: Array = battle.call("active_blue_doors")
	for door_index: int in range(doors.size()):
		var door: Node = doors[door_index]
		var required: int = int(door.get("capture_required"))
		for soldier: int in range(required):
			if door_index == doors.size()-1 and soldier == required-1:
				_check(room.get("route").get("occupation_clears").size() == 1, "partial occupation does not grant a completed-room win")
			door.call("accept_support", 100000 + door_index*100 + soldier)
	battle.call("_schedule_hostile_batch", 99.0)
	_check(battle.get("completion_reason") == "occupation" and room.get("route").get("occupation_clears").size() == 2, "real occupation victory grants the second unique room")
	_check(_has_hidden(room.get("route")), "seventh-room victory can unlock the very next hidden exit")
	var hidden_exits: int = 0
	for gate: Node in room.get("exits"):
		if str(gate.get("option_id")) == "hidden":
			hidden_exits += 1
			_check(gate.get("gate_active") and str(gate.get("next_level_path")) == "res://scene/chapter4/chapter4_hidden.tscn", "real hidden gate updated and activated after qualifying victory")
	_check(hidden_exits == 1 and room.get("exits").size() == 2, "reconfiguration does not duplicate physical exit registrations")
	room.call("_on_room_completed", "occupation")
	_check(room.get("route").get("occupation_clears").size() == 2, "duplicate victory callback cannot double count")
	var recovered: RefCounted = load("res://scene/chapter4/chapter4_route.gd").new()
	_check(recovered.call("restore", gs.get("chapter4_route_state")) and _has_hidden(recovered), "cross-room state persists completed unlock")
	gs.call("restore_room_checkpoint")
	_check(recovered.call("restore", gs.get("chapter4_route_state")) and recovered.get("occupation_clears").size() == 1 and not _has_hidden(recovered), "retry rolls back this room's victory while retaining prior rooms")
	room.queue_free()
	await process_frame
	selected.call("start", 0)
	_check(selected.get("occupation_clears").is_empty(), "new run resets qualification")
	var dev: Node = root.get_node("DevMenu")
	var entry: Dictionary = {}
	for descriptor: Dictionary in dev.get("LEVELS"):
		if str(descriptor["path"]) == "res://scene/chapter4/chapter4_hidden.tscn":
			entry = descriptor
	_check(not entry.is_empty(), "F1 tool offers direct hidden entry")
	dev.call("_goto_level", entry)
	for frame: int in range(6):
		await process_frame
	_check(current_scene.get("room_id") == "hidden" and bool(current_scene.get("standalone_preview")), "actual dev jump bypasses unlock through standalone room")
	_check(gs.get("chapter4_route_state").is_empty(), "dev jump does not fake normal-route achievements")
	current_scene.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.12).timeout
	print("CHAPTER4_HIDDEN_UNLOCK_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
