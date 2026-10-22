## ===== Read authored rooms without entering gameplay; never save or rebake =====
extends SceneTree

## Load classes after autoload readiness.
func _initialize() -> void:
	_run.call_deferred()

## Export actual tile collision and node locations for tactical design review.
func _run() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter4_rooms.json"))
	var result: Array = []
	for entry: Dictionary in registry["rooms"]:
		var room: Node2D = (load(str(entry["scene_path"])) as PackedScene).instantiate() as Node2D
		var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
		var tiles: Array = []
		for cell: Vector2i in ground.get_used_cells():
			var data: TileData = ground.get_cell_tile_data(cell)
			var solid: bool = false
			for layer: int in range(ground.tile_set.get_physics_layers_count()):
				if data.get_collision_polygons_count(layer) > 0:
					solid = true
			var atlas: Vector2i = ground.get_cell_atlas_coords(cell)
			tiles.append([cell.x, cell.y, solid, ground.get_cell_source_id(cell), atlas.x, atlas.y])
		var platforms: Array = []
		var doors: Array = []
		for child: Node in room.get_children():
			if child.get_script() != null and (child.get_script() as Script).resource_path == "res://scene/world/tactical_platform.gd":
				platforms.append({"name":str(child.name), "position":[child.position.x, child.position.y], "size":[child.platform_size.x, child.platform_size.y]})
			elif child.get_script() != null and (child.get_script() as Script).resource_path == "res://scene/chapter4/chapter4_door.gd":
				doors.append({"name":str(child.name), "blue":child.initial_blue, "position":[child.position.x, child.position.y], "spawn":[child.position.x+child.spawn_offset.x, child.position.y+child.spawn_offset.y]})
		var checkpoints: Dictionary = {}
		for marker: Node2D in room.get_node("Checkpoints").get_children():
			checkpoints[str(marker.name)] = [marker.position.x, marker.position.y]
		var rect: Rect2i = ground.get_used_rect()
		var exits: Array = []
		for name: String in ["LevelGate", "LevelGateRight"]:
			var point: Vector2 = room.get_node(name).position
			exits.append([point.x, point.y])
		var player: Vector2 = room.get_node("Player").position
		result.append({"id":entry["id"], "title":entry["title"], "waves":room.get("encounter").get("waves"), "peak_budget":room.get("encounter").get("peak_budget"), "post_route_orders":room.get("encounter").get("post_route_orders"), "tier":entry["tier"], "scene_path":entry["scene_path"], "tiles":tiles, "platforms":platforms, "doors":doors, "checkpoints":checkpoints, "rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y], "player":[player.x,player.y], "exits":exits, "routes":room.get("encounter").get("checkpoint_routes")})
		room.free()
	var file: FileAccess = FileAccess.open("D:/myproject/_artifacts/chapter4_heisuo/current_maps.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "  "))
	print("CHAPTER4_CURRENT_MAPS_PASS rooms=",result.size())
	quit()
