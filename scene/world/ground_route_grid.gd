## ===== Shared static four-way body routes for chapter-three ground infantry =====
extends RefCounted

var grid: AStarGrid2D = null ## One Godot path grid per room, shared by all ground units.
var _ground: WeakRef = null ## Weak ownership avoids a room-metadata reference cycle.
var _open_cells: Array[Vector2i] = [] ## Walkable destination candidates for elevated targets.
var _static_solid: Dictionary = {} ## 烘焙时的瓦片/高台实体格；动态障碍撤销后不得打开它们。
var _dynamic_blocks: Dictionary = {} ## 第五层残骸/堡垒占格计数：cell -> 叠加个数，多残骸重叠分别清理。
var revision: int = 0 ## 动态障碍变化计数，缓存路线的调用方据此失效。
var grid_queries: int = 0 ## 本网格 find_path 次数（测试/审计：路线网络与全图导航分别计数）。
var path_usec: int = 0 ## 本网格 find_path 累计耗时（微秒，压力测试对比用）。

## Reuse the same real tile geometry, including physical platform footprints.
static func for_room(room: Node) -> RefCounted:
	if room == null:
		return null
	var existing: Variant = room.get_meta(&"chapter3_ground_routes") if room.has_meta(&"chapter3_ground_routes") else null
	if existing is RefCounted:
		return existing as RefCounted
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null or ground.tile_set == null:
		return null
	var script: Script = load("res://scene/world/ground_route_grid.gd") as Script
	var router: RefCounted = script.new() as RefCounted
	router.call("build", ground, room)
	room.set_meta(&"chapter3_ground_routes", router)
	return router

