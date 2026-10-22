## ===== Real chapter-three physical route regression =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D
var _cases: Array[Dictionary] = []

## Run bounded physical simulations after autoload setup.
func _initialize() -> void:
	_run.call_deferred()

## Preserve failures and their exact room/unit reproduction.
func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("GROUND_ROUTE_FAIL: " + label)

## Freeze orchestration while retaining authored tiles and actual actor physics.
func _load_room(key: String) -> void:
	_room = (load("res://scene/chapter3/chapter3_%s.tscn" % key) as PackedScene).instantiate() as Node2D
	_room.set_script(null)
	_room.get_node("Player").set_script(load("res://scene/actors/squad_actor.gd"))
	_room.get_node("WaveSpawner").set("enabled", false)
	_room.get_node("WaveSpawner").process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(_room)
	current_scene = _room
	var player: Node2D = _room.get_node("Player") as Node2D
	player.set_physics_process(false)
	player.set("dev_invincible", true)
	for index: int in range(3):
		await physics_frame
	_check((int(player.get("collision_mask")) & 16) != 0, key + " actual ground player includes platform body mask")

## Instantiate the actual authored enemy and run its patrol via move_and_slide.
func _case(role: String, start: Vector2, goal: Vector2, label: String) -> void:
	var unit: Node2D = (load(EnemyPaths.scene_path("enemy_sarkaz_" + role)) as PackedScene).instantiate() as Node2D
	unit.set_meta(&"attack_suppressed", true)
	_room.add_child(unit)
	unit.global_position = start
	var points: Array[Vector2] = [goal]
	unit.call("set_patrol_points", points, 0, false)
	_cases.append({"unit": unit, "label": label, "goal": goal, "previous": start, "direction": Vector2.ZERO, "stopped": 0, "max_stopped": 0, "reversals": 0, "turns": 0, "penetrated": false, "done": false})
	_check((int(unit.get("collision_mask")) & 16) != 0, label + " platform body mask")

## Measure real movement and body overlap instead of inferring success from paths.
func _observe(record: Dictionary) -> void:
	var unit: Node2D = record["unit"] as Node2D
	var movement: Vector2 = unit.global_position - Vector2(record["previous"])
	var goal: Vector2 = record["goal"]
	var reached: bool = unit.global_position.distance_to(goal) <= 2.1 and bool(unit.get("_hold_patrol_position"))
	if reached:
		record["done"] = true
		unit.set_physics_process(false)
	if movement.length() < 0.05 and not reached:
		record["stopped"] = int(record["stopped"]) + 1
		record["max_stopped"] = maxi(int(record["max_stopped"]), int(record["stopped"]))
	else:
		record["stopped"] = 0
	if movement.length() >= 0.05:
		var previous_direction: Vector2 = record["direction"]
		var direction: Vector2 = movement.normalized()
		if not previous_direction.is_zero_approx():
			if previous_direction.dot(direction) < -0.8:
				record["reversals"] = int(record["reversals"]) + 1
			if previous_direction.dot(direction) < 0.5:
				record["turns"] = int(record["turns"]) + 1
		record["direction"] = direction
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = maxf(1.0, float(unit.call("_collision_radius")) - 0.4)
	query.shape = circle
	query.transform = Transform2D(0.0, unit.global_position)
	query.collision_mask = 1 | 16
	query.exclude = [unit.get_rid()]
	if not unit.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
		record["penetrated"] = true
	record["previous"] = unit.global_position

