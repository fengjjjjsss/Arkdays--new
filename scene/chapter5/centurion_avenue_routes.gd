## ===== 百夫长专用大道导航：沿真实大道瓦片行军，隔离全图小巷捷径 =====
extends "res://scene/world/ground_route_grid.gd"

var _shared: RefCounted = null ## 房间真实静态/动态障碍；不修改公共导航。
var _allowed: Dictionary = {} ## 只允许中央大道和西侧出兵广场。
var _source_revision: int = -1 ## 动态障碍变化后刷新专用网格。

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

## 同步真实房间的动态阻挡，专用道路边界始终保持封闭。
func _sync_obstacles() -> void:
	var version: int = int(_shared.get("revision"))
	if version == _source_revision:
		return
	var source: AStarGrid2D = _shared.get("grid") as AStarGrid2D
	_open_cells.clear()
	for raw: Variant in _allowed:
		var cell: Vector2i = raw as Vector2i
		var blocked: bool = source.is_point_solid(cell)
		grid.set_point_solid(cell, blocked)
		if not blocked:
			_open_cells.append(cell)
	_source_revision = version
	revision += 1

## 队伍中心与每个成员共用同一道路网，目标槽位在路外时投向路内最近空格。
func find_path(start: Vector2, finish: Vector2) -> PackedVector2Array:
	_sync_obstacles()
	return super.find_path(start, finish)

## 离给定点最近的可走大道格中心；镇守点、迎敌落脚与卡住复位共用。
func nearest_road(point: Vector2) -> Vector2:
	_sync_obstacles()
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	return ground.to_global(ground.map_to_local(nearest_open(point)))

## 判断成员实际脚点，供移动边界和整队物理回归使用。
func contains(point: Vector2) -> bool:
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	var cell: Vector2i = ground.local_to_map(ground.to_local(point))
	return _allowed.has(cell)

## 路外只允许向道路恢复；路内的战斗排离/击退不得跨出大道，可沿边界滑动。
func constrain_motion(start: Vector2, motion: Vector2) -> Vector2:
	if not contains(start) or contains(start + motion):
		return motion
	var horizontal: Vector2 = Vector2(motion.x, 0.0)
	if contains(start + horizontal):
		return horizontal
	var vertical: Vector2 = Vector2(0.0, motion.y)
	return vertical if contains(start + vertical) else Vector2.ZERO
