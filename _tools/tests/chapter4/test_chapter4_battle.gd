## ===== Fourth chapter battle, gate and actual map integration regression =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter4/test_chapter4_battle.gd.
extends SceneTree

const ROOM_PATH: String = "res://scene/chapter4/chapter4_room.tscn"
var _state: Node = null ## Autoload accessed after SceneTree bootstrap.
var _checks: int = 0 ## Accumulate assertions without noisy success output.
var _failures: int = 0 ## Any failure produces a nonzero process status.
var _maps: int = 0 ## Count actual combat room instances.
var _door_paths: int = 0 ## Count exact unsnapped navigable door endpoints.
var _completion_events: int = 0 ## Detect duplicate completion signals.
var _geometry: Dictionary = {} ## Composite tiles plus physical platform geometry.
var _first_options: Array[Dictionary] = [] ## Same route seed must survive real room reloads.

## Start after autoloads are available.
func _initialize() -> void:
	_run.call_deferred()

## Record a precise failure while allowing later independent checks to run.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER4_BATTLE_FAIL: " + label)

## Exercise door states, thirteen real maps, actual formations and exit integration.
func _run() -> void:
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true}) ## P4：本回归核对固定基础配兵，关闭房内插曲抽签
	_state = root.get_node("GameState")
	_test_door()
	await _test_maps()
	await _test_placeholders()
	await _test_occupation()
	await _test_repeated_last_gate()
	await _test_clear_guards()
	await _test_waves_and_responses()
	await _test_consumption()
	await _test_marching_walls()
	_check(_maps == 13 and _door_paths >= 70, "all room/map fixtures executed")
	print("CHAPTER4_BATTLE_RESULT: checks=%d failures=%d combat_maps=%d exact_door_paths=%d" % [_checks, _failures, _maps, _door_paths])
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	quit(0 if _failures == 0 else 1)

## Create a real room while freezing inherited processing before any battle tick.
func _new_room(id: String = "normal_1") -> Node2D:
	_state.reset_run()
	var route: Chapter4Route = Chapter4Route.new()
	route.start(731)
	for seed_value: int in range(200):
		route.start(seed_value)
		if str(route.current_room()["id"]) == "normal_1" and route.choices().size() == 2:
			break
	_state.chapter4_route_state = route.capture()
	var room_scene: PackedScene = load("res://scene/chapter4/chapter4_%s.tscn" % id) as PackedScene
	var room: Node2D = room_scene.instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	for index: int in range(4):
		await physics_frame
	var battle: Node = room.get_node("WaveSpawner") as Node
	battle.rules = battle.rules.duplicate(true) as Resource
	battle.rules.max_hostile_units = 0
	battle.rules.max_support_units = 0
	for door: Node2D in room.door_list:
		door.spawn_left = 100000.0
		door.support_left = 100000.0
	return room

## Remove a fixture and allow deferred node deletion to finish before the next room.
func _release(room: Node) -> void:
	if room.get("loot_ui") != null:
		room.get("loot_ui").call("close_loot")
	room.queue_free()
	await process_frame
	await process_frame