## Exercise six infantry roles at all four true spawns plus platform-side routes.
func _run() -> void:
	await process_frame
	Engine.time_scale = 6.0
	var total_routes: int = 0
	var total_turns: int = 0
	for key: String in ["sandridge", "quarry", "canyon", "wreck", "watchtower", "pass", "camp", "heart"]:
		await _load_room(key)
		_cases.clear()
		var router: RefCounted = (load("res://scene/world/ground_route_grid.gd") as Script).call("for_room", _room) as RefCounted
		var ground: TileMapLayer = _room.get_node("GroundTileMapLayer") as TileMapLayer
		for spawn_index: int in range(1, 5):
			var start: Vector2 = (_room.get_node("SpawnPoint%d" % spawn_index) as Node2D).global_position
			var goal: Vector2 = start
			var longest: float = -1.0
			for marker_index: int in range(1, 9):
				var candidate: Vector2 = (_room.get_node("W%d" % marker_index) as Node2D).global_position
				var path: PackedVector2Array = router.call("find_path", start, candidate)
				var length: float = 0.0
				for index: int in range(1, path.size()):
					length += path[index - 1].distance_to(path[index])
				if not path.is_empty() and length > longest:
					longest = length
					goal = path[path.size() - 1]
			_check(longest > 32.0, "%s spawn%d reachable distant authored checkpoint" % [key, spawn_index])
			for role: String in ["blade", "greatsword", "shieldman", "caster", "archer", "mortar"]:
				_case(role, start, goal, "%s spawn%d %s" % [key, spawn_index, role])
		for platform: Node in get_nodes_in_group(&"tactical_platform"):
			var center: Vector2 = (platform as Node2D).global_position
			var from_cell: Vector2i = router.call("nearest_open", center - Vector2(32, 0))
			var to_cell: Vector2i = router.call("nearest_open", center + Vector2(32, 0))
			var start: Vector2 = ground.to_global(ground.map_to_local(from_cell))
			var goal: Vector2 = ground.to_global(ground.map_to_local(to_cell))
			if start.distance_to(goal) > 16.0:
				_case("blade", start, goal, key + " around " + platform.name)
		var drone: Node2D = (load("res://resources/enemies/drone/enemy_drone_yaoguai.tscn") as PackedScene).instantiate() as Node2D
		_room.add_child(drone)
		drone.set_physics_process(false)
		await physics_frame
		_check(int(drone.get("collision_mask")) == 0 and not bool(drone.call("_uses_chapter3_ground_routes")), key + " drone excludes platform collision and grid routes")
		var frames: int = 0
		for frame_index: int in range(900):
			await physics_frame
			frames = frame_index + 1
			var unfinished: int = 0
			for record: Dictionary in _cases:
				if not bool(record["done"]):
					_observe(record)
					if not bool(record["done"]):
						unfinished += 1
			if unfinished == 0:
				break
		var completed: int = 0
		var max_stopped: int = 0
		var reversals: int = 0
		for record: Dictionary in _cases:
			var unit: Node2D = record["unit"] as Node2D
			var label: String = record["label"]
			_check(bool(record["done"]), label + " completed actual physical patrol; final=" + str(unit.global_position) + " goal=" + str(record["goal"]))
			_check(not bool(record["penetrated"]), label + " body never penetrated wall/platform")
			_check(int(record["max_stopped"]) < 12, label + " no sustained corner stall; longest=" + str(record["max_stopped"]))
			_check(int(record["reversals"]) <= 2, label + " no repeated reversal jitter; reversals=" + str(record["reversals"]))
			completed += 1 if bool(record["done"]) else 0
			max_stopped = maxi(max_stopped, int(record["max_stopped"]))
			reversals += int(record["reversals"])
			total_turns += int(record["turns"])
		total_routes += _cases.size()
		print("GROUND_ROOM: %s complete=%d/%d frames=%d max_stop=%d reversals=%d" % [key, completed, _cases.size(), frames, max_stopped, reversals])
		_room.queue_free()
		await process_frame
	_check(total_turns > 40, "actual bodies traversed many route corners, turns=" + str(total_turns))
	Engine.time_scale = 1.0
	print("CHAPTER3_GROUND_ROUTES_PASS: checks=%d failures=%d physical_routes=%d turns=%d" % [_checks, _failures, total_routes, total_turns])
	quit(0 if _failures == 0 else 1)
