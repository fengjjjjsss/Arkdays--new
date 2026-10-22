## ===== Boss场地：五种区域、绕行路径与八门共享占领 =====
extends "res://_tools/tests/support/test_harness.gd"

## Wait for project autoload readiness.
func _initialize() -> void:
	_run.call_deferred()

## Keep checking independent invariants after a failed assertion.
## Inspect the authored room and exercise the production door state.
func _run() -> void:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load("res://scene/chapter4/chapter4_boss.tscn") as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var battle: Node = room.get_node("WaveSpawner")
	var large: Node2D = room.get_node("Blue5") as Node2D
	_check(room.get("map_size") == Vector2i(72, 50) and ground.get_used_rect() == Rect2i(0, 0, 72, 50), "full large fixed canvas")
	_check(ground.scene_file_path == "res://scene/chapter4/chapter4_boss_ground.tscn", "editable fixed ground subscene")
	_check(room.get("door_list").size() == 7 and battle.call("active_blue_doors").size() == 6, "six blue groups and one red group")
	_check(room.get_node("Red0").get("initial_blue") == false, "bottom red support origin")
	_check(large.position == Vector2(576, 56) and large.get("door_columns") == 8, "centered eight-door north group")
	_check(large.get("capture_required") == 10, "one ordinary group capture counter")
	var leaves: Array[AnimatedSprite2D] = []
	for child: Node in large.get_children():
		if child is AnimatedSprite2D:
			leaves.append(child as AnimatedSprite2D)
	_check(leaves.size() == 8 and large.get_node("EditorPreview").get_child_count() == 8, "editor and runtime both show eight leaves")
	for i: int in range(leaves.size()):
		_check(leaves[i].position == Vector2(-56 + i * 16, -8), "symmetric sixteen-pixel spacing")
		_check(leaves[i].sprite_frames.get_frame_count(&"door") == 4, "original four-frame door art")
	for point: Vector2i in [Vector2i(31, 3), Vector2i(40, 3)]:
		_check(ground.get_cell_tile_data(point).get_collision_polygons_count(0) > 0, "large entrance between real north walls")
	for i: int in range(9):
		_check(bool(large.call("accept_support", 60000 + i)), "accepted unique support")
	_check(not bool(large.get("captured")) and large.get("support_progress") == 9, "nine soldiers do not capture eight leaves separately")
	large.call("accept_support", 60009)
	_check(bool(large.get("captured")) and battle.call("active_blue_doors").size() == 5, "ten soldiers capture one complete group")
	for leaf: AnimatedSprite2D in leaves:
		_check(not bool((leaf.material as ShaderMaterial).get_shader_parameter("blue")), "all eight leaves turn red together")
	large.call("advance_recapture", 5.0, true, false)
	_check(not bool(large.get("captured")) and battle.call("active_blue_doors").size() == 6, "recapture restores one entire blue group")
	var zones: Node = room.get_node("TacticalZones")
	_check(zones.get_child_count() == 5 and room.get_node("Checkpoints").get_child_count() == 12, "one open field plus four authored alley districts")
	for zone: Node in zones.get_children():
		var rect: Rect2i = zone.get_meta(&"zone_rect") as Rect2i
		var solid: int = 0
		for y: int in range(rect.position.y, rect.end.y):
			for x: int in range(rect.position.x, rect.end.x):
				if ground.get_cell_tile_data(Vector2i(x,y)).get_collision_polygons_count(0) > 0:
					solid += 1
		var density: float = float(solid) / float(rect.size.x * rect.size.y)
		_check(density == 0.0 if zone.name == &"OpenField" else density >= 0.14, "open field stays open; each alley has real partition walls")
	var camera: Camera2D = room.find_child("Camera2D", true, false) as Camera2D
	_check(camera.zoom.is_equal_approx(Vector2(1.6, 1.6)), "Boss camera widens beyond ordinary 2.25 zoom")
	_check(camera.limit_right == 1152 and camera.limit_bottom == 800, "camera covers full Boss field")
	_check(not bool(battle.get("enabled")) and not bool(battle.get("completed")) and battle.get("room_waves").size() == 7, "seven fixed waves wait for title completion")
	_check(room.get("_placeholder_panel") == null and bool(room.get("boss_encounter")), "actual Boss fight replaces placeholder")
	for gate: Node in room.get("exits"):
		_check(not bool(gate.get("gate_active")), "walk-through keeps completion gates locked")
	_verify_routes(room)
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.12).timeout
	print("CHAPTER4_BOSS_LAYOUT_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

## Verify actual saved ground routes and the newly cleared northern corridor.
func _verify_routes(room: Node2D) -> void:
	var route_script: Script = load("res://scene/world/ground_route_grid.gd") as Script
	var routes: RefCounted = route_script.for_room(room)
	var center: Vector2 = (room.get_node("Checkpoints/field_center") as Node2D).global_position
	var config: Resource = load("res://resources/config/chapter4_boss.tres") as Resource
	var configured: Dictionary = config.get("checkpoint_routes")
	_check(configured["Blue5"] == ["field_center"], "central formations only march directly to center")
	for gate_id: String in configured:
		var door: Node2D = room.get_node(gate_id) as Node2D
		var previous: Vector2 = door.global_position + (door.get("spawn_offset") as Vector2)
		for checkpoint: String in configured[gate_id]:
			var destination: Vector2 = (room.get_node("Checkpoints/" + checkpoint) as Node2D).global_position
			var path: PackedVector2Array = routes.call("find_path", previous, destination) as PackedVector2Array
			var length: float = 0.0
			for index: int in range(1, path.size()):
				length += path[index - 1].distance_to(path[index])
			_check(not path.is_empty() and path[-1].distance_to(destination) <= 8.0, gate_id + " real ground route reaches " + checkpoint)
			print("BOSS_ROUTE gate=%s checkpoint=%s start=%s finish=%s path_length=%.1f straight=%.1f nodes=%d" % [gate_id, checkpoint, previous, destination, length, previous.distance_to(destination), path.size()])
			if gate_id == "Blue5":
				_check(is_equal_approx(length, 288.0), "central route has no obstacle detour")
			previous = destination
	var space: PhysicsDirectSpaceState2D = room.get_world_2d().direct_space_state
	var corridor_clear: bool = true
	for offset_x: float in [-40.0, -20.0, 0.0, 20.0, 40.0]:
		var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(Vector2(576.0 + offset_x, 104.0), center + Vector2(offset_x, 0.0), 1 | 16)
		ray.collide_with_areas = false
		var collision: Dictionary = space.intersect_ray(ray)
		corridor_clear = corridor_clear and collision.is_empty()
	_check(corridor_clear, "formation-width north corridor has no actual wall or platform collision")
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var unit_script: Script = load("res://scene/chapter4/chapter4_unit.gd") as Script
	for template_id: String in catalog.template_ids():
		var definition: Dictionary = catalog.template(template_id)
		var category: String = String(definition.get("category", ""))
		if not (category.contains("phalanx") or category.contains("group")):
			continue
		var formation: Node2D = unit_script.new() as Node2D
		formation.call("setup", template_id, "enemy", 1147)
		var slots: Array[Vector2] = formation.call("formation_offsets")
		var longest: float = 0.0
		for slot: Vector2 in slots:
			var slot_path: PackedVector2Array = routes.call("find_path", Vector2(576, 104) + slot, center + slot) as PackedVector2Array
			_check(not slot_path.is_empty() and slot_path[-1].distance_to(center + slot) <= 12.0, template_id + " formation slot reaches central field")
			var slot_length: float = 0.0
			for index: int in range(1, slot_path.size()):
				slot_length += slot_path[index - 1].distance_to(slot_path[index])
			longest = maxf(longest, slot_length)
		print("BOSS_FORMATION template=%s slots=%d longest_grid_path=%.1f" % [template_id, slots.size(), longest])
		formation.free()
	var red_door: Node2D = room.get_node("Red0") as Node2D
	var red_spawn: Vector2 = red_door.global_position + (red_door.get("spawn_offset") as Vector2)
	for gate_index: int in range(6):
		var blue_door: Node2D = room.get_node("Blue%d" % gate_index) as Node2D
		var blue_spawn: Vector2 = blue_door.global_position + (blue_door.get("spawn_offset") as Vector2)
		var door_path: PackedVector2Array = routes.call("find_path", blue_spawn, red_spawn) as PackedVector2Array
		var door_length: float = 0.0
		for index: int in range(1, door_path.size()):
			door_length += door_path[index - 1].distance_to(door_path[index])
		_check(not door_path.is_empty(), "Blue%d to red support spawn remains reachable" % gate_index)
		print("BOSS_DOOR_ROUTE gate=Blue%d start=%s red_spawn=%s path_length=%.1f straight=%.1f" % [gate_index, blue_spawn, red_spawn, door_length, blue_spawn.distance_to(red_spawn)])