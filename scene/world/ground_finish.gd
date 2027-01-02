## ===== 地面像素变化与墙脚投影：只读瓦片，房间就绪后生成每格一个纹素的遮罩 =====
extends RefCounted

const SURFACE: Shader = preload("res://scene/effects/shaders/ground_finish.gdshader")
const WALLS: Script = preload("res://scene/chapter5/floor5_wall_edges.gd")
const TILE: int = 16 ## 正式地图共用的世界像素格。

## 等待铺图、真门替换和第五层过渡完成。材质只属于当前地面，不改共享图集。
static func install(room: Node) -> void:
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null or ground.tile_set == null or ground.material != null:
		return
	var bounds: Rect2i = ground.get_used_rect()
	if not bounds.has_area() or ground.tile_set.tile_size != Vector2i(TILE, TILE):
		return
	var surface: ShaderMaterial = ShaderMaterial.new()
	surface.shader = SURFACE
	surface.set_shader_parameter("cell_mask", ImageTexture.create_from_image(_mask(room, ground, bounds)))
	surface.set_shader_parameter("origin", ground.to_global(Vector2(bounds.position * TILE)))
	var marker: Node2D = room.get_node_or_null("Checkpoints/counter") as Node2D
	var tier: String = RoomPresentation.tier_for_destination(room.scene_file_path)
	if marker != null and tier in ["shop", "reward", "start"]:
		surface.set_shader_parameter("lit", true)
		surface.set_shader_parameter("lamp", marker.global_position)
	ground.material = surface

## 静态障碍只看瓦片碰撞。第五层专用墙沿已有投影，深井没有凸起，两者都不再投影。
static func _mask(room: Node, ground: TileMapLayer, bounds: Rect2i) -> Image:
	var mask: Image = Image.create(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	var blockers: Dictionary[Vector2i, bool] = {}
	var walls: Dictionary[Vector2i, int] = {}
	var has_edges: bool = room.has_node("WallEdges")
	var cells: Array[Vector2i] = ground.get_used_cells()
	for cell: Vector2i in cells:
		if _solid(ground, cell):
			var tile: Vector2i = ground.get_cell_atlas_coords(cell)
			var sheet: String = _sheet(ground, cell)
			var pit: bool = (sheet == "tiles_dynamic.png" and tile == Vector2i(0, 4)) or (sheet == "lungmen_static.png" and tile == Vector2i(3, 1))
			var separate_shadow: bool = has_edges and WALLS.is_wall(ground, cell)
			# 高台的落影跟随节点销毁，不把阴影烘进地面。
			blockers[cell] = not pit and not separate_shadow and sheet != "platform_tiles.png"
			if not pit:
				var relief: int = _wall_profile(sheet, tile)
				if relief > 0:
					walls[cell] = relief
	var details: TileMapLayer = room.get_node_or_null("DynamicMapDetails") as TileMapLayer
	if details != null and details.tile_set != null and details.collision_enabled:
		for cell: Vector2i in details.get_used_cells():
			if _solid(details, cell):
				var at: Vector2i = ground.local_to_map(ground.to_local(details.to_global(details.map_to_local(cell))))
				blockers[at] = true
	# 墙格与地面互斥，复用同一张遮罩。连续墙段的共边不画外沿。
	for cell: Vector2i in walls:
		var exposed: int = 0
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			exposed = exposed * 2 + int(not walls.has(cell + direction))
		mask.set_pixelv(cell - bounds.position, Color8(walls[cell], exposed, hash(cell) & 255, 0))
	for cell: Vector2i in cells:
		if blockers.has(cell):
			continue
		var flags: int = 0
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			flags = flags * 2 + int(blockers.get(cell + direction, false))
		var seed_value: int = hash(cell)
		var mirror: int = _variation(ground, cell, seed_value)
		mask.set_pixelv(cell - bounds.position, Color8(mirror, flags, (seed_value >> 8) & 255, 255))
	return mask

## 平铺砌块需要完整立面，已有立绘的护栏、箱体和第五层工事只加强棱边。
static func _wall_profile(sheet: String, tile: Vector2i) -> int:
	match sheet:
		"tiles_basic.png", "chernobog_tiles.png":
			return 1
		"tiles_dynamic.png", "lungmen_static.png":
			return 2
		"wasteland_tiles.png":
			return 2 if tile.y == 1 or tile.x in [2, 3, 5] else 0
		"wasteland_static.png":
			return 2 if tile.y < 8 or tile.x <= 3 else 0
	return 0

## 兼容飞行和地面独立碰撞层。
static func _solid(layer: TileMapLayer, cell: Vector2i) -> bool:
	var data: TileData = layer.get_cell_tile_data(cell)
	if data != null:
		for index: int in layer.tile_set.get_physics_layers_count():
			if data.get_collision_polygons_count(index) > 0:
				return true
	return false

## 从实际图集辨认材质，同一来源在不同章节可能使用不同的 source ID。
static func _sheet(ground: TileMapLayer, cell: Vector2i) -> String:
	var atlas: TileSetAtlasSource = ground.tile_set.get_source(ground.get_cell_source_id(cell)) as TileSetAtlasSource
	return atlas.texture.resource_path.get_file() if atlas != null and atlas.texture != null else ""

## 只翻转素面砖内部。车辙、警示、通电格、道路和拼接边缘保持原方向。
static func _variation(ground: TileMapLayer, cell: Vector2i, seed_value: int) -> int:
	if ground.get_cell_alternative_tile(cell) != 0:
		return 0
	var tile: Vector2i = ground.get_cell_atlas_coords(cell)
	var sheet: String = _sheet(ground, cell)
	# 两种独立裂砖额外允许转置、局部褪色，低三位编码方向，第四位标识裂纹。
	if (sheet == "tiles_basic.png" and tile == Vector2i(1, 1)) or (sheet == "lungmen_static.png" and tile == Vector2i(2, 0)):
		return 8 | (seed_value & 7)
	var plain: bool = false
	match sheet:
		"tiles_basic.png":
			plain = tile in [Vector2i(0, 0), Vector2i(1, 2)]
		"chernobog_tiles.png":
			plain = tile in [Vector2i(0, 0), Vector2i(3, 0), Vector2i(0, 3)]
		"wasteland_tiles.png":
			plain = tile.y == 0 and tile.x <= 4
		"lungmen_static.png":
			plain = tile.y == 0 and tile.x <= 1
		"wasteland_static.png":
			plain = tile.y == 0
	if not plain:
		return 0
	# 高位区分硬质地面的擦痕和沙地的风纹，不改变原始图案方向。
	var wear: int = 32 if sheet in ["wasteland_tiles.png", "wasteland_static.png"] else 16
	return wear | (seed_value & 3)
