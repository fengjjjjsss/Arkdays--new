## ===== 第五层墙体轮廓与投影：让砂岩/钢墙顶面和相近色的石板、沙地一眼分开 =====
## 只读已保存的地面瓦片现算：墙格朝向可走地面的每条边画一道深色描边，墙南侧地面压一条投影、东侧一条窄投影。
## 静态绘制一次（不每帧重画），叠在材质过渡层之上、角色之下；无碰撞、无寻路。
extends Node2D

const CELL: float = 16.0 ## 瓦片边长（px）。
const INK: Color = Color(0.09, 0.07, 0.05, 0.92) ## 墙沿描边。
const TOP_SHADE: Color = Color(0.10, 0.07, 0.04, 0.22) ## 砂岩墙顶整体压暗，拉开与石板地面的明度差。
const SHADOW_SOUTH: Color = Color(0.0, 0.0, 0.0, 0.30) ## 墙南侧地面投影。
const SHADOW_EAST: Color = Color(0.0, 0.0, 0.0, 0.18) ## 墙东侧地面窄投影。
const EDGE: float = 1.0 ## 描边宽度（px）。
const SOUTH_DEPTH: float = 5.0 ## 南侧投影深度（px）。
const EAST_DEPTH: float = 3.0 ## 东侧投影宽度（px）。

var _rects: Array[Rect2] = [] ## 预先算好的绘制矩形。
var _colors: Array[Color] = [] ## 与 _rects 一一对应的颜色。

## 在房间里建立轮廓层，放在最后一层材质过渡之后；返回描边条数（测试与审计用）。
static func build(room: Node) -> int:
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return 0
	var layer: Node2D = (load("res://scene/chapter5/floor5_wall_edges.gd") as GDScript).new() as Node2D
	layer.name = "WallEdges"
	var edges: int = int(layer.call("compute", ground))
	var index: int = ground.get_index()
	for child: Node in room.get_children():
		if String(child.name).begins_with("GroundBlend_"):
			index = maxi(index, child.get_index())
	room.add_child(layer)
	room.move_child(layer, index + 1)
	return edges

## 墙格：静态图集里的砂岩/钢墙立面行、甲板行与第 8 行前 4 列墙顶（后 4 列是道具脚下的实心地面）。
static func is_wall(ground: TileMapLayer, cell: Vector2i) -> bool:
	if ground.get_cell_source_id(cell) != 0:
		return false
	var coords: Vector2i = ground.get_cell_atlas_coords(cell)
	return coords.y == 4 or coords.y == 5 or coords.y == 6 or (coords.y == 8 and coords.x <= 3)

## 砂岩墙格（立面行 4 或墙顶第 8 行 0/1 列）：只给它压暗，钢墙本来就深。
static func is_sandstone(ground: TileMapLayer, cell: Vector2i) -> bool:
	var coords: Vector2i = ground.get_cell_atlas_coords(cell)
	return coords.y == 4 or (coords.y == 8 and coords.x <= 1)

## 算出全部描边、压暗与投影矩形；返回描边条数。
func compute(ground: TileMapLayer) -> int:
	_rects.clear()
	_colors.clear()
	var walls: Dictionary = {}
	for cell: Vector2i in ground.get_used_cells():
		if is_wall(ground, cell):
			walls[cell] = true
	var edges: int = 0
	for cell: Vector2i in walls:
		var origin: Vector2 = Vector2(cell) * CELL
		if is_sandstone(ground, cell):
			_add(Rect2(origin, Vector2(CELL, CELL)), TOP_SHADE)
		var north: bool = _open(ground, walls, cell + Vector2i.UP)
		var south: bool = _open(ground, walls, cell + Vector2i.DOWN)
		var west: bool = _open(ground, walls, cell + Vector2i.LEFT)
		var east: bool = _open(ground, walls, cell + Vector2i.RIGHT)
		if north:
			_add(Rect2(origin, Vector2(CELL, EDGE)), INK)
			edges += 1
		if south:
			_add(Rect2(origin + Vector2(0.0, CELL - EDGE), Vector2(CELL, EDGE)), INK)
			_add(Rect2(origin + Vector2(0.0, CELL), Vector2(CELL, SOUTH_DEPTH)), SHADOW_SOUTH)
			edges += 1
		if west:
			_add(Rect2(origin, Vector2(EDGE, CELL)), INK)
			edges += 1
		if east:
			_add(Rect2(origin + Vector2(CELL - EDGE, 0.0), Vector2(EDGE, CELL)), INK)
			_add(Rect2(origin + Vector2(CELL, 0.0), Vector2(EAST_DEPTH, CELL)), SHADOW_EAST)
			edges += 1
	queue_redraw()
	return edges

## 邻格是铺了瓦片的非墙地面才算外露边（地图外缘不描）。
func _open(ground: TileMapLayer, walls: Dictionary, cell: Vector2i) -> bool:
	return not walls.has(cell) and ground.get_cell_source_id(cell) != -1

## 记一个矩形。
func _add(rect: Rect2, color: Color) -> void:
	_rects.append(rect)
	_colors.append(color)

## 一次画完；之后不再重画。
func _draw() -> void:
	for index: int in range(_rects.size()):
		draw_rect(_rects[index], _colors[index])
