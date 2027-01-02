## ===== 地表材质回归：负坐标、投影方向、素材方向与地面数据隔离 =====
extends "res://_tools/tests/support/test_harness.gd"

## 根节点和渲染服务就绪后再建小地图。
func _initialize() -> void:
	_run.call_deferred()

## 复用真实第二层瓦片，空格、砖墙与道路用固定格位，避免依赖地图美术调整。
func _run() -> void:
	var finish: Script = load("res://scene/world/ground_finish.gd")
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(96, 80)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var room: Node2D = Node2D.new()
	viewport.add_child(room)
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ground.tile_set = load("res://resources/floor2_tileset.tres")
	ground.position = Vector2(32, 32)
	room.add_child(ground)
	for x: int in range(-2, 4):
		for y: int in range(-2, 3):
			ground.set_cell(Vector2i(x, y), 1, Vector2i.ZERO)
	ground.set_cell(Vector2i(0, -1), 1, Vector2i(2, 0))
	ground.set_cell(Vector2i(2, 0), 1, Vector2i(1, 0))
	ground.set_cell(Vector2i(-1, -1), 1, Vector2i(2, 0))
	ground.erase_cell(Vector2i(3, 1))
	var first: Image = finish.call("_mask", room, ground, ground.get_used_rect())
	var second: Image = finish.call("_mask", room, ground, ground.get_used_rect())
	check(first.get_data() == second.get_data(), "same map yields identical wear")
	check(first.get_pixel(2, 1).a8 == 0 and first.get_pixel(5, 3).a8 == 0, "wall and empty space excluded")
	check(first.get_pixel(2, 2).g8 == 1 and first.get_pixel(3, 1).g8 == 2, "south and east shadows")
	check(first.get_pixel(4, 2).r8 == 0, "road lines keep their direction")
	check((first.get_pixel(2, 2).r8 & 16) != 0, "plain paving gets hard surface wear")
	check(first.get_pixel(2, 1).r8 == 1 and first.get_pixel(2, 1).g8 == 13, "east block excludes shared west edge")
	check(first.get_pixel(1, 1).g8 == 7, "west block excludes shared east edge")
	_check_decks()
	_check_pit(finish, room)
	var original: Image = null
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		original = viewport.get_texture().get_image()
	var saved: PackedByteArray = ground.tile_map_data.duplicate()
	finish.call("install", room)
	var surface: Material = ground.material
	finish.call("install", room)
	check(surface is ShaderMaterial and ground.material == surface, "one local surface despite multiple exits")
	check(saved == ground.tile_map_data, "geometry and alternative tiles unchanged")
	if original != null:
		await RenderingServer.frame_post_draw
		var shaded: Image = viewport.get_texture().get_image()
		check(shaded.get_pixel(40, 32).get_luminance() < original.get_pixel(40, 32).get_luminance() * 0.8, "GPU contact shadow")
		check(shaded.get_pixel(40, 17).get_luminance() > original.get_pixel(40, 17).get_luminance(), "GPU raised cap")
		check(shaded.get_pixel(40, 27).get_luminance() < shaded.get_pixel(40, 26).get_luminance() * 0.7, "GPU fascia below cap")
	else:
		print("SKIP ground GPU pixels")
	viewport.queue_free()
	await process_frame
	print("GROUND_FINISH checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

## 台面尺寸与脚点一致。新版警戒线留出独立立面，在两种尺寸下都保留四角状态灯。
func _check_decks() -> void:
	var platform: Script = load("res://scene/world/tactical_platform.gd")
	for width: int in [24, 32]:
		var size: Vector2i = Vector2i(width, width)
		var deck: Image = platform.deck_image(size)
		var h: int = width * 3 / 4
		check(deck.get_size() == size, "deck bounds")
		for x: int in [1, width - 3]:
			for y: int in [1, h - 3]:
				check(deck.get_pixel(x, y).to_html(false) == "70d9cf", "deck lamps")
		check(deck.get_pixel(2, h) != deck.get_pixel(8, h), "front supports")
		check(deck.get_pixel(9, h + 2) != deck.get_pixel(9, h + 3), "recessed slats")
		if width == 32:
			var preview: Image = load("res://resources/texture/floor5/platform_preview.png").get_image()
			preview.convert(Image.FORMAT_RGBA8)
			check(preview.get_data() == deck.get_data(), "editor preview matches runtime deck")

## 地井不投影，邻接设备依旧保持凸起。
func _check_pit(finish: Script, room: Node) -> void:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.tile_set = load("res://resources/floor4_tileset.tres")
	layer.set_cell(Vector2i.ZERO, 0, Vector2i(3, 1))
	layer.set_cell(Vector2i.RIGHT, 0, Vector2i(2, 1))
	layer.set_cell(Vector2i.DOWN, 0, Vector2i.ZERO)
	var mask: Image = finish.call("_mask", room, layer, layer.get_used_rect())
	check(mask.get_pixel(0, 0) == Color(0, 0, 0, 0) and mask.get_pixel(0, 1).g8 == 0, "recessed shaft stays flat")
	check(mask.get_pixel(1, 0).r8 == 2, "equipment keeps original face")
	layer.free()
