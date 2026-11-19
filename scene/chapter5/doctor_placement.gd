## ===== 博士空降落点：开战缓存候选区，部署前做红门保护区、狭道、净空、占位与可达的最终校验 =====
## 候选来自现有检查点、蓝门接兵点、检查点路线中点与 64px 网格采样；只在开战时扫一次，不每帧全图搜点。
## 红门保护区只限制部署，不是不可进入区；空中编队同样不在保护区内落地。
extends RefCounted
class_name DoctorPlacement

const CELL: float = 16.0 ## 地图格宽。
const SAMPLE_STEP: int = 4 ## 网格采样间隔（格）。
const MIN_OPEN_5X5: int = 19 ## 5x5 邻域至少这么多空格，排除密集障碍。
const GRID_CHECK_RADIUS: float = 40.0 ## 逐格可走检查的半径上限；更外圈成员由编队自身的净空落位处理（Boss集团逐人找空位）。

var candidates: Array[Dictionary] = [] ## {point, region, open}：静态合法的候选落点。
var red_zones: Array[Dictionary] = [] ## {point, radius}：红门部署保护区。
var bounds: Rect2 = Rect2() ## 地图像素范围（留一格边）。
var _room: Node2D = null ## 房间根。
var _routes: RefCounted = null ## 共享地面路线网格。
var _grid: AStarGrid2D = null ## 路线网格（实心=不可走）。
var _ground: TileMapLayer = null ## 地面层，格坐标换算。
var _checkpoints: Dictionary = {} ## 检查点名 -> 坐标。

## 开战时建立静态候选；doors 用于红门保护区与蓝门接兵点。
func setup(room: Node2D, doors: Array, red_small: float, red_wide: float) -> void:
	_room = room
	_routes = Enemy.GROUND_ROUTES.for_room(room)
	if _routes != null:
		_grid = _routes.get("grid") as AStarGrid2D
		var ground_ref: WeakRef = _routes.get("_ground") as WeakRef
		_ground = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
	var size: Vector2i = room.get("map_size") as Vector2i if room.get("map_size") != null else Vector2i(72, 50)
	bounds = Rect2(Vector2(CELL, CELL), Vector2(size) * CELL - Vector2(CELL, CELL) * 2.0)
	red_zones.clear()
	var staging: Array[Vector2] = []
	for raw: Variant in doors:
		var door: Chapter4Door = raw as Chapter4Door
		if door == null:
			continue
		if door.initial_blue:
			staging.append(door.global_position + door.spawn_offset)
		else:
			## 大门身份与半径一律问门自己（wide_entrance / protect_radius），不再用单边列数推断。
			red_zones.append({"point": door.global_position, "radius": door.deployment_protect_radius(red_small, red_wide), "gate": door.gate_id})
	_check_red_config(doors, red_small, red_wide)
	_checkpoints.clear()
	var markers: Node = room.get_node_or_null("Checkpoints")
	if markers != null:
		for marker: Node in markers.get_children():
			if marker is Marker2D:
				_checkpoints[str(marker.name)] = (marker as Marker2D).global_position
	var raw_points: Array[Vector2] = []
	raw_points.append_array(staging)
	for point: Variant in _checkpoints.values():
		raw_points.append(point as Vector2)
	var encounter: Resource = room.get("encounter") as Resource
	var routes: Dictionary = encounter.get("checkpoint_routes") as Dictionary if encounter != null else {}
	for gate: Variant in routes:
		var keys: Array = routes[gate] as Array
		for index: int in range(1, keys.size()):
			if _checkpoints.has(str(keys[index - 1])) and _checkpoints.has(str(keys[index])):
				raw_points.append(((_checkpoints[str(keys[index - 1])] as Vector2) + (_checkpoints[str(keys[index])] as Vector2)) * 0.5)
	if _grid != null:
		var region: Rect2i = _grid.region
		for y: int in range(region.position.y + 2, region.end.y - 2, SAMPLE_STEP):
			for x: int in range(region.position.x + 2, region.end.x - 2, SAMPLE_STEP):
				raw_points.append(_cell_center(Vector2i(x, y)))
	candidates.clear()
	for point: Vector2 in raw_points:
		var snapped: Vector2 = _snap_open(point)
		if not snapped.is_finite() or not static_ok(snapped):
			continue
		var duplicate: bool = false
		for existing: Dictionary in candidates:
			if (existing["point"] as Vector2).distance_to(snapped) < 24.0:
				duplicate = true
				break
		if not duplicate:
			candidates.append({"point": snapped, "region": region_of(snapped), "open": _open_count(snapped, 2)})

## 点（及其 margin 半径）是否落在任何红门保护区内。
func in_red_zone(point: Vector2, margin: float = 0.0) -> bool:
	for zone: Dictionary in red_zones:
		if point.distance_to(zone["point"] as Vector2) < float(zone["radius"]) + margin:
			return true
	return false

## 配置自检：本房存在大门却把 wide 配得比 small 小，会把中央门保护圈静默配死（D01 的失效形态），
## 只在开战扫点时提示一次，不影响落点结果。
func _check_red_config(doors: Array, red_small: float, red_wide: float) -> void:
	if red_wide > red_small:
		return
	for raw: Variant in doors:
		var door: Chapter4Door = raw as Chapter4Door
		if door != null and not door.initial_blue and door.wide_entrance():
			push_warning("[DoctorPlacement] red_protect_wide(%.1f) <= red_protect_small(%.1f) 但本房存在大门 %s" % [red_wide, red_small, door.gate_id])
			return

## 静态合法：地图内、不在红门保护区、3x3全空（排除一格宽狭道）、5x5足够开阔（排除密集障碍）。
func static_ok(point: Vector2) -> bool:
	if not bounds.has_point(point) or in_red_zone(point):
		return false
	if _grid == null:
		return true
	return _open_count(point, 1) == 9 and _open_count(point, 2) >= MIN_OPEN_5X5

