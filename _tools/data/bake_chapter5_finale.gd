## ===== 第五层终局房一次性烘焙：写出 scene/chapter5/chapter5_finale.tscn =====
## 运行 godot --headless --path . --script res://_tools/data/bake_chapter5_finale.gd
## 保存后的场景是几何与站位的真源，已存在时不覆盖；确需重建时设置环境变量 CHAPTER5_FORCE_BAKE=finale。
extends SceneTree

const SCENE_PATH: String = "res://scene/chapter5/chapter5_finale.tscn"
const MAP_SIZE: Vector2i = Vector2i(64, 22)
const STEEL_FRONT: Array[int] = [0, 1, 2, 3, 7]
const RIM: int = 2 ## 外墙厚度（格）。
const LANE_TOP: int = 7 ## 中央钢板通道上沿（格）。
const LANE_BOTTOM: int = 14 ## 中央钢板通道下沿（格，不含）。
const PILLARS: Array[int] = [16, 30, 44] ## 上下对称的钢柱列。
const PILLAR_DEPTH: int = 3 ## 钢柱伸入房间的格数。
## 道具：贴图名、脚部左上角格。
const PROPS: Array[Array] = [
	["crystal_tall_0", 5, 3], ["crystal_low_1", 9, 4], ["crystal_tall_1", 12, 3], ["ruin_steel_corner", 19, 3],
	["crystal_tall_3", 23, 3], ["crystal_low_2", 27, 4], ["crystal_tall_2", 33, 3], ["crystal_low_3", 36, 4],
	["crystal_tall_0", 40, 3], ["crystal_tall_1", 47, 3], ["ruin_checkpoint", 51, 3], ["crystal_tall_3", 55, 3],
	["crystal_low_0", 59, 4], ["crystal_tall_1", 4, 16], ["crystal_low_2", 8, 17], ["crystal_tall_3", 12, 16],
	["wreck_barricade", 19, 17], ["crystal_tall_0", 23, 16], ["crystal_tall_2", 27, 16], ["crystal_low_1", 33, 17],
	["crystal_tall_1", 36, 16], ["ruin_sandstone_corner", 40, 16], ["wreck_engine", 47, 16], ["crystal_tall_0", 51, 16],
	["crystal_low_3", 55, 17], ["crystal_tall_2", 59, 16], ["crystal_low_0", 14, 6], ["crystal_low_3", 38, 6],
	["crystal_low_2", 26, 14], ["crystal_low_1", 50, 14],
]
## 站位：节点名 -> 脚底像素坐标。
const CAST: Dictionary = {
	"Runner": Vector2(128, 176), "Doctor": Vector2(900, 176), "MishaTaken": Vector2(708, 250),
	"Chen": Vector2(860, 148), "Hoshiguma": Vector2(852, 204), "Exusiai": Vector2(928, 176),
	"Rhodes0": Vector2(892, 238), "Rhodes2": Vector2(930, 126), "Rhodes3": Vector2(936, 226),
	"Police1": Vector2(816, 172), "Police2": Vector2(964, 176),
}

## 等待 autoload 后执行。
func _initialize() -> void:
	_run.call_deferred()

## 已有场景默认不覆盖。
func _run() -> void:
	if FileAccess.file_exists(SCENE_PATH) and OS.get_environment("CHAPTER5_FORCE_BAKE") != "finale":
		print("CHAPTER5_FINALE_BAKE_SKIP saved scene is the source")
		quit(0)
		return
	var root: Node2D = _scene()
	var packed: PackedScene = PackedScene.new()
	packed.pack(root)
	var error: Error = ResourceSaver.save(packed, SCENE_PATH)
	root.free()
	if error != OK:
		push_error("CHAPTER5_FINALE_BAKE_FAIL %d" % error)
		quit(1)
		return
	print("CHAPTER5_FINALE_BAKED")
	quit(0)

