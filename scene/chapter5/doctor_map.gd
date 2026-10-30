## ===== 博士地图图：把房间路线网络抽象成带权道路图，供博士部署按走路距离、沿路插点与来向选点 =====
## 节点与边直接取自 RouteNetwork（折线顶点、交叉点、接驳点）；路外点先直线接到最近路段投影，再走路网最短路。
## 用途：落点按道路距离筛掉“直线近、绕路远”的点；拦截与伏击沿真实道路插点；包围与侧翼要求从不同路段接近；
## 收缩防线与伏击按道路距离找下一扇门。房间没有路线网络时全部退化为直线几何，行为与旧版一致。
extends RefCounted
class_name DoctorMap

const ROUTE_NETWORK_PATH: String = "res://scene/world/route_network.gd" ## 房间路线网络导航；运行时加载，免得纯逻辑引用本类时提前编译敌人与自动加载依赖。
const CACHE_GRID: float = 8.0 ## 路径缓存与来向键的取整（像素）。
const KEY_MIN: float = 4.0 ## 来向取终点前第一个离终点超过此距离的路网点。

var router: RefCounted = null ## 房间共享的路线网络（无网络时为空）。
var _cache: Dictionary = {} ## 起止取整键 -> 道路折线；每轮决策清空。

## 绑定房间路线网络；返回是否可用。
func setup(room: Node2D) -> bool:
	router = null
	if room != null:
		router = (load(ROUTE_NETWORK_PATH) as Script).call("network_for_room", room) as RefCounted
	return ready()

## 路网图可用。
func ready() -> bool:
	return router != null and int(router.call("graph_size")) > 0

## 每轮决策开始时清缓存（动态目标每轮都会变）。
func clear_cache() -> void:
	_cache.clear()

## a 到 b 的道路折线，首点为 a、末点为 b；路网不可用时只有两端。
func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	var key: String = "%d,%d>%d,%d" % [roundi(a.x / CACHE_GRID), roundi(a.y / CACHE_GRID), roundi(b.x / CACHE_GRID), roundi(b.y / CACHE_GRID)]
	if _cache.has(key):
		return _cache[key] as PackedVector2Array
	var points: PackedVector2Array = PackedVector2Array([a])
	if ready():
		points.append_array(router.call("road_points", a, b) as PackedVector2Array)
	points.append(b)
	_cache[key] = points
	return points

## 走路距离：接上路网 + 路网最短路 + 离开路网；无网络时为直线距离。
func road_distance(a: Vector2, b: Vector2) -> float:
	if not a.is_finite() or not b.is_finite():
		return INF
	var points: PackedVector2Array = route(a, b)
	var total: float = 0.0
	for index: int in range(points.size() - 1):
		total += points[index].distance_to(points[index + 1])
	return total

## 沿 a 到 b 的道路走到全长 t（0..1）处的点；无网络时为直线插值。
func point_along(a: Vector2, b: Vector2, t: float) -> Vector2:
	if not a.is_finite() or not b.is_finite():
		return Vector2(INF, INF)
	var points: PackedVector2Array = route(a, b)
	var left: float = road_distance(a, b) * clampf(t, 0.0, 1.0)
	for index: int in range(points.size() - 1):
		var length: float = points[index].distance_to(points[index + 1])
		if left <= length or index == points.size() - 2:
			return points[index].lerp(points[index + 1], clampf(left / length, 0.0, 1.0) if length > 0.0 else 0.0)
		left -= length
	return b

## 来向键：从 from 沿道路到 target 时，抵达前经过的最后一个路网点（取整）；键不同即从不同路段接近。
func approach_key(from: Vector2, target: Vector2) -> String:
	var points: PackedVector2Array = route(from, target)
	for index: int in range(points.size() - 2, -1, -1):
		if points[index].distance_to(target) > KEY_MIN:
			return "%d,%d" % [roundi(points[index].x / CACHE_GRID), roundi(points[index].y / CACHE_GRID)]
	return "direct"

## 候选点中走路距离最近的一个下标；都不可达时为 -1。
func nearest(from: Vector2, points: Array[Vector2]) -> int:
	var best: int = -1
	var best_distance: float = INF
	for index: int in range(points.size()):
		var distance: float = road_distance(from, points[index])
		if distance < best_distance:
			best_distance = distance
			best = index
	return best
