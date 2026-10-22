## ===== Saved chapter-four scenes: geometry, exact waves, spawn clearance and completion =====
extends "res://_tools/tests/support/test_harness.gd"
var wave_count: int = 0 ## Every currently authored combat wave must deploy.
var actor_count: int = 0 ## Actual instantiated hostile bodies.
var gate_pairs: int = 0 ## Solid cover checked with the physics server.

## Wait for autoload readiness before loading gameplay classes.
func _initialize() -> void:
	_run.call_deferred()

## Record a precise failure without skipping independent maps.
## Effective tile signature: cell -> source, atlas and alternative.
## 子场景实例（Boss地面是 chapter4_boss_ground.tscn 的实例）入树前 tile_map_data 属性可能
## 仍是子场景的旧字节缓存，而实际生效的是父场景覆盖后的内部瓦片表（get_cell_* 已按覆盖读）。
## 直接比字节会误报，所以按 cell 逐个取实际瓦片；真正的运行时重铺仍会被抓到。
func _tile_signature(ground: TileMapLayer) -> Dictionary:
	var signature: Dictionary = {}
	for cell: Vector2i in ground.get_used_cells():
		signature[cell] = [ground.get_cell_source_id(cell), ground.get_cell_atlas_coords(cell),
			ground.get_cell_alternative_tile(cell)]
	return signature

## Validate every registered saved scene and its current encounter.
func _run() -> void:
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true}) ## P4：本回归核对固定基础配兵，关闭房内插曲抽签
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter4_rooms.json"))
	var seen: Dictionary = {}
	for entry: Dictionary in registry["rooms"]:
		var path: String = str(entry["scene_path"])
		_check(not seen.has(path), "unique scene " + path)
		seen[path] = true
		await _fixture(entry)
	_check(not seen.is_empty() and seen.size() == (registry["rooms"] as Array).size(), "every registered scene covered")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	print("CHAPTER4_FIXED_SCENES_RESULT checks=%d failures=%d waves=%d actors=%d gate_pairs=%d" % [checks, failures, wave_count, actor_count, gate_pairs])
	## Flush deferred node and audio teardown before asking the engine to exit.
	current_scene = null
	for audio: Node in root.get_node("AudioManager").find_children("*", "AudioStreamPlayer", true, false):
		(audio as AudioStreamPlayer).stop()
		(audio as AudioStreamPlayer).stream = null
	await process_frame
	await create_timer(0.15).timeout
	quit.call_deferred(0 if failures == 0 else 1)

