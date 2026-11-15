extends RefCounted
## ===== 对白、角色面板与HUD共用现行64px角色素材 =====
const W_FRAMES: SpriteFrames = preload("res://resources/animation/squad/w_frames.tres")
const KINGSLAYER_FRAMES: SpriteFrames = preload("res://resources/animation/squad/kingslayer_frames.tres")
const SKULL_FRAMES: SpriteFrames = preload("res://resources/animation/reunion/reunion_skullshatterer_frames.tres")
const SKULL_STANDING: Texture2D = preload("res://resources/texture/squad/skull_standing.png")
const HUD_PORTRAIT_SIZE: int = 32 ## HUD头像框边长

## 正面站姿上半身裁切，保留头饰与肩部；所有UI使用同一现行来源。
static func for_role(role: String) -> Texture2D:
	var frames: SpriteFrames = null
	var texture: Texture2D = null
	match role:
		"w":
			frames = W_FRAMES
		"kingslayer":
			frames = KINGSLAYER_FRAMES
		"skullshatterer", "skull":
			texture = SKULL_STANDING
		_:
			return null
	if texture == null:
		texture = frames.get_frame_texture(&"idle_down", 0)
	var source: Image = texture.get_image()
	var bounds: Rect2i = source.get_used_rect()
	if not bounds.has_area():
		return null
	bounds.size.y = maxi(1, int(ceil(float(bounds.size.y) * 0.55)))
	var portrait: Image = source.get_region(bounds)
	var occupied: Rect2i = portrait.get_used_rect()
	return ImageTexture.create_from_image(portrait.get_region(occupied))

## HUD与角色面板按各自框尺寸缩小，最近邻采样保留像素边缘。
static func hud_portrait(role: String, size: int = HUD_PORTRAIT_SIZE) -> Texture2D:
	var source: Texture2D = for_role(role)
	if source == null:
		return null
	var image: Image = source.get_image().duplicate() as Image
	var longest: int = maxi(image.get_width(), image.get_height())
	if longest > size:
		var factor: float = float(size) / float(longest)
		image.resize(
			maxi(1, int(round(float(image.get_width()) * factor))),
			maxi(1, int(round(float(image.get_height()) * factor))),
			Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(image)