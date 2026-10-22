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
@export var build_wide_navigation: bool = true ## Disable when no wide-body enemies use it.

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

## 宽路导航地图 RID（SHELLED 大体型专用：1 格窄路不可走；无效 = 未构建）
var wide_navigation_map: RID = RID()
var _wide_region: RID = RID() ## Owned server region released with its level.


func _ready() -> void:
	if _ground == null:
		push_error("[LevelBuilder] GroundTileMapLayer 未找到，请检查 ground_layer_path")
		return
	# Paint new maps before constructing navigation; saved maps stay untouched.
	if _ground.get_used_cells().is_empty():
		_paint_floor_and_walls()
		_paint_spawn_gates()
	if build_wide_navigation:
		_build_wide_navigation()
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


## 构建宽路导航（SHELLED 大体型专用）：1 格窄路格从导航剔除，生成独立导航图
func _build_wide_navigation() -> void:
	if _ground == null:
		return
	var poly: NavigationPolygon = NavigationPolygon.new()
	var verts: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for cell in _ground.get_used_cells():
		if _is_narrow_cell(cell):
			continue
		var base: int = verts.size()
		var ox: float = cell.x * 16.0
		var oy: float = cell.y * 16.0
		verts.append(Vector2(ox, oy))
		verts.append(Vector2(ox + 16, oy))
		verts.append(Vector2(ox + 16, oy + 16))
		verts.append(Vector2(ox, oy + 16))
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base + 3)
	if verts.is_empty():
		return
	poly.vertices = verts
	poly.add_polygon(indices)
	# 独立导航图 + region（纯 API，不创建节点——NavigationRegion2D 节点会在编辑器/调试视图
	# 显示为大片蓝色导航区域，糊满画面）
	var wide_map: RID = NavigationServer2D.map_create()
	NavigationServer2D.map_set_active(wide_map, true)
	var region_rid: RID = NavigationServer2D.region_create()
	NavigationServer2D.region_set_navigation_polygon(region_rid, poly)
	NavigationServer2D.region_set_map(region_rid, wide_map)
	wide_navigation_map = wide_map
	_wide_region = region_rid


## Release server-owned RIDs when switching rooms or closing editor previews.
func _exit_tree() -> void:
	if _wide_region.is_valid():
		NavigationServer2D.free_rid(_wide_region)
	if wide_navigation_map.is_valid():
		NavigationServer2D.free_rid(wide_navigation_map)
	_wide_region = RID()
	wide_navigation_map = RID()


## 1 格窄路判定：该格左右都是墙 或 上下都是墙（通道宽度 = 1 格）
func _is_narrow_cell(cell: Vector2i) -> bool:
	var left_right: bool = _is_wall_cell(cell + Vector2i.LEFT) and _is_wall_cell(cell + Vector2i.RIGHT)
	var up_down: bool = _is_wall_cell(cell + Vector2i.UP) and _is_wall_cell(cell + Vector2i.DOWN)
	return left_right or up_down


## 墙格判定：无格（地图外）或瓦片带物理碰撞
func _is_wall_cell(cell: Vector2i) -> bool:
	var src: int = _ground.get_cell_source_id(cell)
	if src == -1:
		return true
	var td: TileData = _ground.get_cell_tile_data(cell)
	return td != null and td.get_collision_polygons_count(0) > 0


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
