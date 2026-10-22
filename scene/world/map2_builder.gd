## =============================================================================
## map2_builder.gd - 第二张地图程序化铺瓦脚本（挂 map2 场景根 Node2D）
## =============================================================================
## 布局：16列 x 14行，"回字形环廊 + 中央反应堆大厅"（与第一张图的开阔矩形
## 形成对比）。外圈走廊环绕全图，中央大厅通过南北通道连接，视觉上用
## 不同地板瓦片分区（中央大厅 = 镶框地板，外围 = 素面地板）。
## 边界一圈墙防止玩家走出；墙/地板 atlas 均来自 game.tscn 同一图集。
##
## @tool：编辑器打开 map2.tscn 时同样执行铺瓦，可直接预览地图布局
##        （保存场景后瓦片数据会固化进 .tscn，运行时幂等重建）。
## =============================================================================
@tool
extends Node2D

## 地板层（GroundTileMapLayer，可通行导航瓦片，source 0）
@export var ground_layer_path: NodePath = NodePath("GroundTileMapLayer")

## 装饰层（OverLayTileMapLayer，红门/动态瓦片，source 1）
@export var overlay_layer_path: NodePath = NodePath("OverLayTileMapLayer")

## 网格尺寸（注意：LAYOUT 共 15 行，含顶部与底部边界，行数必须一致）
const MAP_COLS: int = 16
const MAP_ROWS: int = 15

## 红门动态瓦片：装饰层 source 1，atlas (0,0)（动态瓦片.png 的 16x32 动画）
const GATE_OVERLAY_SOURCE: int = 1
const GATE_OVERLAY_ATLAS: Vector2i = Vector2i(0, 0)

## 4 个出怪点（红门位置，cell 坐标，与 map2.tscn 的 SpawnPoint1~4 一致）
## 位于 2 格外走廊的四角走廊口
const SPAWN_CELLS: Array[Vector2i] = [
	Vector2i(2, 1),
	Vector2i(13, 1),
	Vector2i(2, 13),
	Vector2i(13, 13),
]

## 地板 atlas 坐标（source 0，可通行导航）
const FLOOR_ATLAS: Vector2i = Vector2i(0, 0)

## 中央大厅差异化地板（镶框地板，同样可通行导航，视觉区分）
const HALL_ATLAS: Vector2i = Vector2i(1, 1)

## 墙体 atlas 坐标（source 0，不可通行碰撞）
const WALL_ATLAS: Vector2i = Vector2i(2, 0)

## 布局模板（16列 x 15行）：
##   # = 墙   . = 地板   H = 大厅(镶框地板)
## 玩家手绘布局 + 8 处断点打通（kimi 验证：原图 4 个不连通区域 + 3 孤岛，
## 打通后闭合外环 + 大厅内网）：(8,1)(10,1)(1,9)(14,5)(14,7)(14,8)(14,9)(6,11)
const LAYOUT: Array[String] = [
	"################",
	"#..............#",
	"#.......#...##.#",
	"#..####...###..#",
	"#..#H#.#...##..#",
	"#.###..###..##.#",
	"#.###.#HH#..##.#",
	"#.###.###H.##..#",
	"#.##H.H###.##.#",
	"#.##..HH######.#",
	"#.###..#...##H.#",
	"#..###...####..#",
	"#.#....##....#.#",
	"#.........#....#",
	"################",
]

## 地板层节点引用
@onready var _ground: TileMapLayer = get_node(ground_layer_path)

## 装饰层节点引用（可选）
@onready var _overlay: TileMapLayer = get_node_or_null(overlay_layer_path)


## _ready：清空地板层 → 按布局铺瓦 → 铺红门 → 打印摘要
func _ready() -> void:
	if _ground == null:
		push_error("[map2_builder] GroundTileMapLayer 未找到，请检查 ground_layer_path")
		return

	# 尊重编辑器里保存的地图设计：瓦片层已有数据（用户手绘/保存过）则不重铺
	if not _ground.get_used_cells().is_empty():
		print("[map2_builder] 检测到已保存的瓦片数据，跳过重铺（保留设计）")
		return

	_ground.clear()

	_paint_floor_and_walls()
	_paint_spawn_gates()

	print("[map2_builder] 第二张地图铺设完成：%d列 x %d行（%dx%d 像素）" % [MAP_COLS, MAP_ROWS, MAP_COLS * 16, MAP_ROWS * 16])


## 在 4 个出怪点铺设红门（动态瓦片，样式同第一张图的出怪口）
func _paint_spawn_gates() -> void:
	if _overlay == null:
		push_warning("[map2_builder] OverLayTileMapLayer 未找到，跳过红门装饰")
		return
	_overlay.clear()
	for cell in SPAWN_CELLS:
		_overlay.set_cell(cell, GATE_OVERLAY_SOURCE, GATE_OVERLAY_ATLAS)
	print("[map2_builder] 出怪点红门已铺设：%d 处" % SPAWN_CELLS.size())


## 按布局模板铺地板与墙
func _paint_floor_and_walls() -> void:
	var row: int = 0
	while row < MAP_ROWS:
		var line: String = LAYOUT[row]
		var col: int = 0
		while col < MAP_COLS and col < line.length():
			var ch: String = line[col]
			var coords: Vector2i = Vector2i(col, row)
			if ch == "#":
				_ground.set_cell(coords, 0, WALL_ATLAS)
			elif ch == "H":
				# 大厅（镶框地板，可通行导航，视觉区分）
				_ground.set_cell(coords, 0, HALL_ATLAS)
			else:
				# 素面地板（可通行导航）
				_ground.set_cell(coords, 0, FLOOR_ATLAS)
			col = col + 1
		row = row + 1
