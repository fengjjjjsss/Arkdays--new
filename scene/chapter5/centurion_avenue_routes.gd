## ===== 百夫长专用大道导航：沿真实大道瓦片行军，隔离全图小巷捷径 =====
## 走廊约束、动态障碍同步与路格查询沿用路线网络；可走格只取中央大道和西侧出兵广场，不建路网图。
extends "res://scene/world/route_network.gd"

## 以现行场景瓦片材质和大道标记建立独立网格，保留高台、墙、残骸碰撞。
func setup(room: Node2D) -> void:
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	_shared = load("res://scene/world/ground_route_grid.gd").for_room(room)
	super.build(ground, room)
	var west: Vector2 = (room.get_node("Checkpoints/avenue_west") as Node2D).global_position
	var mid: Vector2 = (room.get_node("Checkpoints/avenue_mid") as Node2D).global_position
	var east: Vector2 = (room.get_node("Checkpoints/avenue_east") as Node2D).global_position
	var entrance: Vector2 = (room.get_node("Red2") as Node2D).global_position
	var top: float = minf(west.y, east.y) - 24.0
	var bottom: float = maxf(west.y, mid.y) + 40.0
	for cell: Vector2i in ground.get_used_cells():
		var point: Vector2 = ground.to_global(ground.map_to_local(cell))
		var data: TileData = ground.get_cell_tile_data(cell)
		var material: String = str(data.get_custom_data_by_layer_id(0)) if data != null else ""
		var on_road: bool = material.begins_with("road_") and point.x <= east.x + 40.0
		var in_plaza: bool = point.x >= entrance.x - 32.0 and point.x < west.x - 112.0
		if point.y >= top and point.y <= bottom and (on_road or in_plaza) and not grid.is_point_solid(cell):
			_allowed[cell] = true
		else:
			grid.set_point_solid(cell, true)
			_static_solid[cell] = true
	_open_cells.clear()
	for raw: Variant in _allowed:
		_open_cells.append(raw as Vector2i)
	_sync_obstacles()
