extends SceneTree
## ===== 四名干员Boss八帧资源验证 =====
var checks: int = 0
var failures: int = 0

## 载入正式资源并验证帧数、方向、循环与帧画布。
func _initialize() -> void:
	for character: String in ["exusiai", "eyjafjalla", "texas", "angelina"]:
		var path: String = "res://resources/animation/operator_bosses/" + character
		var frames: SpriteFrames = load(path + "_frames.tres") as SpriteFrames
		_check(frames != null, character + " resource")
		if frames == null:
			continue
		_check(frames.get_animation_names().size() == 10, character + " 10 actions")
		for action: String in ["idle", "move", "attack", "skill", "down"]:
			for direction: String in ["right", "left"]:
				var key: StringName = StringName(action + "_" + direction)
				_check(frames.get_frame_count(key) == 8, character + " " + key + " eight frames")
				_check(frames.get_animation_loop(key) == (action != "down"), character + " loop")
				for index: int in range(8):
					var texture: Texture2D = frames.get_frame_texture(key, index)
					_check(texture != null and texture.get_size() == Vector2(352, 352), character + " frame")
					if texture != null:
						var pixels: Image = texture.get_image()
						_check(not pixels.is_empty() and pixels.get_used_rect().has_area(), character + " visible")
		var packed: PackedScene = load(path + ".tscn") as PackedScene
		_check(packed != null, character + " scene")
		if packed != null:
			var sprite: AnimatedSprite2D = packed.instantiate() as AnimatedSprite2D
			_check(sprite.offset == Vector2(-176, -263) and not sprite.centered, character + " foot anchor")
			_check(sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, character + " nearest")
			sprite.free()
	print("Operator boss assets: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 累计断言并在错误中标出资源。
func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)