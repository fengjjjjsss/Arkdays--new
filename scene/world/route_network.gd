## ===== 路线网络：路线编队只沿场景 RouteNetwork 折线行军，墙、高台与动态障碍照常阻挡 =====
## 第四、五层战斗房（黑蓑房除外）各自实例化 `<房间>_route_network.tscn`；折线两侧放宽成走廊格，
## 行军锚改走折线路网图（节点为顶点与交叉点），每个源节点的最短路树建一次后缓存，选路只比较起止两段的端点组合，不再逐格跑 A*。
## 百夫长大道导航（centurion_avenue_routes.gd）复用这里的走廊约束，只是可走格改由大道瓦片决定、不建路网图。
extends "res://scene/world/ground_route_grid.gd"

const HALF_WIDTH: int = 1 ## 折线两侧各放宽的格数：走廊三格宽，容纳小队并排与载具车身。
const SAMPLE_STEP: float = 4.0 ## 折线逐段采样间距（像素），小于半格保证斜线不漏格。
const JOIN_DISTANCE: float = 24.0 ## 折线端点离另一条折线不超过此距离即视为接上：容许编辑错位与斜邻格（约1.5格，不会跨过墙接到隔壁路）。
const SAME_POINT: float = 0.5 ## 两个路网点相距不超过此距离视为同一节点。

var _shared: RefCounted = null ## 房间真实静态/动态障碍；不修改公共导航。
var _allowed: Dictionary = {} ## 走廊（或大道）内可走格。
var _source_revision: int = -1 ## 动态障碍变化后刷新专用网格。
var _nodes: Array[Vector2] = [] ## 路网节点：折线顶点、交叉点与接驳投影点。
var _links: Array = [] ## 每个节点的邻接表：[[邻点序号, 长度], ...]。
var _edges: Array = [] ## 路网边：[起点序号, 终点序号]，供投影与同段判断。
var _trees: Dictionary = {} ## 源节点 -> [距离表, 前驱表]，按需建立后复用。

## 房间的路线网络导航：每个房间只建一次并挂在房间元数据上；场景没有 RouteNetwork 时返回空，调用方保持原导航。
static func network_for_room(room: Node2D) -> RefCounted:
	if room == null:
		return null
	if room.has_meta(&"route_network_router"):
		var cached: Variant = room.get_meta(&"route_network_router")
		return cached as RefCounted if cached is RefCounted else null
	var router: RefCounted = (load("res://scene/world/route_network.gd") as Script).new() as RefCounted
	if not bool(router.call("setup_network", room)):
		room.set_meta(&"route_network_router", false)
		return null
	room.set_meta(&"route_network_router", router)
	return router