## Blue gate duplicates, paused queue/timer, contested resets and red immunity.
func _test_door() -> void:
	var door: Node2D = load("res://scene/chapter4/chapter4_door.gd").new()
	root.add_child(door)
	door.capture_required = 3
	door.recapture_seconds = 4.0
	door.pending_units.assign(["weak_squad_police4", "weak_squad_yaoguai5"])
	door.spawn_left = 7.0
	_check(door.accept_support(101), "first support soldier accepted")
	_check(not door.accept_support(101) and door.support_progress == 1, "duplicate soldier never double counts")
	_check(door.accept_support(102), "second distinct support soldier accepted")
	_check(not door.captured and door.support_progress == 2, "partial entry does not capture")
	_check(door.accept_support(103) and door.captured, "third support soldier captures")
	var queue_before: Array[String] = door.pending_units.duplicate()
	_check(door.pop_due_unit(500.0).is_empty(), "captured gate produces no hostile")
	_check(door.pending_units == queue_before and is_equal_approx(door.spawn_left, 7.0), "occupation retains original queue and timer")
	door.advance_recapture(2.0, true, false)
	_check(is_equal_approx(door.recapture_progress, 2.0), "uncontested hostile starts recapture")
	door.advance_recapture(0.2, true, true)
	_check(door.recapture_progress == 0.0 and door.captured, "friendly contest resets recapture")
	door.advance_recapture(3.0, true, false)
	door.advance_recapture(0.2, false, false)
	_check(door.recapture_progress == 0.0 and door.captured, "hostile absence resets recapture")
	door.advance_recapture(3.9, true, false)
	_check(door.captured, "recapture cannot complete early")
	door.advance_recapture(0.11, true, false)
	_check(not door.captured and door.support_progress == 0, "continuous enemy presence recaptures and resets entry count")
	_check(door.pending_units == queue_before and is_equal_approx(door.spawn_left, 7.0), "recapture retains paused queue")
	_check(door.pop_due_unit(6.0).is_empty() and is_equal_approx(door.spawn_left, 1.0), "recapture resumes original remaining time")
	_check(door.pop_due_unit(1.01) == "weak_squad_police4", "recapture spawns original first pending unit")
	_check(door.pending_units == ["weak_squad_yaoguai5"], "second original pending unit remains")
	_check(door.accept_support(101), "new occupation clears per-cycle duplicate history")
	door.free()
	var red: Node2D = load("res://scene/chapter4/chapter4_door.gd").new()
	red.initial_blue = false
	root.add_child(red)
	_check(not red.accept_support(201), "initial red gate cannot be captured")
	red.advance_recapture(999.0, true, false)
	_check(not red.captured and red.recapture_progress == 0.0, "initial red gate cannot be recaptured")
	_check(red.support_due(999.0), "initial red gate remains support source")
	red.free()

## Inspect every real combat descriptor, tile layout, platforms and exact AStar paths.
func _test_maps() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
	for descriptor: Dictionary in registry["rooms"]:
		if str(descriptor["tier"]) not in ["normal", "hard", "extreme"]:
			continue
		var id: String = str(descriptor["id"])
		var room: Node2D = await _new_room(id)
		var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
		var battle: Node = room.get_node("WaveSpawner") as Node
		var router: RefCounted = load("res://scene/world/ground_route_grid.gd").call("for_room", room) as RefCounted
		var grid: AStarGrid2D = router.get("grid") as AStarGrid2D
		var start: Vector2i = ground.local_to_map(ground.to_local((room.get_node("Player") as Node2D).global_position))
		_check(ground.get_used_rect() == Rect2i(Vector2i.ZERO, room.map_size), id + " saved canvas matches map_size")
		_check(not ground.get_used_cells().is_empty() and ground.get_used_cells().size() <= room.map_size.x * room.map_size.y, id + " authored floor union lies within saved canvas")
		_check(battle.blue_count() == int(descriptor["blue_gates"]), id + " actual blue gate budget")
		_check(not battle.room_waves.is_empty(), id + " explicit schedule exists")
		for wave: Dictionary in battle.room_waves:
			_check(wave["gates"].size() == battle.blue_count(), id + " every blue gate explicitly configured per wave")
			for door: Node in battle.active_blue_doors():
				_check(wave["gates"].has(door.gate_id), id + " plan uses actual door ID")
				for template_id: String in wave["gates"][door.gate_id]:
					_check(Chapter4UnitCatalog.TEMPLATES.has(template_id), id + " explicit formation belongs to catalog")
		_check(room.door_list.size() - battle.blue_count() == int(descriptor["red_gates"]), id + " actual red gate budget")
		_check(not grid.is_point_solid(start), id + " actual player spawn is walkable")
		var platforms: int = 0
		var identity: String = ""
		for y: int in range(room.map_size.y):
			for x: int in range(room.map_size.x):
				var cell: Vector2i = Vector2i(x, y)
				identity += str(ground.get_cell_atlas_coords(cell)) + ("S" if grid.is_point_solid(cell) else ".")
		for child: Node in room.get_children():
			if child is StaticBody2D:
				platforms += 1
				_check((child as StaticBody2D).platform_size == Vector2(32, 32), id + " platform uses actual 32x32 body")
		_check(platforms >= 2 and platforms <= 9, id + " saved combat map has usable authored high ground")
		_check(battle.room_waves == room.encounter.waves, id + " real battle reads this room encounter")
		_check(not _geometry.has(identity), id + " unique actual tile and body-blocked route geometry")
		_geometry[identity] = id
		for door: Node2D in room.door_list:
			var finish: Vector2i = ground.local_to_map(ground.to_local(door.global_position))
			_check(grid.is_in_boundsv(finish) and not grid.is_point_solid(finish), id + " " + door.gate_id + " exact door cell walkable")
			var cells: Array[Vector2i] = grid.get_id_path(start, finish)
			_check(not cells.is_empty() and cells[0] == start and cells.back() == finish, id + " " + door.gate_id + " true path reaches exact door without fallback")
			for index: int in range(cells.size()):
				_check(not grid.is_point_solid(cells[index]), id + " path never crosses blocked tile or high ground")
				if index > 0:
					var difference: Vector2i = cells[index] - cells[index - 1]
					_check(absi(difference.x) + absi(difference.y) == 1, id + " path moves through adjacent cells")
			_door_paths += 1
		await _test_exits(room, router)
		_maps += 1
		await _release(room)
	_check(_maps == 13 and _geometry.size() == 13, "all thirteen combat map identities inspected")

