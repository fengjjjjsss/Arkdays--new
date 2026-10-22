## ===== 第四章动作资源实加载与帧区域审计 =====
extends SceneTree
var _checks: int = 0 ## 已执行的资源断言数。
var _failures: int = 0 ## 任何缺帧/越界/空帧均失败。
var _records: Array[Dictionary] = [] ## 每动作的实读区域与不透明范围。
## 自动加载初始化后审计，避免污染角色编译上下文。
func _initialize() -> void:
	_run.call_deferred()
## 错误带资源与动作位置，便于定位错误裁切。
func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("CHAPTER4_ANIMATION_RESOURCE_FAIL: " + message)
## 读取目录里所有现行动作，包括发色变体与两种Boss召唤特效。
func _run() -> void:
	var paths: Array[String] = []
	for file: String in DirAccess.get_files_at("res://resources/animation/floor4"):
		if file.ends_with(".tres") and file != "floor4_tileset.tres":
			paths.append("res://resources/animation/floor4/" + file)
	for path: String in [
		"res://resources/animation/squad/kingslayer_frames.tres",
		"res://resources/animation/squad/w_frames.tres",
		"res://resources/animation/reunion/reunion_skullshatterer_frames.tres",
		"res://resources/animation/reunion/reunion_soldier_frames.tres",
		"res://resources/animation/drone/enemy_drone_yaoguai_frames.tres",
		"res://resources/animation/drone/enemy_drone_weilong_frames.tres"]:
		paths.append(path)
	paths.sort()
	var resources_checked: int = 0
	var frames_checked: int = 0
	for path: String in paths:
		var frames: SpriteFrames = load(path) as SpriteFrames
		if frames == null:
			continue
		resources_checked += 1
		for animation: StringName in frames.get_animation_names():
			var count: int = frames.get_frame_count(animation)
			var speed: float = frames.get_animation_speed(animation)
			_check(count > 0 and speed > 0.0, path + " " + str(animation) + " nonempty / positive fps")
			var regions: Array[Dictionary] = []
			for index: int in range(count):
				frames_checked += 1
				var texture: Texture2D = frames.get_frame_texture(animation, index)
				_check(texture != null, path + " texture " + str(index))
				if texture == null:
					continue
				var image: Image = texture.get_image()
				_check(image != null and not image.is_empty(), path + " readable " + str(index))
				if image == null or image.is_empty():
					continue
				var bounds: Rect2i = image.get_used_rect()
				_check(bounds.has_area(), path + " nontransparent frame " + str(index))
				_check(frames.get_frame_duration(animation, index) > 0.0, path + " positive duration " + str(index))
				var region: Rect2 = Rect2(Vector2.ZERO, texture.get_size())
				if texture is AtlasTexture:
					var atlas: AtlasTexture = texture as AtlasTexture
					region = atlas.region
					_check(atlas.atlas != null and Rect2(Vector2.ZERO, atlas.atlas.get_size()).encloses(region), path + " atlas encloses " + str(index))
				regions.append({"index":index, "region":[region.position.x,region.position.y,region.size.x,region.size.y], "occupied":[bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y], "duration":frames.get_frame_duration(animation,index)})
			_records.append({"resource":path,"animation":str(animation),"fps":speed,"loop":frames.get_animation_loop(animation),"frames":regions})
	_check_helicopter()
	_check_tiles()
	DirAccess.make_dir_recursive_absolute("D:/myproject/_artifacts/chapter4_animation_review")
	var report: FileAccess = FileAccess.open("D:/myproject/_artifacts/chapter4_animation_review/resource_regions.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"resources":resources_checked,"frames":frames_checked,"checks":_checks,"failures":_failures,"animations":_records}, "\t"))
	report.close()
	print("CHAPTER4_ANIMATION_RESOURCE_RESULT resources=%d frames=%d checks=%d failures=%d" % [resources_checked,frames_checked,_checks,_failures])
	quit(1 if _failures > 0 else 0)
## 纹理密度提高后，保持直升机世界宽度，枪口对齐高清源最后一帧实体孔。
func _check_helicopter() -> void:
	var config: Resource = load("res://resources/enemies/common/chapter4_helicopter.tres")
	var frames: SpriteFrames = config.get("enemy_frames") as SpriteFrames
	var scale_value: float = float(config.get("visual_scale"))
	var width: float = 0.0
	for index: int in range(frames.get_frame_count(&"idle")):
		var texture: Texture2D = frames.get_frame_texture(&"idle", index)
		width = maxf(width, float(texture.get_image().get_used_rect().size.x) * scale_value)
	_check(absf(width - 52.25) <= 0.25, "helicopter reviewed idle silhouette is52.25px including rotor")
	var texture: Texture2D = frames.get_frame_texture(&"attack", frames.get_frame_count(&"attack") - 1)
	var anchor: Vector2 = config.get("projectile_anchor")
	var offset: Vector2 = config.get("visual_offset")
	var point: Vector2 = (anchor - texture.get_size() * 0.5 + offset) * scale_value
	_check(point.distance_to(Vector2(-13.75, -6.0)) < 0.01, "helicopter aligns with reviewed native muzzle (137,228)")

## 动态瓦片四组四帧逐区域读取，包含帧顺序与越界检查。
func _check_tiles() -> void:
	var tileset: TileSet = load("res://resources/floor4_tileset.tres") as TileSet
	var static_source: TileSetAtlasSource = tileset.get_source(0) as TileSetAtlasSource
	var dynamic_source: TileSetAtlasSource = tileset.get_source(1) as TileSetAtlasSource
	_check(static_source.get_tiles_count() == 16, "floor4 static tiles count=16")
	_check(dynamic_source.get_tiles_count() == 4, "floor4 animated groups count=4")
	for row: int in range(4):
		var point: Vector2i = Vector2i(0,row)
		_check(dynamic_source.get_tile_animation_frames_count(point) == 4, "tile group has four frames " + str(row))
		for index: int in range(4):
			var region: Rect2i = dynamic_source.get_tile_texture_region(point,index)
			_check(Rect2i(Vector2i.ZERO,Vector2i(dynamic_source.texture.get_size())).encloses(region), "tile frame region enclosed " + str(row) + "/" + str(index))
			_check(dynamic_source.texture.get_image().get_region(region).get_used_rect().has_area(), "tile frame readable " + str(row) + "/" + str(index))
