## ===== 可玩碎骨：黑兜帽四向步行与独立枪口 =====
extends "res://scene/actors/skullshatterer_visual.gd"

const HEAD_SCALE: float = 1.08 ## 头部单独放大8%，脚底与身体体型保持不变。
const SLEEVE_LENGTH_SCALE: float = 0.80 ## 袖片以肩线为锚压短20%。
const ACTOR_BODY_SCALE: float = 0.9 ## 以脚底为锚点缩小身体。
var weapon_scale_factor: float = 0.85 ## 在Boss炮管尺寸上再缩小15%。
var weapon_visible: bool = true ## 终局抱弹时收起炮管。
var locomotion_facing: StringName = &"down" ## 身体方向独立于枪弹瞄准。
var locomotion_moving: bool = false ## 步相只使用Actor驱动的原动画帧。
var idle_bob: float = 0.0 ## 原地1px上下蹦动，身体与武器同步。
var idle_ribbon_sway: float = 0.0 ## 背面待机也轻摆飘带。
var _idle_motion_clock: float = 0.0
var _hood_source_image: Image = null ## 只读取原atlas，帽子取色在绘制层变黑。

## 后视兜帽顶部收拢、两侧圆顺；红帽檐露在开口两侧，披风连续盖到臀部。
const BACK_PIXELS: Array[String] = [
	"       ####       ",
	"     ###ss###     ",
	"    ##s+ssss##    ",
	"   ##ss+sssss##   ",
	"   #sss+ssssss#   ",
	"   #rssssssssr#   ",
	"   #RssssssssR#   ",
	"   #RssssssssR#   ",
	"    #rssssssr#    ",
	"    ##ssssss##    ",
	"   ##ss####ss##   ",
	"   #ssssddssss#   ",
	"   #ss+ssss+ss#   ",
	"   #ss+ssss+ss#   ",
	"   #s+ssddss+s#   ",
	"   #s+ssddss+s#   ",
	"   #ssssddssss#   ",
	"   #+sssddsss+#   ",
	"  ##ssssddssss##  ",
	"   ###### #####   "
]

const BACK_PALETTE: Dictionary = {
	"#": Color("08080b"), "s": Color("17171c"), "+": Color("222228"),
	"d": Color("101014"), "R": Color("e22b27"), "r": Color("8d2025")
}

## 保留Boss的隐藏原Sprite和受伤shader，缓存原帧以便只压暗帽子像素。
func configure(sprite: AnimatedSprite2D) -> void:
	super.configure(sprite)
	sprite.scale *= ACTOR_BODY_SCALE
	sprite.position = Vector2(0.0, 12.0 - 32.0 * sprite.scale.y)
	var frames: SpriteFrames = sprite.sprite_frames
	if frames != null and frames.has_animation(&"move"):
		var source_frame: AtlasTexture = frames.get_frame_texture(&"move", 0) as AtlasTexture
		if source_frame != null and source_frame.atlas != null:
			_hood_source_image = source_frame.atlas.get_image()
	_update_pose()

## Actor传入四向身体朝向；WASD步相不由枪口方向改变。
func set_locomotion(facing: StringName, moving: bool) -> void:
	if facing in [&"up", &"down", &"left", &"right"]:
		locomotion_facing = facing
	locomotion_moving = moving
	queue_redraw()

## 原地使用0.8秒像素蹦动，背部飘带继续轻摆；跑动与朝天动作恢复基准。
func _process(delta: float) -> void:
	super._process(delta)
	var idle: bool = not locomotion_moving and action_name in ["idle", "shoot"]
	_idle_motion_clock = fmod(_idle_motion_clock + delta, 0.8) if idle else 0.0
	idle_bob = roundf(sin(_idle_motion_clock * TAU / 0.8)) if idle else 0.0
	idle_ribbon_sway = roundf(sin(_idle_motion_clock * TAU / 0.8)) if idle else 0.0
	_update_pose()
	queue_redraw()