## Both exits are physical, bind fixed choices and reject noncontrolled entrants.
func _test_exits(room: Node2D, router: RefCounted) -> void:
	var options: Array[Dictionary] = room.route.choices()
	if room.standalone_preview:
		options = [{"id":"return_route"}]
	if not room.standalone_preview and _first_options.is_empty():
		_first_options = options.duplicate(true)
	_check(room.standalone_preview or options == _first_options, "actual same-seed room reload preserves choices")
	_check(room.exits.size() == 2 and options.size() == (1 if room.standalone_preview else 2), "actual room provides two branch exits")
	if room.standalone_preview:
		_check(str(room.exits[1].get("option_id")).is_empty() and not bool(room.exits[1].get("gate_active")), "standalone saved scene exposes only the return-route exit")
	var party: Node = room.get_node("MainlineSquad")
	_check(party.members.size() == 3, "actual three-member party installed")
	var main: Node = party.members[party.controlled_index]
	var ai_body: Node = party.members[(party.controlled_index + 1) % party.members.size()]
	var baseline: Dictionary = room.route.capture()
	var saved_baseline: Dictionary = _state.chapter4_route_state.duplicate(true)
	_check(not room.take_exit(str(options[0]["id"]), main), "closed room rejects controlled actor")
	room._on_room_completed("test")
	await process_frame
	await physics_frame
	for index: int in range(options.size()):
		var gate: Area2D = room.exits[index] as Area2D
		_check(str(gate.get("option_id")) == str(options[index]["id"]), "physical exit bound to corresponding fixed ID")
		_check(gate.get("_collision_shape") is CollisionShape2D and not bool(gate.get("_collision_shape").get("disabled")) and bool(gate.get("gate_active")), "branch exit has real activated collision")
		var path: PackedVector2Array = router.call("find_path", (main as Node2D).global_position, gate.global_position)
		_check(not path.is_empty() and path[path.size() - 1].distance_to(gate.global_position) < 0.1, "actual exit reached by exact route")
		gate.call("_try_transition", ai_body)
	_check(not room.take_exit(str(options[0]["id"]), ai_body), "AI controlled party member cannot submit exit")
	_check(not room.take_exit(str(options[0]["id"]), null), "null body cannot submit exit")
	var stranger: Node2D = Node2D.new()
	root.add_child(stranger)
	_check(not room.take_exit(str(options[0]["id"]), stranger), "nongroup actor cannot submit exit")
	stranger.free()
	main.set("is_downed", true)
	_check(not room.take_exit(str(options[0]["id"]), main), "downed controlled actor cannot submit exit")
	main.set("is_downed", false)
	_check(party.can_exit(main) and not party.can_exit(ai_body), "only live main controlled party member eligible")
	_check(not room.take_exit("invalid_option", main), "invalid branch ID cannot submit exit")
	_check(room.route.capture() == baseline and not room.transition_started, "rejected exit leaves actual route and transition lock intact")
	_check(_state.chapter4_route_state == saved_baseline, "rejected exit never saves a different route")

## Capture a real blue door through the actual distinct-soldier counting API.
func _capture(door: Node2D, base_id: int) -> void:
	for index: int in range(door.capture_required):
		_check(door.accept_support(base_id + index), "distinct support accepted by actual battle door")