## Compare saved geometry before entering the tree, then exercise production deployment.
func _fixture(entry: Dictionary) -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load(str(entry["scene_path"])) as PackedScene).instantiate() as Node2D
	var id: String = str(entry["id"])
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var original_tiles: Dictionary = _tile_signature(ground)
	var positions: Dictionary = {}
	for child: Node in room.get_children():
		if child is Node2D:
			positions[str(child.name)] = child.position
	var encounter: Resource = room.get("encounter")
	_check(encounter.resource_path == str(entry["encounter_path"]), id + " external canonical encounter")
	_check(str(room.get("room_title")) == str(entry["title"]) and (str(entry["tier"]) in ["shop", "event"] or str(entry["title"]).begins_with("4-NO.")), id + " fixed title")
	_check(not ground.get_used_cells().is_empty(), id + " tiles saved before runtime")
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	_check(original_tiles == _tile_signature(ground), id + " runtime preserves saved tiles")
	for key: String in positions:
		# 事件房控制器按设计把两个出口移到后侧两角（40/248,168），避开选择物件。
		if str(entry["tier"]) == "event" and key in ["LevelGate","LevelGateRight"]:
			_check(room.get_node(key).position == Vector2(40 if key == "LevelGate" else 248,168), id + " event exit moved to back corner " + key)
			continue
		_check(room.get_node(key).position == positions[key], id + " preserves " + key)
	var battle: Variant = room.get_node("WaveSpawner")
	battle.rules = battle.rules.duplicate(true)
	battle.rules.max_support_units = 0
	var tier: String = str(entry["tier"])
	var room_doors: Array = room.get("door_list") if room.get("door_list") is Array else battle.get("doors")
	_check(battle.blue_count() == int(entry["blue_gates"]), id + " blue gate budget")
	_check(room_doors.size() - battle.blue_count() == int(entry["red_gates"]), id + " red gate budget")
	var waves: Array = encounter.get("waves")
	_check(not waves.is_empty() if tier in ["normal", "hard", "extreme", "boss"] else waves.is_empty(), id + " battle or safe-room wave contract")
	var router: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(room)
	var grid: AStarGrid2D = router.get("grid")
	var player_cell: Vector2i = ground.local_to_map(room.get_node("Player").position)
	var routes: Dictionary = encounter.get("checkpoint_routes")
	## 中央蓝门按设计直达中央（方阵与集团直接进场，见 gameplay.md），
	## 因此只要求它有一条检查点；其余蓝门仍要求“巷道→门口→中央”式多点路线。
	var boss_rules: Resource = battle.get("boss_rules") as Resource
	var central_gate: String = str(boss_rules.get("central_gate_id")) if boss_rules != null else ""
	for door: Node2D in room_doors:
		var door_cell: Vector2i = ground.local_to_map(door.position)
		_check(not grid.is_point_solid(door_cell), id + " open door")
		_check(not grid.get_id_path(player_cell, door_cell).is_empty(), id + " reachable door")
		var staging: Vector2 = door.position + door.get("spawn_offset")
		var staging_cell: Vector2i = ground.local_to_map(staging)
		for dx: int in range(-1, 2):
			for dy: int in range(-1, 2):
				var cell: Vector2i = staging_cell + Vector2i(dx, dy)
				_check(grid.is_in_boundsv(cell) and not grid.is_point_solid(cell), id + " formation staging 3x3")
		if bool(door.get("initial_blue")):
			var minimum: int = 1 if (not central_gate.is_empty() and str(door.name) == central_gate) else 2
			_check(routes.has(str(door.name)) and (routes[str(door.name)] as Array).size() >= minimum, id + " authored checkpoint chain")
			var previous: Vector2i = staging_cell
			for key: String in routes[str(door.name)]:
				var marker: Marker2D = room.get_node("Checkpoints/" + key) as Marker2D
				var next: Vector2i = ground.local_to_map(marker.position)
				_check(not grid.is_point_solid(next) and not grid.get_id_path(previous, next).is_empty(), id + " route segment " + key)
				previous = next
		else:
			for blue: Node2D in battle.active_blue_doors():
				var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(door.global_position, blue.global_position, 1)
				_check(not room.get_world_2d().direct_space_state.intersect_ray(query).is_empty(), id + " " + str(door.name) + " -> " + str(blue.name) + " actual wall cover")
				gate_pairs += 1
	if not waves.is_empty() and tier != "boss":
		battle._start_next_wave()
		for index: int in range(waves.size()):
			battle._schedule_hostile_batch(99.0)
			_check(not battle.completed, id + " no premature completion")
			var actual: int = 0
			for unit: Node in battle.units:
				if str(unit.get("team")) != "enemy":
					continue
				var roster: Array = unit.get("_roster")
				var matched: bool = false
				for gate_id: String in waves[index]["seeds"]:
					var seeds: Array = waves[index]["seeds"][gate_id]
					var slot: int = seeds.find(float(unit.get("_seed_value")))
					if slot >= 0:
						matched = roster == waves[index]["rosters"][gate_id][slot]
				_check(matched, id + " exact roster and seed")
				_check(unit.get("members").size() == roster.size(), id + " every authored member instantiated")
				for actor: Node2D in unit.get("members"):
					actual += 1
					var actor_cell: Vector2i = ground.local_to_map(actor.global_position)
					_check(grid.is_in_boundsv(actor_cell), id + " actor inside canvas")
					if not bool(actor.get("is_air")):
						var shape: CollisionShape2D = actor.get_node("CollisionShape2D") as CollisionShape2D
						var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
						query.shape = shape.shape
						query.transform = shape.global_transform
						query.collision_mask = 1 | 16
						_check(room.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty(), id + " body born clear of walls/platforms")
			_check(actual == int(waves[index]["hostile_count"]) and actual <= int(encounter.get("peak_budget")), id + " exact wave population and budget")
			var before: int = battle.units.size()
			battle._schedule_hostile_batch(99.0)
			_check(battle.units.size() == before, id + " no overlapping waves")
			actor_count += actual
			wave_count += 1
			for unit: Node in battle.units:
				unit.queue_free()
			battle.units.clear()
			await process_frame
			battle._schedule_hostile_batch(99.0)
		battle._schedule_hostile_batch(99.0)
		_check(battle.completed and battle.completion_reason == "clear", id + " all waves clear wins with every gate blue")
	print("FIXED_MAP ", id, " waves=", waves.size(), " peak=", encounter.get("peak_budget"))
	room.queue_free()
	await process_frame
	await physics_frame
