## ===== Fourth-chapter F1 skips and independent hidden-tail regression =====
extends "res://_tools/tests/support/test_harness.gd"
## Initialize after autoloads.
func _initialize() -> void:
	_run.call_deferred()
## Count independently observable behavior.
## Real frozen rooms expose the same controller as F1 without player combat noise.
func _fixture(id: String) -> Node2D:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_%s.tscn" % id) as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await process_frame
	return room
## Verify every skip advances one wave, preserves support, and finishes only at the end.
## expected < 0 读取该图遭遇资源的实际波数（删波后不在测试里写死）。
func _skip(id: String, expected: int) -> void:
	var room: Node2D = await _fixture(id)
	var battle: Node = room.get_node("WaveSpawner")
	if expected < 0:
		expected = (room.get("encounter").get("waves") as Array).size()
	## Boss房开场对白在冻结房里播不完，移除后直接进第一波。
	var finale: Node = room.get_node_or_null("Chapter4Finale")
	if finale != null:
		room.remove_child(finale)
		finale.free()
		battle.set("_intro_requested", false)
	battle.call("_start_next_wave")
	var support: Node = battle.call("_spawn_unit", "support_placeholder", "support", Vector2(100,100))
	var hostile: Node = battle.call("_spawn_unit", "weak_squad_rhodes3", "enemy", Vector2(160,100))
	_check(hostile.alive_members().size() == 3, "real three-member enemy fixture")
	for wave: int in range(expected):
		battle.call("force_complete_current_wave")
		_check(not is_instance_valid(hostile) or hostile.is_queued_for_deletion() or not battle.get("units").has(hostile), id + " original hostile unregistered")
		for unit: Node in battle.get("units"):
			if unit.get("team") == "enemy" and not unit.call("alive_members").is_empty():
				var escort: Node = unit.call("escort_boss")
				_check(id == "boss" and wave == 2 and escort != null and str(escort.get("boss_role")) == "hoshiguma", "only newly entered fourth-wave Hoshi escorts may remain after skip")
		_check(int(battle.get_current_wave_index()) == wave + 1, id + " increments exactly once")
		_check(bool(battle.completed) == (wave == expected-1), id + " only final skip completes")
		_check(bool(room.room_cleared) == (wave == expected-1), id + " exits stay closed before final wave")
		if wave < expected-1:
			_check(not support.is_queued_for_deletion() and battle.units.has(support), id + " retains support")
		if id == "boss":
			_check(bool(battle.call("_role_alive", "chen")) == (wave < 2 or wave == 5), "Chen survives waves one/two and reenters at seven")
			_check(bool(battle.call("_role_alive", "hoshiguma")) == (wave >= 2 and wave < 6), "Hoshi enters four and final seven")
		await process_frame
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	room.queue_free()
	await process_frame
## Confirm real standalone exits rather than a route-only lookup.
func _tail() -> void:
	for id: String in ["hidden", "reward_3"]:
		var room: Node2D = await _fixture(id)
		var wanted: String = "reward_3" if id == "hidden" else "boss"
		_check(bool(room.standalone_preview), "standalone dev room")
		_check(str(room.exits[0].get("option_id")) == wanted, id + " actual exit target")
		_check(str(room.exits[0].get("next_level_path")).ends_with("chapter4_%s.tscn" % wanted), id + " actual scene target")
		room.queue_free()
		await process_frame
## Actually traverse the dev hidden tail, checking no formal unlock record is manufactured.
func _traverse_tail() -> void:
	var room: Node2D = await _fixture("hidden")
	room.get_node("WaveSpawner").call("force_complete_current_wave")
	var squad: Node = room.get_node("MainlineSquad")
	squad.set("cinematic", false)
	var body: Node = squad.get("members")[int(squad.get("controlled_index"))]
	## 冻结房里结算演出走不完，直接收起搜刮再走出口。
	room.get("loot_ui").call("close_loot")
	room.get("loot_ui").set("presentation_busy", false)
	_check(bool(room.call("take_exit", "reward_3", body)), "dev hidden exit accepts controlled player")
	for frame: int in range(6):
		await process_frame
	room = current_scene as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	_check(str(room.get("room_id")) == "reward_3", "real hidden transition reaches terminal supplies")
	room.get("loot_ui").call("close_loot")
	room.get("loot_ui").set("presentation_busy", false)
	squad = room.get_node("MainlineSquad")
	squad.set("cinematic", false)
	body = squad.get("members")[int(squad.get("controlled_index"))]
	_check(bool(room.call("take_exit", "boss", body)), "dev terminal supplies exit accepts controlled player")
	for frame: int in range(6):
		await process_frame
	room = current_scene as Node2D
	_check(str(room.get("room_id")) == "boss", "real terminal supplies transition reaches Boss")
	_check(root.get_node("GameState").get("chapter4_route_state").is_empty(), "dev traversal does not fake route unlock")
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	room.queue_free()
	await process_frame

## Fixed-tail routes retain valid snapshots and never offer terminal supplies early.
func _route() -> void:
	var found: bool = false
	for seed_value: int in range(64):
		var route: Chapter4Route = Chapter4Route.new()
		route.start(seed_value)
		while route.depth < 5:
			route.record_completion(str(route.current_room()["id"]), "occupation")
			_check(not route.choices().any(func(item: Dictionary) -> bool: return item["id"] == "reward_3"), "terminal supplies reserved")
			route.choose(str(route.choices()[0]["id"]))
		route.record_completion(str(route.current_room()["id"]), "occupation")
		if not route.choose("hidden"):
			continue
		found = true
		_check(route.choices().size() == 1 and route.choices()[0]["id"] == "reward_3", "hidden fixed eighth reward")
		var restored: Chapter4Route = Chapter4Route.new()
		_check(restored.restore(route.capture()) and restored.choices() == route.choices(), "retry preserves hidden fixed tail")
		_check(route.choose("reward_3") and route.choose("boss") and route.depth == 8, "hidden reward Boss remains nine rooms")
		break
	_check(found, "hidden seed exercised")
## Run both ordinary and seven-wave controllers plus real standalone exit nodes.
func _run() -> void:
	await _skip("normal_1", -1)
	await _skip("boss", 7)
	await _tail()
	await _traverse_tail()
	_route()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	print("CHAPTER4_DEV_FLOW_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