## All occupation cancels unsent batches but preserves every living hostile.
func _test_occupation() -> void:
	var room: Node2D = await _new_room()
	var battle: Node = room.get_node("WaveSpawner")
	_completion_events = 0
	battle.room_completed.connect(_count_completion)
	var blue: Array = battle.active_blue_doors()
	var enemy: Node2D = battle._spawn_unit("weak_squad_police4", "enemy", (room.get_node("Player") as Node2D).global_position)
	_capture(blue[0], 1000)
	_check(battle.counterattacks.size() == 2, "one lost gate schedules weak then strong separate batches")
	_check(battle.counterattacks[0]["templates"] == ["weak_squad_police4"], "first response explicitly weak")
	_check(battle.counterattacks[1]["templates"] == ["strong_squad_rhodes5"], "second response explicitly strong")
	_capture(blue[1], 2000)
	_check(battle.counterattacks[2]["templates"] == ["weak_phalanx_melee6", "weak_phalanx_ranged6"], "two lost gates queue two weak phalanxes together")
	_capture(blue[2], 3000)
	_check(battle.counterattacks.back()["templates"] == ["strong_group_heli1_yaoguai10"], "last gate overrides three-tier response with one strong group")
	_capture(blue[3], 4000)
	_check(not battle.completed and not enemy.alive_members().is_empty(), "all occupied preserves living enemies and waits for clearance")
	_check(battle.counterattacks.is_empty(), "all occupied cancels every unsent reinforcement")
	for door: Node in blue:
		_check(door.pending_units.is_empty(), "all occupied cancels every unsent planned unit")
	battle.step(999.0)
	_check(not battle.completed and _completion_events == 0, "living enemy blocks occupation victory indefinitely")
	_kill_hostiles(battle)
	battle.step(0.0)
	_check(battle.completed and battle.completion_reason == "occupation" and _completion_events == 1, "occupation wins after clearance exactly once")
	battle.step(999.0)
	_check(_completion_events == 1, "terminal completion never repeats")
	await _release(room)

