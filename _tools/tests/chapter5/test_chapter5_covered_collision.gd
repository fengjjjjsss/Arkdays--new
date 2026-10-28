## ===== Boss map covered-wall collision regression =====
extends SceneTree

const REPAIRED_CELLS: Array[Vector2i] = [Vector2i(40, 22), Vector2i(41, 22), Vector2i(40, 23), Vector2i(41, 23), Vector2i(40, 24), Vector2i(41, 24), Vector2i(21, 34), Vector2i(21, 35), Vector2i(22, 35)]
var _failures: int = 0 ## Failed tile or physical collision checks.

## Run after autoload initialization so the isolated map layer can enter the tree safely.
func _initialize() -> void:
	_run.call_deferred()

## Check authored geometry and actual physics while preserving nearby visible wall collision.
func _run() -> void:
	var packed: PackedScene = load("res://scene/chapter5/chapter5_boss.tscn") as PackedScene
	var room: Node = packed.instantiate()
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	room.remove_child(ground)
	room.free()
	root.add_child(ground)
	await physics_frame
	await physics_frame
	for cell: Vector2i in REPAIRED_CELLS:
		var data: TileData = ground.get_cell_tile_data(cell)
		_check(data != null and data.get_collision_polygons_count(0) == 0, "Repaired cell still has a collision polygon: %s" % cell)
		_check(data != null and data.get_navigation_polygon(0) != null, "Repaired cell lacks walkable navigation: %s" % cell)
		var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
		query.position = ground.map_to_local(cell)
		query.collision_mask = 1
		_check(ground.get_world_2d().direct_space_state.intersect_point(query).is_empty(), "Repaired cell still blocks physical movement: %s" % cell)
	var visible_wall: TileData = ground.get_cell_tile_data(Vector2i(16, 37))
	_check(visible_wall != null and visible_wall.get_collision_polygons_count(0) > 0, "Visible trench wall lost its collision")
	ground.queue_free()
	print("CHAPTER5_COVERED_COLLISION_RESULT: repaired=9 failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)

## Record failures without stopping later assertions.
func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
