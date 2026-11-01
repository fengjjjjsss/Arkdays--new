## =============================================================================
## level_builder.gd - 通用程序化铺瓦脚本（挂地图场景根 Node2D）
## =============================================================================
## 所有关卡共用一个 builder：在 Inspector 里填布局模板（layout 数组，
## 每行一个字符串：'#'=墙 '. '=素面地板 'H'=大厅镶框地板）与红门位置
## （spawn_cells），运行时/编辑器自动铺瓦。不再需要每张图写独立脚本。
## @tool：编辑器打开场景即可预览；保存后瓦片固化进 .tscn。
## =============================================================================
@tool
extends Node2D

## 地板层（GroundTileMapLayer，source 0）；builder 挂在场景根，层是根的直接子节点
@export var ground_layer_path: NodePath = NodePath("../GroundTileMapLayer")

## 装饰层（OverLayTileMapLayer，红门 source 1）
@export var overlay_layer_path: NodePath = NodePath("../OverLayTileMapLayer")

## 布局模板：每行一个字符串，字符含义：#=墙  .=地板  H=大厅
@export var layout: Array[String] = []

## 红门（出怪点）cell 坐标列表
@export var spawn_cells: Array[Vector2i] = []

## 地板 atlas 坐标（source 0，可通行导航）
const FLOOR_ATLAS: Vector2i = Vector2i(0, 0)

## 大厅镶框地板（source 0，可通行导航，视觉区分）
const HALL_ATLAS: Vector2i = Vector2i(1, 1)

## 墙体 atlas 坐标（source 0，不可通行碰撞）
const WALL_ATLAS: Vector2i = Vector2i(2, 0)

## 红门动态瓦片：装饰层 source 1，atlas (0,0)
const GATE_OVERLAY_SOURCE: int = 1
const GATE_OVERLAY_ATLAS: Vector2i = Vector2i(0, 0)

@onready var _ground: TileMapLayer = get_node_or_null(ground_layer_path) as TileMapLayer
@onready var _overlay: TileMapLayer = get_node_or_null(overlay_layer_path) as TileMapLayer


func _ready() -> void:
	if _ground == null:
		push_error("[LevelBuilder] GroundTileMapLayer 未找到，请检查 ground_layer_path")
		return
	# 尊重编辑器里保存的地图设计：瓦片层已有数据（用户手绘/保存过）则不重铺
	if not _ground.get_used_cells().is_empty():
		print("[LevelBuilder] 检测到已保存的瓦片数据，跳过重铺（保留设计）")
		return
	_paint_floor_and_walls()
	_paint_spawn_gates()
	var cols: int = 0
	for line in layout:
		cols = maxi(cols, line.length())
	print("[LevelBuilder] 地图铺设完成：%d列 x %d行（%dx%d 像素）" % [cols, layout.size(), cols * 16, layout.size() * 16])


## 按布局模板铺地板与墙
func _paint_floor_and_walls() -> void:
	var row: int = 0
	while row < layout.size():
		var line: String = layout[row]
		var col: int = 0
		while col < line.length():
			var ch: String = line[col]
			var coords: Vector2i = Vector2i(col, row)
			if ch == "#":
				_ground.set_cell(coords, 0, WALL_ATLAS)
			elif ch == "H":
				_ground.set_cell(coords, 0, HALL_ATLAS)
			else:
				_ground.set_cell(coords, 0, FLOOR_ATLAS)
			col = col + 1
		row = row + 1


## 在出怪点铺设红门（动态瓦片）
func _paint_spawn_gates() -> void:
	if _overlay == null:
		push_warning("[LevelBuilder] OverLayTileMapLayer 未找到，跳过红门")
		return
	_overlay.clear()
	for cell in spawn_cells:
		_overlay.set_cell(cell, GATE_OVERLAY_SOURCE, GATE_OVERLAY_ATLAS)