## 保留Boss的朝天炮口动作，枪口实际方向统一使用Actor传入的set_action方向。
func _draw() -> void:
	if not is_instance_valid(body_sprite) or body_sprite.sprite_frames == null:
		return
	if phase_index == 2:
		_draw_actor_flames(false)
	var weapon_behind: bool = locomotion_facing == &"up" and sin(weapon_angle) < -0.1
	if weapon_behind and weapon_visible:
		_draw_weapon()
	_draw_body()
	if not weapon_behind and weapon_visible:
		_draw_weapon()
	if grenade_flash_active:
		_draw_grenade_flash()
	if phase_index == 2:
		_draw_actor_flames(true)
	draw_set_transform(Vector2.ZERO)

## 上行只保留原腿部帧并画黑色背面，前侧身保留原脸与服装。
func _draw_body() -> void:
	var frames: SpriteFrames = body_sprite.sprite_frames
	if not frames.has_animation(body_sprite.animation):
		return
	var atlas_frame: AtlasTexture = frames.get_frame_texture(body_sprite.animation, body_sprite.frame) as AtlasTexture
	if atlas_frame == null:
		return
	var facing_sign: float = -1.0 if locomotion_facing == &"left" else 1.0
	var side_width: float = 0.88 if locomotion_facing in [&"left", &"right"] else 1.0
	var body_scale: Vector2 = Vector2(facing_sign * side_width * ACTOR_BODY_SCALE, ACTOR_BODY_SCALE)
	body_scale.y *= 1.0 - 0.16 * crouch_amount
	draw_set_transform(Vector2(0.0, 12.0 + idle_bob), 0.0, body_scale)
	if locomotion_facing == &"up":
		_draw_body_strip(atlas_frame, Rect2(12.0, 19.0, 12.0, 10.0))
		_draw_short_sleeves(atlas_frame, body_scale)
		_draw_back_cloak()
	else:
		_draw_body_strip(atlas_frame, Rect2(12.0, 14.0, 11.0, 15.0))
		_draw_short_sleeves(atlas_frame, body_scale)
		var head_anchor: Vector2 = Vector2(0.0, -14.0)
		draw_set_transform(Vector2(0.0, 12.0 + idle_bob) + head_anchor * body_scale * (1.0 - HEAD_SCALE), 0.0, body_scale * HEAD_SCALE)
		_draw_body_strip(atlas_frame, Rect2(0.0, 0.0, 32.0, 14.0))
		_draw_black_hood(atlas_frame)
		draw_set_transform(Vector2(0.0, 12.0 + idle_bob), 0.0, body_scale)
		draw_rect(Rect2(-5.0, -10.0, 4.0, 5.0), Color("1b1c1e"))
		draw_rect(Rect2(-4.0, -10.0, 1.0, 4.0), Color("303236"))
		draw_rect(Rect2(5.0, -10.0, 3.0, 4.0), Color("242427"))
	draw_set_transform(Vector2.ZERO)

## 同源袖片在四向均显示，以肩线为锚压短，背面再由披风覆盖内侧接缝。
func _draw_short_sleeves(atlas_frame: AtlasTexture, body_scale: Vector2) -> void:
	var shoulder_y: float = -14.0
	var sleeve_scale: Vector2 = body_scale * Vector2(1.0, SLEEVE_LENGTH_SCALE)
	var offset: Vector2 = Vector2(0.0, shoulder_y * body_scale.y * (1.0 - SLEEVE_LENGTH_SCALE))
	draw_set_transform(Vector2(0.0, 12.0 + idle_bob) + offset, 0.0, sleeve_scale)
	_draw_body_strip(atlas_frame, Rect2(0.0, 14.0, 12.0, 15.0))
	_draw_body_strip(atlas_frame, Rect2(23.0, 14.0, 9.0, 15.0))
	draw_set_transform(Vector2(0.0, 12.0 + idle_bob), 0.0, body_scale)