## 最近检查点名作为区域标签（受挫惩罚按区域累计）。
func region_of(point: Vector2) -> String:
	var best: String = "field"
	var best_distance: float = INF
	for key: Variant in _checkpoints:
		var distance: float = point.distance_squared_to(_checkpoints[key] as Vector2)
		if distance < best_distance:
			best_distance = distance
			best = str(key)
	return best

## 目标附近的候选，按与理想距离的偏差排序；from_direction 非零时只取该方向±60°内的点。
func near(target: Vector2, min_distance: float, max_distance: float, limit: int = 6, from_direction: Vector2 = Vector2.ZERO) -> Array[Vector2]:
	var scored: Array[Array] = []
	var ideal: float = (min_distance + max_distance) * 0.5
	for entry: Dictionary in candidates:
		var point: Vector2 = entry["point"] as Vector2
		var distance: float = point.distance_to(target)
		if distance < min_distance or distance > max_distance:
			continue
		if from_direction != Vector2.ZERO and target.direction_to(point).dot(from_direction.normalized()) < 0.5:
			continue
		scored.append([absf(distance - ideal) - float(entry["open"]) * 0.5, point])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var result: Array[Vector2] = []
	for index: int in range(mini(limit, scored.size())):
		result.append(scored[index][1] as Vector2)
	return result

## 编队占地半径：成员越多越大，Boss集团额外放宽。
static func footprint(member_count: int, boss: bool) -> float:
	return 14.0 + sqrt(float(maxi(member_count, 1))) * 9.0 + (12.0 if boss else 0.0)

## 部署前最终校验；返回空串表示通过，否则为拒绝原因。
## 地面编队：占地内全部可走、无其他单位身体、到任务目标有地面路；空中编队：地图内且不在红门保护区。
func final_check(point: Vector2, member_count: int, air: bool, boss: bool, goal: Vector2 = Vector2(INF, INF)) -> String:
	if not bounds.has_point(point):
		return "bounds"
	var radius: float = footprint(member_count, boss)
	if in_red_zone(point, minf(radius, GRID_CHECK_RADIUS)):
		return "red_zone" ## 中心离禁区边至少留出阵型半径，成员偏移不越界；落位后仍逐人复验。
	if not air:
		if not static_ok(point):
			return "narrow"
		if _grid != null and _ground != null:
			var center: Vector2i = _cell_of(point)
			var grid_radius: float = minf(radius, GRID_CHECK_RADIUS)
			var reach: int = ceili(grid_radius / CELL)
			for y: int in range(-reach, reach + 1):
				for x: int in range(-reach, reach + 1):
					var cell: Vector2i = center + Vector2i(x, y)
					if Vector2(x, y).length() * CELL > grid_radius:
						continue
					if not _grid.is_in_boundsv(cell) or _grid.is_point_solid(cell):
						return "footprint"
		if goal.is_finite() and _routes != null and (_routes.call("find_path", point, goal) as PackedVector2Array).is_empty():
			return "unreachable"
	if _occupied(point, radius):
		return "occupied"
	return ""

## 落位后、提交前逐人复验：成员在地图内、不在红门保护区；地面成员（按成员自身 is_air）所在格可走。返回空串表示通过。
func members_check(members: Array) -> String:
	for raw: Variant in members:
		var member: Node2D = raw as Node2D
		if member == null:
			continue
		var point: Vector2 = member.global_position
		if not bounds.has_point(point):
			return "member_bounds"
		if in_red_zone(point):
			return "member_red_zone"
		if member.get("is_air") != true and _grid != null:
			var cell: Vector2i = _cell_of(point)
			if not _grid.is_in_boundsv(cell) or _grid.is_point_solid(cell):
				return "member_wall"
	return ""

## 占地内是否已有任何阵营的活体身体（玩家、我方支援、敌方）。
func _occupied(point: Vector2, radius: float) -> bool:
	var tree: SceneTree = _room.get_tree()
	for group: StringName in [&"player", &"chapter4_support", &"enemy"]:
		for node: Node in tree.get_nodes_in_group(group):
			if node is Node2D and node.get("is_dead") != true and (node as Node2D).global_position.distance_to(point) < radius + 6.0:
				return true
	return false

## 世界坐标所在格。
func _cell_of(point: Vector2) -> Vector2i:
	if _ground == null:
		return Vector2i(floori(point.x / CELL), floori(point.y / CELL))
	return _ground.local_to_map(_ground.to_local(point))

## 格中心世界坐标。
func _cell_center(cell: Vector2i) -> Vector2:
	if _ground == null:
		return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL
	return _ground.to_global(_ground.map_to_local(cell))

## 以 point 为中心 (2r+1)^2 邻域内的空格数。
func _open_count(point: Vector2, half: int) -> int:
	if _grid == null:
		return (half * 2 + 1) * (half * 2 + 1)
	var center: Vector2i = _cell_of(point)
	var count: int = 0
	for y: int in range(-half, half + 1):
		for x: int in range(-half, half + 1):
			var cell: Vector2i = center + Vector2i(x, y)
			if _grid.is_in_boundsv(cell) and not _grid.is_point_solid(cell):
				count += 1
	return count

## 吸附到最近可走格中心；无网格时原样返回。
func _snap_open(point: Vector2) -> Vector2:
	if _grid == null or _routes == null:
		return point
	var cell: Vector2i = _routes.call("nearest_open", point) as Vector2i
	if not _grid.is_in_boundsv(cell) or _grid.is_point_solid(cell):
		return Vector2(INF, INF)
	return _cell_center(cell)