## Repeated recaptures cannot generate unlimited ordinary or last-gate responses.
func _test_repeated_last_gate() -> void:
	var room: Node2D = await _new_room("hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var blue: Array = battle.active_blue_doors()
	for index: int in range(3):
		_capture(blue[index], 9000 + index * 10)
	_check(battle.counterattacks.back()["templates"] == ["strong_phalanx_mixed8", "weak_squad_rhodes3", "weak_squad_yaoguai5"], "three lost gates queue strong phalanx and two weak squads together")
	var count_before: int = battle.counterattacks.size()
	for cycle: int in range(8):
		blue[2].advance_recapture(5.0, true, false)
		_capture(blue[2], 10000 + cycle * 10)
	_check(battle.counterattacks.size() == count_before, "same lost-gate tier never adds another response")
	_capture(blue[3], 11000)
	_check(battle.counterattacks.size() == count_before, "more than three lost gates reuses finite tier three")
	_capture(blue[4], 12000)
	_check(battle.counterattacks.size() == count_before + 1, "last gate gets one extra strong group")
	blue[4].advance_recapture(5.0, true, false)
	_capture(blue[4], 13000)
	_check(battle.counterattacks.size() == count_before + 1, "last-gate response is finite across repeated captures")
	await _release(room)

## Victory signals are counted independently of UI state.
func _count_completion(_reason: String) -> void:
	_completion_events += 1

## Mark actors dead without changing gate state or creating test drops.
func _kill_hostiles(battle: Node) -> void:
	for unit: Node in battle.units:
		if is_instance_valid(unit) and unit.team == "enemy":
			for member: Node in unit.alive_members():
				member.is_dead = true

## Captured pending data stays until wave end; recapture cannot refill this wave.
func _test_clear_guards() -> void:
	var room: Node2D = await _new_room()
	var battle: Node = room.get_node("WaveSpawner")
	var blue: Array = battle.active_blue_doors()
	battle._start_next_wave()
	_capture(blue[0], 5000)
	_check(not blue[0].pending_units.is_empty(), "capture freezes current wave data")
	blue[0].advance_recapture(5.0, true, false)
	_check(blue[0].pending_units.is_empty(), "recapture discards current-wave backlog")
	battle.counterattacks.clear()
	battle.rules.max_hostile_units = 10
	battle.step(1.01)
	_check(battle._team_count("enemy") == _planned_count(battle, 0, str(blue[0].gate_id)), "recaptured gate never catches up this wave")
	_kill_hostiles(battle)
	battle.step(0.0)
	var next_gate_plan: Dictionary = battle.room_waves[1]["gates"]
	_check(blue[0].pending_units == next_gate_plan.get(blue[0].gate_id, []), "recaptured gate resumes exactly its authored next wave, including empty schedules")
	_check(not battle.completed, "further configured waves block victory")
	await _release(room)

## Exercise finite normal schedule, mutually exclusive reinforcements and short gap.
func _test_waves_and_responses() -> void:
	var room: Node2D = await _new_room()
	var battle: Node = room.get_node("WaveSpawner")
	battle._start_next_wave()
	battle.rules.max_hostile_units = 10
	battle.step(1.01)
	_check(battle._team_count("enemy") == _planned_count(battle, 0), "first explicit wave deploys four configured gate formations")
	var door: Node2D = battle.active_blue_doors()[0]
	_capture(door, 15000)
	battle.step(999.0)
	_check(battle._team_count("enemy") == _planned_count(battle, 0) and battle.counterattacks.size() == 2, "no reinforcement while planned hostiles live")
	_kill_hostiles(battle)
	battle.step(0.0)
	battle.step(0.99)
	_check(battle._team_count("enemy") == 0, "new batch waits approximately one second after clearance")
	battle.step(0.02)
	_check(battle._team_count("enemy") == 1 and battle.counterattacks.size() == 1, "weak first response deploys alone after one second")
	battle.step(999.0)
	_check(battle._team_count("enemy") == 1 and battle.counterattacks.size() == 1, "strong response never overlaps its weak predecessor")
	_kill_hostiles(battle)
	battle.step(0.0)
	battle.step(1.01)
	_check(battle._team_count("enemy") == 1 and battle.counterattacks.is_empty(), "strong response deploys only after weak batch clearance")
	await _release(room)
	room = await _new_room()
	battle = room.get_node("WaveSpawner")
	battle._start_next_wave()
	battle.rules.max_hostile_units = 10
	var wave_count: int = battle.room_waves.size()
	for wave: int in range(wave_count):
		battle.step(1.01)
		_check(battle._team_count("enemy") == _planned_count(battle, wave) and not battle.completed, "unoccupied room spawns each of its explicit waves")
		_kill_hostiles(battle)
		battle.step(0.0)
	battle.step(0.0)
	_check(battle.completed and battle.completion_reason == "clear", "no occupation: all configured waves cleared wins")
	await _release(room)
	for recaptured_index: int in range(2):
		room = await _new_room()
		battle = room.get_node("WaveSpawner")
		battle._start_next_wave()
		var gates: Array = battle.active_blue_doors()
		var enemy: Node2D = battle._spawn_unit("weak_squad_police4", "enemy", (room.get_node("Player") as Node2D).global_position)
		for index: int in range(gates.size()):
			_capture(gates[index], 17000 + index * 10)
		var recaptured_gate: Node2D = gates[recaptured_index] as Node2D
		recaptured_gate.advance_recapture(5.0, true, false)
		_check(not battle.completed and enemy.alive_members().size() > 0, "recapture before clearance cancels all-occupied finish")
		_kill_hostiles(battle)
		battle.rules.max_hostile_units = 10
		battle.step(0.0)
		battle.step(1.01)
		var next_gate_plan: Dictionary = battle.room_waves[1]["gates"]
		var expected_units: int = (next_gate_plan.get(recaptured_gate.gate_id, []) as Array).size()
		_check(battle._current_wave_index == 1 and battle._team_count("enemy") == expected_units, "recapture restores authored next-wave count for " + str(recaptured_gate.gate_id))
		_check((recaptured_index == 0 and expected_units == 0) or (recaptured_index == 1 and expected_units > 0), "fixtures cover both empty and occupied next-wave gate schedules")
		if expected_units == 0:
			battle.step(0.0)
			battle.step(1.01)
			var later_gate_plan: Dictionary = battle.room_waves[2]["gates"]
			var later_units: int = (later_gate_plan.get(recaptured_gate.gate_id, []) as Array).size()
			_check(later_units > 0 and battle._current_wave_index == 2 and battle._team_count("enemy") == later_units, "empty authored wave advances to later real deployment without stalling")
		await _release(room)

## Real support members entering a gate disappear without kill or dropped pickups.
func _test_consumption() -> void:
	var room: Node2D = await _new_room()
	var battle: Node = room.get_node("WaveSpawner") as Node
	var door: Node2D = battle.active_blue_doors()[0]
	door.support_progress = door.capture_required - 3
	var pickups_before: int = get_nodes_in_group(&"pickup").size()
	var support: Node2D = battle._spawn_unit("support_placeholder", "support", door.global_position)
	_check(support.alive_members().size() == 3, "actual support formation contains three soldiers")
	for member: Node2D in support.alive_members():
		member.global_position = door.global_position
	battle._process_contacts(0.0)
	_check(door.captured and door.support_progress == door.capture_required, "actual contact consumes final three support soldiers and captures gate")
	_check(support.alive_members().is_empty() and support.members.is_empty(), "gate consumption removes all actual support members")
	await process_frame
	_check(get_nodes_in_group(&"pickup").size() == pickups_before, "consumed support leaves no dropped pickups")
	await _release(room)

## 验证真实复杂地图的拐弯行军，避免只在空地验证阵型。
func _test_marching_walls() -> void:
	var room: Node2D = await _new_room("hard_3")
	var battle: Node = room.get_node("WaveSpawner")
	var moving: Array[Node2D] = []
	var starts: Array[Vector2] = []
	for template_id: String in ["strong_phalanx_melee9", "weak_group_rhodes11", "strong_phalanx_drone16"]:
		var unit: Node2D = battle.call("_spawn_unit", template_id, "enemy", room.door_list[0].global_position + room.door_list[0].spawn_offset) as Node2D
		unit.process_mode = Node.PROCESS_MODE_ALWAYS
		unit.set("goal_position", (room.get_node("Checkpoints/south_ring") as Node2D).global_position)
		for actor: Node2D in unit.call("alive_members"):
			var data: Resource = (actor.get("actor_data") as Resource).duplicate(true)
			data.set("attacks_enabled", false)
			data.set("acquisition_range", 0.0)
			actor.set("actor_data", data)
		moving.append(unit)
		starts.append(unit.call("center"))
	for frame: int in range(420):
		await physics_frame
	for index: int in range(moving.size()):
		var unit: Node2D = moving[index]
		var center: Vector2 = unit.call("center")
		_check(center.distance_to(starts[index]) > 100.0, "large formation advances around real room walls")
		for actor: Node2D in unit.call("alive_members"):
			_check(actor.global_position.distance_to(center) < 115.0, "wall marching keeps bodies in same unit")
			if not bool(actor.get("is_air")):
				_check(not actor.test_move(actor.global_transform, Vector2.ZERO), "ground formation body not embedded in wall")
	await _release(room)

## 三类待设计房间都必须等待用户操作，不能伪装成自动通关。
func _test_placeholders() -> void:
	for id: String in ["reward_1"]:
		var room: Node2D = await _new_room(id)
		room.process_mode = Node.PROCESS_MODE_INHERIT
		for index: int in range(8):
			await process_frame
			await physics_frame
		var battle: Node = room.get_node("WaveSpawner")
		_check(not bool(battle.get("enabled")) and int(battle.get("_current_wave_index")) == -1, id + " never starts automatic battle")
		_check(not bool(battle.get("completed")) and bool(room.get("room_cleared")), id + " supplies unlock exits without fake battle completion")
		var chest: Node2D = room.get_node_or_null("RewardChest") as Node2D
		_check(chest != null and load("res://scene/chapter4/chapter4_rewards.gd").call("items",str(room.get("loot_key"))).is_empty(), id + " supplies wait in a closed central chest")
		if chest != null:
			for attempt: int in range(400):
				for actor: Node in get_nodes_in_group("player"):
					(actor as Node2D).global_position = chest.global_position + Vector2(0,14)
				if bool(chest.call("try_open")):
					break
				await process_frame
			_check(bool(chest.get("is_open")), id + " controlled member opens the chest")
		var loot: Array[Dictionary] = load("res://scene/chapter4/chapter4_rewards.gd").call("items",str(room.get("loot_key")))
		_check(loot.size() == 1 and str(loot[0]["kind"]) == "collectible", id + " supplies generate one collectible")
		if room.get("loot_ui") != null:
			room.get("loot_ui").call("close_loot")
		await _release(room)

## Count literal wave formations, including intentionally idle gates.
func _planned_count(battle: Node, index: int, suppressed: String = "") -> int:
	var total: int = 0
	var gates: Dictionary = battle.room_waves[index]["gates"]
	for key: String in gates:
		if key != suppressed:
			total += gates[key].size()
	return total