## 原兜帽只压暗中性布料像素，红橙脸部、白色眼睛和面罩保持原atlas。
func _draw_black_hood(atlas_frame: AtlasTexture) -> void:
	if _hood_source_image == null:
		return
	var origin: Vector2i = Vector2i(atlas_frame.region.position)
	for y: int in range(5, 18):
		for x: int in range(7, 21):
			if y >= 11 and x >= 14:
				continue
			var ratio: float = 64.0 / 26.0
			var sample: Vector2i = Vector2i((Vector2(64.0, 96.0) + (Vector2(float(x) + 0.5, float(y) + 0.5) - Vector2(16.0, 28.0)) * ratio).floor())
			var source: Color = _hood_source_image.get_pixel(origin.x + sample.x, origin.y + sample.y)
			if source.a < 0.5 or source.r > 0.65 or absf(source.r - source.g) > 0.07 or absf(source.b - source.r) > 0.08:
				continue
			var shade: float = (source.r + source.g + source.b) / 3.0 * 0.37
			var cloth: Color = Color(shade * 0.92, shade * 0.97, shade, source.a)
			draw_rect(Rect2(Vector2(float(x) - 16.0, float(y) - 28.0), Vector2.ONE), cloth)

## 披风覆盖肩背直到臀部，下摆随步相轻摆；红色仅作为兜帽开口包边。
func _draw_back_cloak() -> void:
	var sway: float = idle_ribbon_sway
	if locomotion_moving:
		sway = -1.0 if body_sprite.frame == 1 else (1.0 if body_sprite.frame == 3 else 0.0)
	for row: int in range(BACK_PIXELS.size()):
		for column: int in range(BACK_PIXELS[row].length()):
			var glyph: String = BACK_PIXELS[row].substr(column, 1)
			if BACK_PALETTE.has(glyph):
				var offset: float = sway if row >= 17 else 0.0
				var pixel: Vector2 = Vector2(float(column) - 9.0 + offset, float(row) - 24.0)
				var pixel_size: Vector2 = Vector2.ONE
				if row < 10:
					pixel = Vector2(pixel.x * 1.20, -15.0 + (pixel.y + 15.0) * 1.20)
					pixel_size *= 1.20
				draw_rect(Rect2(pixel, pixel_size), BACK_PALETTE[glyph] as Color)

	_draw_back_ribbon(sway)

## 一条红飘带固定在左肩，竖垂至背部下缘，末端随行走轻摆。
func _draw_back_ribbon(sway: float) -> void:
	for row: int in range(9):
		var drift: float = sway if row >= 6 else 0.0
		var origin: Vector2 = Vector2(-3.0 + drift, -14.0 + float(row))
		draw_rect(Rect2(origin, Vector2.ONE), BACK_PALETTE["R"] as Color)
		draw_rect(Rect2(origin + Vector2.RIGHT, Vector2.ONE), BACK_PALETTE["r"] as Color)

## 炮管缩放与身体共享脚底锚点，Boss自身WEAPON_SCALE不变。
func _weapon_pixel_position(shoulder: Vector2, local_pixel: Vector2) -> Vector2:
	var grip_pixel: Vector2 = local_pixel
	if aim_direction.x < -0.05 and action_name not in ["grenade_windup", "grenade_fire"]:
		grip_pixel.y = -grip_pixel.y
	var pixel: Vector2 = shoulder + (grip_pixel * WEAPON_SCALE * weapon_scale_factor).rotated(weapon_angle)
	var feet_origin: Vector2 = Vector2(0.0, 12.0)
	return (feet_origin + (pixel - feet_origin) * ACTOR_BODY_SCALE + Vector2(0.0, idle_bob)).round()

## 强化黑焰沿用Boss像素，只随可玩身体共同缩小。
func _draw_actor_flames(front: bool) -> void:
	draw_set_transform(Vector2(0.0, 12.0 * (1.0 - ACTOR_BODY_SCALE) + idle_bob), 0.0, Vector2.ONE * ACTOR_BODY_SCALE)
	_draw_flames(front)
	draw_set_transform(Vector2.ZERO)