## 读取房间 RouteNetwork 下全部 Line2D 建立走廊与路网图，并隐藏编辑器里的路线示意。
func setup_network(room: Node2D) -> bool:
	var network: Node2D = room.get_node_or_null("RouteNetwork") as Node2D
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if network == null or ground == null:
		return false
	network.visible = false
	_shared = load("res://scene/world/ground_route_grid.gd").for_room(room)
	build(ground, room)
	var lines: Array[PackedVector2Array] = []
	for child: Node in network.get_children():
		var line: Line2D = child as Line2D
		if line == null or line.points.size() < 2:
			continue
		var points: PackedVector2Array = PackedVector2Array()
		for point: Vector2 in line.points:
			points.append(line.to_global(point))
		lines.append(points)
	var corridor: Dictionary = {}
	for points: PackedVector2Array in lines:
		for index: int in range(points.size() - 1):
			var steps: int = maxi(1, ceili(points[index].distance_to(points[index + 1]) / SAMPLE_STEP))
			for step: int in range(steps + 1):
				var center: Vector2i = ground.local_to_map(ground.to_local(points[index].lerp(points[index + 1], float(step) / float(steps))))
				for dy: int in range(-HALF_WIDTH, HALF_WIDTH + 1):
					for dx: int in range(-HALF_WIDTH, HALF_WIDTH + 1):
						corridor[center + Vector2i(dx, dy)] = true
	for y: int in range(grid.region.position.y, grid.region.end.y):
		for x: int in range(grid.region.position.x, grid.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			if corridor.has(cell) and not grid.is_point_solid(cell):
				_allowed[cell] = true
			else:
				grid.set_point_solid(cell, true)
				_static_solid[cell] = true
	_open_cells.clear()
	for raw: Variant in _allowed:
		_open_cells.append(raw as Vector2i)
	_sync_obstacles()
	_build_graph(lines)
	return not _allowed.is_empty()

## 同步真实房间的动态阻挡，走廊边界始终保持封闭。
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

## 折线拆成路网：顶点、两段交叉点、端点到邻近折线的接驳点都成为节点，每段按其上节点顺序连边。
func _build_graph(lines: Array[PackedVector2Array]) -> void:
	var segments: Array = []
	for points: PackedVector2Array in lines:
		for index: int in range(points.size() - 1):
			segments.append([points[index], points[index + 1]])
			_node(points[index])
			_node(points[index + 1])
	for first: int in range(segments.size()):
		for second: int in range(first + 1, segments.size()):
			var hit: Variant = Geometry2D.segment_intersects_segment(segments[first][0], segments[first][1], segments[second][0], segments[second][1])
			if hit is Vector2:
				_node(hit as Vector2)
	var joins: Array = []
	for vertex: Vector2 in _nodes.duplicate():
		for segment: Array in segments:
			var foot: Vector2 = Geometry2D.get_closest_point_to_segment(vertex, segment[0], segment[1])
			var gap: float = foot.distance_to(vertex)
			if gap > SAME_POINT and gap <= JOIN_DISTANCE:
				joins.append([_node(vertex), _node(foot)])
	_links.resize(_nodes.size())
	for index: int in range(_nodes.size()):
		_links[index] = []
	for segment: Array in segments:
		var start: Vector2 = segment[0]
		var on: Array = []
		for index: int in range(_nodes.size()):
			if Geometry2D.get_closest_point_to_segment(_nodes[index], segment[0], segment[1]).distance_to(_nodes[index]) <= SAME_POINT:
				on.append(index)
		on.sort_custom(func(a: int, b: int) -> bool: return start.distance_squared_to(_nodes[a]) < start.distance_squared_to(_nodes[b]))
		for index: int in range(on.size() - 1):
			_link(int(on[index]), int(on[index + 1]))
	for join: Array in joins:
		_link(int(join[0]), int(join[1]))

## 取或新建节点序号。
func _node(point: Vector2) -> int:
	for index: int in range(_nodes.size()):
		if _nodes[index].distance_to(point) <= SAME_POINT:
			return index
	_nodes.append(point)
	return _nodes.size() - 1

## 双向连边并登记为可投影的路网边；重复边忽略。
func _link(a: int, b: int) -> void:
	if a == b:
		return
	for pair: Array in _links[a]:
		if int(pair[0]) == b:
			return
	var length: float = _nodes[a].distance_to(_nodes[b])
	(_links[a] as Array).append([b, length])
	(_links[b] as Array).append([a, length])
	_edges.append([a, b])

## 点在路网上的最近投影：[投影点, 边序号]。
func _project(point: Vector2) -> Array:
	var best: float = INF
	var answer: Array = [point, -1]
	for index: int in range(_edges.size()):
		var edge: Array = _edges[index]
		var foot: Vector2 = Geometry2D.get_closest_point_to_segment(point, _nodes[int(edge[0])], _nodes[int(edge[1])])
		var distance: float = foot.distance_squared_to(point)
		if distance < best:
			best = distance
			answer = [foot, index]
	return answer

## 某源节点的最短路树（路网只有几十到两百个节点，简单 Dijkstra 足够）；建一次后缓存。
func _tree(source: int) -> Array:
	if _trees.has(source):
		return _trees[source]
	var distance: PackedFloat32Array = PackedFloat32Array()
	var previous: PackedInt32Array = PackedInt32Array()
	var done: PackedByteArray = PackedByteArray()
	distance.resize(_nodes.size())
	previous.resize(_nodes.size())
	done.resize(_nodes.size())
	distance.fill(INF)
	previous.fill(-1)
	distance[source] = 0.0
	for _round: int in range(_nodes.size()):
		var current: int = -1
		for index: int in range(_nodes.size()):
			if done[index] == 0 and distance[index] < INF and (current < 0 or distance[index] < distance[current]):
				current = index
		if current < 0:
			break
		done[current] = 1
		for pair: Array in _links[current]:
			var next: int = int(pair[0])
			var cost: float = distance[current] + float(pair[1])
			if cost < distance[next]:
				distance[next] = cost
				previous[next] = current
	_trees[source] = [distance, previous]
	return _trees[source]

## 行军锚路线：起止点投影到路网，比较两段端点的四种组合取最短，返回途经节点与终点投影；
## 起点在走廊外时先按公共网格绕墙接入路网。不读动态障碍：残骸堵路由成员清障处理。
func graph_path(start: Vector2, finish: Vector2) -> PackedVector2Array:
	if _edges.is_empty():
		return find_path(start, finish)
	var origin: Array = _project(start)
	var target: Array = _project(finish)
	var result: PackedVector2Array = PackedVector2Array()
	if not contains(start):
		result = _shared.call("find_path", start, origin[0]) as PackedVector2Array
	elif start.distance_to(origin[0] as Vector2) > 1.0:
		result.append(origin[0] as Vector2) ## 先横向踏上路中线，再沿线走，避免斜穿到走廊边缘。
	result.append_array(_graph_chain(origin, target))
	return result

## 博士部署用的道路折线：[起点投影, 途经节点..., 终点投影]，不走网格、不读动态障碍，只用于估算走路距离与沿路插点。
func road_points(start: Vector2, finish: Vector2) -> PackedVector2Array:
	var result: PackedVector2Array = PackedVector2Array()
	if _edges.is_empty():
		return result
	var origin: Array = _project(start)
	var target: Array = _project(finish)
	result.append(origin[0] as Vector2)
	result.append_array(_graph_chain(origin, target))
	return result

## 起止投影之间的路网段：比较两条投影边端点的四种组合取最短，返回途经节点与终点投影。
func _graph_chain(origin: Array, target: Array) -> PackedVector2Array:
	var result: PackedVector2Array = PackedVector2Array()
	if int(origin[1]) == int(target[1]):
		result.append(target[0] as Vector2)
		return result
	var from_edge: Array = _edges[int(origin[1])]
	var to_edge: Array = _edges[int(target[1])]
	var best: float = INF
	var source: int = -1
	var exit: int = -1
	for from_raw: Variant in from_edge:
		var from_node: int = int(from_raw)
		var distances: PackedFloat32Array = _tree(from_node)[0] as PackedFloat32Array
		for to_raw: Variant in to_edge:
			var to_node: int = int(to_raw)
			var total: float = (origin[0] as Vector2).distance_to(_nodes[from_node]) + distances[to_node] + _nodes[to_node].distance_to(target[0] as Vector2)
			if total < best:
				best = total
				source = from_node
				exit = to_node
	if source < 0:
		result.append(target[0] as Vector2)
		return result
	var previous: PackedInt32Array = _tree(source)[1] as PackedInt32Array
	var chain: PackedVector2Array = PackedVector2Array()
	var cursor: int = exit
	while cursor >= 0:
		chain.append(_nodes[cursor])
		cursor = previous[cursor] if cursor != source else -1
	chain.reverse()
	result.append_array(chain)
	result.append(target[0] as Vector2)
	return result

## 走廊格寻路（先同步动态障碍）；建有路网图时，走廊外的起点（博士落点、出生偏移、下路追击后）先按公共网格绕墙走到最近路格。
func find_path(start: Vector2, finish: Vector2) -> PackedVector2Array:
	_sync_obstacles()
	## 走廊寻路次数与耗时由基类 grid_queries / path_usec 计（路内行军不应增长）。
	var path: PackedVector2Array = super.find_path(start, finish)
	if _edges.is_empty() or path.is_empty() or contains(start):
		return path
	var approach: PackedVector2Array = _shared.call("find_path", start, path[0]) as PackedVector2Array
	if approach.is_empty():
		return path
	approach.append_array(path.slice(1))
	return approach

## 离给定点最近的可走路格中心；镇守点、迎敌落脚与卡住复位共用。
func nearest_road(point: Vector2) -> Vector2:
	_sync_obstacles()
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	return ground.to_global(ground.map_to_local(nearest_open(point)))

## 判断成员实际脚点是否在走廊内，供移动边界和整队物理回归使用。
func contains(point: Vector2) -> bool:
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	var cell: Vector2i = ground.local_to_map(ground.to_local(point))
	return _allowed.has(cell)

## 路外只允许向道路恢复；路内的战斗排离/击退不得跨出走廊，可沿边界滑动。
func constrain_motion(start: Vector2, motion: Vector2) -> Vector2:
	if not contains(start) or contains(start + motion):
		return motion
	var horizontal: Vector2 = Vector2(motion.x, 0.0)
	if contains(start + horizontal):
		return horizontal
	var vertical: Vector2 = Vector2(0.0, motion.y)
	return vertical if contains(start + vertical) else Vector2.ZERO

## 公共全图导航（下路追击用）。
func shared_routes() -> RefCounted:
	return _shared

## 出生阵位落进墙格时取最近可走格中心，否则原样返回（编队按门出生点排阵，靠墙的门会把边角成员排进墙里）。
func free_spot(point: Vector2) -> Vector2:
	var ground: TileMapLayer = _ground.get_ref() as TileMapLayer
	var source: AStarGrid2D = _shared.get("grid") as AStarGrid2D
	var cell: Vector2i = ground.local_to_map(ground.to_local(point))
	if source.is_in_boundsv(cell) and not source.is_point_solid(cell):
		return point
	return ground.to_global(ground.map_to_local(_shared.call("nearest_open", point) as Vector2i))

## 路网节点数（测试/审计）。
func graph_size() -> int:
	return _nodes.size()
