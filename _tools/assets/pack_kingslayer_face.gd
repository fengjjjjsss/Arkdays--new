extends SceneTree

## ===== 只裁切和打包ImageGen编辑后的头部，不程序绘制人物 =====
func _initialize() -> void:
	var original: Image = Image.load_from_file("res://resources/texture/squad/kingslayer.png")
	var edited: Image = Image.load_from_file("res://resources/texture/squad/kingslayer_front_edit.png")
	original.get_region(Rect2i(0, 0, 32, 32)).save_png("res://art_source/references/squad/kingslayer_front_edit_base.png")
	original.convert(Image.FORMAT_RGBA8)
	edited.convert(Image.FORMAT_RGBA8)
	var head: Image = edited.get_region(Rect2i(7, 5, 18, 15))
	for index: int in range(8):
		var cell: Rect2i = Rect2i(index * 32, 0, 32, 32)
		var bounds: Rect2i = original.get_region(cell).get_used_rect()
		var origin: Vector2i = Vector2i(index * 32, bounds.position.y)
		original.fill_rect(Rect2i(origin + Vector2i(6, 0), Vector2i(20, 15)), Color(0.0, 0.0, 0.0, 0.0))
		original.blit_rect(head, Rect2i(Vector2i.ZERO, head.get_size()), origin + Vector2i(7, 0))
	var error: Error = original.save_png("res://resources/texture/squad/kingslayer_face_fixed.png")
	if error != OK:
		push_error("KINGSLAYER_FACE_PACK_FAIL")
		quit(1)
		return
	print("KINGSLAYER_FACE_PACK_PASS")
	quit(0)