## Derive solids from every tile physics layer instead of assuming a palette slot.
func build(ground: TileMapLayer, room: Node) -> void:
	_ground = weakref(ground)
	grid = AStarGrid2D.new()
	grid.region = ground.get_used_rect()
	grid.cell_size = Vector2(16, 16)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.update()
	for y: int in range(grid.region.position.y, grid.region.end.y):
		for x: int in range(grid.region.position.x, grid.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			var data: TileData = ground.get_cell_tile_data(cell)
			var solid: bool = data == null
			if data != null:
				for layer: int in range(ground.tile_set.get_physics_layers_count()):
					if data.get_collision_polygons_count(layer) > 0:
						solid = true
			grid.set_point_solid(cell, solid)
	_mark_detail_solids(ground, room)
	for child: Node in room.get_children():
		if child is TacticalPlatform:
			var platform: TacticalPlatform = child as TacticalPlatform
			var corner: Vector2 = platform.global_position - platform.platform_size * 0.5
			var begin: Vector2i = ground.local_to_map(ground.to_local(corner + Vector2.ONE * 0.01))
			var end: Vector2i = ground.local_to_map(ground.to_local(corner + platform.platform_size - Vector2.ONE * 0.01))
			for y: int in range(begin.y, end.y + 1):
				for x: int in range(begin.x, end.x + 1):
					var cell: Vector2i = Vector2i(x, y)
					if grid.is_in_boundsv(cell):
						grid.set_point_solid(cell, true)
	for cell: Vector2i in ground.get_used_cells():
		if not grid.is_point_solid(cell):
			_open_cells.append(cell)
	for y: int in range(grid.region.position.y, grid.region.end.y):
		for x: int in range(grid.region.position.x, grid.region.end.x):
			if grid.is_point_solid(Vector2i(x, y)):
				_static_solid[Vector2i(x, y)] = true

## 动态细节层上带碰撞的瓦片（手绘地图可能把墙画在这一层）同样是实体格；门预览与装饰瓦片无碰撞，不受影响。
func _mark_detail_solids(ground: TileMapLayer, room: Node) -> void:
	var details: TileMapLayer = room.get_node_or_null("DynamicMapDetails") as TileMapLayer
	if details == null or details.tile_set == null or not details.collision_enabled:
		return
	for cell: Vector2i in details.get_used_cells():
		var data: TileData = details.get_cell_tile_data(cell)
		if data == null:
			continue
		var blocks: bool = false
		for layer: int in range(details.tile_set.get_physics_layers_count()):
			if data.get_collision_polygons_count(layer) > 0:
				blocks = true
		if not blocks:
			continue
		var target: Vector2i = ground.local_to_map(ground.to_local(details.to_global(details.map_to_local(cell))))
		if grid.is_in_boundsv(target):
			grid.set_point_solid(target, true)

## 世界矩形覆盖到的格（含边缘半格内收，避免贴边误占相邻格）。
func cells_in_rect(rect: Rect2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer if _ground != null else null
	if ground == null:
		return result
	var begin: Vector2i = ground.local_to_map(ground.to_local(rect.position + Vector2.ONE * 2.0))
	var end: Vector2i = ground.local_to_map(ground.to_local(rect.end - Vector2.ONE * 2.0))
	for y: int in range(begin.y, end.y + 1):
		for x: int in range(begin.x, end.x + 1):
			if grid.is_in_boundsv(Vector2i(x, y)):
				result.append(Vector2i(x, y))
	return result

## 第五层动态障碍：残骸/堡垒占格加减计数；静态实体格保持实体，撤销后恢复可走。
func set_dynamic_block(cells: Array[Vector2i], blocked: bool) -> void:
	for cell: Vector2i in cells:
		var count: int = int(_dynamic_blocks.get(cell, 0)) + (1 if blocked else -1)
		if count <= 0:
			_dynamic_blocks.erase(cell)
		else:
			_dynamic_blocks[cell] = count
		var solid: bool = _static_solid.has(cell) or count > 0
		grid.set_point_solid(cell, solid)
		if solid:
			_open_cells.erase(cell)
		elif not _open_cells.has(cell):
			_open_cells.append(cell)
	revision += 1

## 当前是否被动态障碍占据（测试与清障判断用）。
func is_dynamic_blocked(cell: Vector2i) -> bool:
	return _dynamic_blocks.has(cell)

## 不计动态障碍时两点是否连通：用来区分"被残骸堵死"与"本来就不通"。
func reachable_without_dynamic(start: Vector2, finish: Vector2) -> bool:
	if _dynamic_blocks.is_empty():
		return not find_path(start, finish).is_empty()
	var cells: Array = _dynamic_blocks.keys()
	for cell: Variant in cells:
		grid.set_point_solid(cell as Vector2i, false)
	var reachable: bool = not find_path(start, finish).is_empty()
	for cell: Variant in cells:
		grid.set_point_solid(cell as Vector2i, true)
	return reachable

## 世界坐标是否落在可走格上（小幅让位前探路用）。
func is_open(point: Vector2) -> bool:
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer if _ground != null else null
	if ground == null:
		return false
	var cell: Vector2i = ground.local_to_map(ground.to_local(point))
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)

## A platform target resolves to its closest ground approach; no route crosses the body.
## 先由近及远逐圈找（首个命中圈之后再多看几圈，保证仍是欧氏距离最近的格）；
## 只有附近 RING_LIMIT 圈都没有空地才退回全图扫描（大批单位同屏时全图扫描曾是寻路主要开销）。
const RING_LIMIT: int = 12
func nearest_open(point: Vector2) -> Vector2i:
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	var cell: Vector2i = ground.local_to_map(ground.to_local(point))
	if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
		return cell
	var closest: Vector2i = grid.region.position
	var best: float = INF
	var stop_ring: int = RING_LIMIT
	var ring: int = 1
	while ring <= stop_ring:
		for dy: int in range(-ring, ring + 1):
			for dx: int in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var candidate: Vector2i = cell + Vector2i(dx, dy)
				if not grid.is_in_boundsv(candidate) or grid.is_point_solid(candidate) or ground.get_cell_source_id(candidate) == -1:
					continue
				var distance: float = ground.to_global(ground.map_to_local(candidate)).distance_squared_to(point)
				if distance < best:
					best = distance
					closest = candidate
		if best < INF and stop_ring == RING_LIMIT:
			stop_ring = mini(RING_LIMIT, ring * 2 + 1) ## 第 r 圈命中后，比它更近的格不会超出第 2r+1 圈。
		ring += 1
	if best < INF:
		return closest
	for candidate: Vector2i in _open_cells:
		var distance: float = ground.to_global(ground.map_to_local(candidate)).distance_squared_to(point)
		if distance < best:
			best = distance
			closest = candidate
	return closest

## Use the engine's proven AStarGrid2D and return exact world-space cell centers.
func find_path(start: Vector2, finish: Vector2) -> PackedVector2Array:
	var result: PackedVector2Array = PackedVector2Array()
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer if _ground != null else null
	if ground == null or _open_cells.is_empty():
		return result
	var began: int = Time.get_ticks_usec()
	grid_queries += 1
	var from_cell: Vector2i = nearest_open(start)
	var to_cell: Vector2i = nearest_open(finish)
	var cells: Array[Vector2i] = grid.get_id_path(from_cell, to_cell)
	for cell: Vector2i in cells:
		result.append(ground.to_global(ground.map_to_local(cell)))
	if not result.is_empty() and finish.distance_to(result[result.size() - 1]) <= 7.0:
		result.append(finish)
	path_usec += Time.get_ticks_usec() - began
	return result