## 组装场景：地面瓦片、道具与站位。
func _scene() -> Node2D:
	var root: Node2D = Node2D.new()
	root.name = "Chapter5Finale"
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.set_script(load("res://scene/chapter5/chapter5_finale.gd"))
	root.set("map_size", MAP_SIZE)
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = load("res://resources/floor5_tileset.tres") as TileSet
	_add(root, ground)
	var solid: Dictionary = {}
	for entry: Array in PROPS:
		var foot: Vector2i = _prop_foot(str(entry[0]))
		for x: int in range(foot.x):
			for y: int in range(foot.y):
				solid[Vector2i(int(entry[1]) + x, int(entry[2]) + y)] = true
	for y: int in range(MAP_SIZE.y):
		for x: int in range(MAP_SIZE.x):
			_paint(ground, Vector2i(x, y), solid)
	var props: Node2D = Node2D.new()
	props.name = "Props"
	_add(root, props)
	for index: int in range(PROPS.size()):
		var entry: Array = PROPS[index]
		var prop_name: String = str(entry[0])
		var foot: Vector2i = _prop_foot(prop_name)
		var sprite: Sprite2D = Sprite2D.new()
		sprite.set_script(load("res://scene/chapter5/chapter5_prop.gd"))
		sprite.name = "%s_%d" % [prop_name, index]
		sprite.texture = load("res://resources/texture/floor5/props/%s.png" % prop_name) as Texture2D
		sprite.set("foot_size", Vector2(foot) * 16.0)
		sprite.position = Vector2((float(entry[1]) + float(foot.x) * 0.5) * 16.0, (float(entry[2]) + float(foot.y)) * 16.0)
		_add(props, sprite)
	var cast: Node2D = Node2D.new()
	cast.name = "Cast"
	_add(root, cast)
	for key: String in CAST:
		var marker: Marker2D = Marker2D.new()
		marker.name = key
		marker.position = CAST[key] as Vector2
		_add(cast, marker)
	return root

## 铺一格：外墙与钢柱用钢墙，道具脚部用实体格，其余中央钢板、两侧石板。
func _paint(ground: TileMapLayer, cell: Vector2i, solid: Dictionary) -> void:
	var hash_value: int = absi((cell.x * 73856093) ^ (cell.y * 19349663))
	if _is_wall(cell):
		var south_open: bool = cell.y + 1 < MAP_SIZE.y and not _is_wall(cell + Vector2i.DOWN)
		ground.set_cell(cell, 0, Vector2i(STEEL_FRONT[hash_value % STEEL_FRONT.size()], 5) if south_open else Vector2i(2 + hash_value % 2, 8))
		return
	var lane: bool = cell.y >= LANE_TOP and cell.y < LANE_BOTTOM
	if solid.has(cell):
		ground.set_cell(cell, 0, Vector2i(6 if lane else 5, 8))
	elif lane:
		ground.set_cell(cell, 0, Vector2i([0, 0, 5, 7, 3, 0][hash_value % 6], 3))
	else:
		ground.set_cell(cell, 0, Vector2i(hash_value % 8, 2))

## 外墙与上下对称的钢柱。
func _is_wall(cell: Vector2i) -> bool:
	if cell.x < RIM or cell.y < RIM or cell.x >= MAP_SIZE.x - RIM or cell.y >= MAP_SIZE.y - RIM:
		return true
	for column: int in PILLARS:
		if cell.x >= column and cell.x < column + 2 and (cell.y < RIM + PILLAR_DEPTH or cell.y >= MAP_SIZE.y - RIM - PILLAR_DEPTH):
			return true
	return false

## 道具脚部尺寸（格），与 bake_chapter5_maps.gd 一致。
func _prop_foot(prop_name: String) -> Vector2i:
	if prop_name == "crystal_tall_2":
		return Vector2i(2, 2)
	if prop_name.begins_with("crystal_low") or prop_name == "wreck_barricade":
		return Vector2i(3, 1)
	return Vector2i(3, 2)

## 加入父节点并设 owner，保证被打包进场景。
func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	var root: Node = parent if parent.owner == null else parent.owner
	child.owner = root
