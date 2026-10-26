## ===== 第五层地面材质过渡：按已保存的地面瓦片现算衔接边缘 =====
## 优先级 沙地 > 石板 > 路面 > 钢板：高优先级材质沿交界向低优先级格子蔓延出不规则边缘（来自该材质自身像素）。
## 每种来源材质一层 TileMapLayer，叠在 GroundTileMapLayer 之上、动态装饰之下；无碰撞、无寻路，
## 只读地面瓦片计算，手工改过的场景重新进房即自动跟上，场景里不另存一份过渡数据。
## 编辑器里由 addons/floor5_blend_preview 插件调用同一个 build() 预览，故为 @tool。
@tool
extends RefCounted

const BLEND_SOURCE: int = 2 ## floor5_tileset.tres 的过渡图集。
const SOURCES: Array[String] = ["sand", "stone", "road"] ## 过渡图集材质顺序（与打包器 BLEND_MATERIALS 一致）。
const VARIANTS: int = 3 ## 每种形状3个边缘起伏变体（各变体端点同深，任意相邻都能接上），按格哈希挑选。
const PRIORITY: Dictionary = {"sand": 4, "stone": 3, "road": 2, "steel": 1}
const OFFSETS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
	Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1)] ## N E S W NE SE SW NW -> 位 1..128。

## 在房间地面上方建立过渡层；返回实际铺下的过渡格数（测试与审计用）。
static func build(room: Node) -> int:
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null or ground.tile_set == null or ground.tile_set.get_source_count() <= BLEND_SOURCE:
		return 0
	var materials: Dictionary = {}
	for cell: Vector2i in ground.get_used_cells():
		var material: String = material_of(ground, cell)
		if not material.is_empty():
			materials[cell] = material
	var columns: Dictionary = mask_columns()
	var placed: int = 0
	var index: int = ground.get_index()
	for row: int in range(SOURCES.size() - 1, -1, -1):
		var source_material: String = SOURCES[row]
		var layer: TileMapLayer = TileMapLayer.new()
		layer.name = "GroundBlend_" + source_material
		layer.tile_set = ground.tile_set
		layer.collision_enabled = false
		layer.navigation_enabled = false
		for cell: Variant in materials:
			var own: String = str(materials[cell])
			if int(PRIORITY[own]) >= int(PRIORITY[source_material]):
				continue
			var mask: int = 0
			for bit: int in range(8):
				if str(materials.get((cell as Vector2i) + OFFSETS[bit], "")) == source_material:
					mask |= 1 << bit
			mask = canonical(mask)
			if mask == 0:
				continue
			var at: Vector2i = cell as Vector2i
			var variant: int = absi(at.x * 73856093 ^ at.y * 19349663) % VARIANTS
			layer.set_cell(at, BLEND_SOURCE, Vector2i(int(columns[mask]), row * VARIANTS + variant))
			placed += 1
		room.add_child(layer)
		room.move_child(layer, index + 1)
	return placed

## 地面格的材质；墙、甲板与空格返回空串（不参与过渡）。
static func material_of(ground: TileMapLayer, cell: Vector2i) -> String:
	if ground.get_cell_source_id(cell) != 0:
		return ""
	var coords: Vector2i = ground.get_cell_atlas_coords(cell)
	match coords.y:
		0, 1:
			return "sand"
		2:
			return "stone"
		3:
			return "steel"
		7:
			return "road"
		8:
			return ["", "", "", "", "sand", "stone", "steel", "road"][coords.x] as String
	return ""

## 斜角只在相邻两个正交方向都不是同材质时才计入（与打包器口径一致）。
static func canonical(mask: int) -> int:
	var result: int = mask & 15
	for entry: Array in [[16, 1, 2], [32, 4, 2], [64, 4, 8], [128, 1, 8]]:
		if mask & int(entry[0]) and not (mask & int(entry[1])) and not (mask & int(entry[2])):
			result |= int(entry[0])
	return result

## 47 种规范邻接形状 -> 图集列（升序，与打包器 blend_masks() 相同）。
static func mask_columns() -> Dictionary:
	var unique: Dictionary = {}
	for mask: int in range(256):
		unique[canonical(mask)] = true
	var sorted: Array = unique.keys()
	sorted.sort()
	var result: Dictionary = {}
	for column: int in range(sorted.size()):
		result[sorted[column]] = column
	return result
