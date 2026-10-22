extends SceneTree
## ===== 忠实复制用户确认的最终原图，不生成预览图 =====
func _initialize() -> void:
	var source_path: String = "res://art_source/references/squad/kingslayer_portrait_hair_chin_source.png"
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(source_path)
	var target: FileAccess = FileAccess.open("res://resources/texture/squad/kingslayer_portrait.png",FileAccess.WRITE)
	if target == null or bytes.is_empty():
		push_error("PORTRAIT_PACK_FAIL")
		quit(1)
		return
	target.store_buffer(bytes)
	target.close()
	print("PORTRAIT_PACK_PASS")
	quit(0)
