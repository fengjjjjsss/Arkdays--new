## ===== 碎骨像素动作：独立炮管、蓄力蹲身、刺刀与黑焰 =====
extends Node2D

var body_sprite: AnimatedSprite2D
var phase_index: int = 0
var action_name: String = "idle"
var action_progress: float = 0.0
var aim_direction: Vector2 = Vector2.RIGHT
var body_facing: float = 1.0
var flame_clock: float = 0.0
var crouch_amount: float = 0.0
var weapon_angle: float = 0.0
var weapon_lift: float = 0.0
var body_lean: float = 0.0
var running_step: float = 0.0
var slash_trail_radius: float = 38.0
var slash_trail_points: Array[Vector2] = []
var slash_trail_rim: Array[Vector2] = []
var slash_crescent_center_angle: float = 0.0
var slash_crescent_span: float = 0.0
var weapon_muzzle_point: Vector2 = Vector2.ZERO
var weapon_pixel_positions: Array[Vector2] = []
var grenade_flash_active: bool = false
var grenade_projectile_point: Vector2 = Vector2.ZERO

const WEAPON_SCALE: float = 0.85

const GUN_PIXELS: Array[String] = [
	"   #####       #+##     ",
	" ###+++#     ##+s+##    ",
	"##sO+Os###  #s+=++s#    ",
	"#sOoO+O+s###s+==s+#     ",
	"#sO+OoO++s+s+=+=++#     ",
	"##+OO+Os+s+++==s+s#     ",
	" #s+O+s###  ##+s++#     ",
	" ###++##      ##+##     ",
	"  #+s#          ##      ",
	"  ###                   "
]
const GUN_PALETTE: Dictionary = {
	"#": Color("17161d"), "s": Color("45404d"),
	"+": Color("7a707e"), "=": Color("b3a5b1"),
	"O": Color("ac4c2b"), "o": Color("d37942")
}

## 接管原精灵的显示，动画帧与受击闪烁仍由 Enemy 驱动。
func configure(sprite: AnimatedSprite2D) -> void:
	body_sprite = sprite
	body_sprite.scale = Vector2.ONE * (26.0 / 64.0)
	body_sprite.position = Vector2(0.0, 12.0 - 32.0 * body_sprite.scale.y)
	body_sprite.visible = false
	material = body_sprite.material
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 1
	queue_redraw()

## 突击战术安装刺刀，背水一战在身体周围持续燃烧黑焰。
func set_phase(index: int) -> void:
	phase_index = clampi(index, 0, 2)
	_update_pose()
	queue_redraw()

## 由技能状态机传入统一的动作进度和已锁定的攻击方向。
func set_action(action: String, progress: float, direction: Vector2) -> void:
	action_name = action
	action_progress = clampf(progress, 0.0, 1.0)
	if direction.length_squared() > 0.001:
		aim_direction = direction.normalized()
		if absf(aim_direction.x) > 0.05:
			body_facing = -1.0 if aim_direction.x < 0.0 else 1.0
	_update_pose()
	if is_instance_valid(body_sprite):
		body_sprite.visible = action_name == "dead"
	visible = action_name != "dead"
	queue_redraw()

## 空闲时也推进火焰和原身体的行走帧；死亡后显示完整原死亡帧。
func _process(delta: float) -> void:
	flame_clock += delta
	if action_name == "charge":
		_update_pose()
	if not is_instance_valid(body_sprite):
		return
	body_sprite.visible = action_name == "dead"
	visible = action_name != "dead"
	queue_redraw()

## 蓄力以脚底为支点下蹲，抬炮和横扫分别有独立的武器角度。
func _update_pose() -> void:
	crouch_amount = 0.0
	body_lean = 0.0
	running_step = 0.0
	slash_trail_radius = 48.0 if phase_index == 2 else 38.0
	slash_trail_points.clear()
	slash_trail_rim.clear()
	weapon_lift = 0.0
	weapon_angle = aim_direction.angle()
	grenade_flash_active = false
	grenade_projectile_point = Vector2.ZERO
	var turn_sign: float = body_facing
	match action_name:
		"charge_windup":
			crouch_amount = sin(action_progress * PI * 0.5)
			weapon_angle -= turn_sign * 0.22 * action_progress
		"charge":
			body_lean = body_facing * 0.22
			running_step = sin(flame_clock * 31.0)
			weapon_lift = -1.0 - absf(running_step) * 0.5
		"melee_windup":
			crouch_amount = 0.85 * sin(action_progress * PI * 0.5)
			weapon_angle -= turn_sign * 1.15 * action_progress
		"slash":
			var sweep: float = 1.0 - pow(1.0 - action_progress, 2.0)
			weapon_angle += turn_sign * lerpf(-1.15, 1.35, sweep)
			crouch_amount = 0.35 * (1.0 - action_progress)
			_build_slash_trail()
		"grenade_windup":
			weapon_angle = -PI * 0.5
			weapon_lift = -2.0 * sin(action_progress * PI * 0.5)
		"grenade_fire":
			weapon_angle = -PI * 0.5
			weapon_lift = -2.0 * (1.0 - action_progress)
			grenade_flash_active = action_progress <= 0.25

		"shoot_windup":
			weapon_lift = -3.0 * sin(action_progress * PI * 0.5)
			weapon_angle -= turn_sign * 0.32 * action_progress
		"shoot":
			weapon_lift = -3.0 * (1.0 - action_progress)
			weapon_angle -= turn_sign * (0.32 * (1.0 - action_progress) + 0.18 * sin(action_progress * PI))
	var shoulder: Vector2 = Vector2(4.0 * body_facing, 3.0 + crouch_amount * 2.0 + weapon_lift)
	var recoil: float = -1.5 * sin(action_progress * PI) if action_name in ["shoot", "grenade_fire"] else 0.0
	weapon_muzzle_point = _weapon_pixel_position(shoulder, Vector2(15.0 + recoil, 0.0))
	if action_name == "grenade_fire":
		grenade_projectile_point = (weapon_muzzle_point + Vector2.UP * (8.0 * WEAPON_SCALE + action_progress * 20.0)).round()

## 前后黑焰分层，身体和炮管使用相同的一像素色块尺度。
func _draw() -> void:
	if not is_instance_valid(body_sprite) or body_sprite.sprite_frames == null:
		return
	if phase_index == 2:
		_draw_flames(false)
	_draw_body()
	if action_name == "slash":
		_draw_slash_trail()
	_draw_weapon()
	if grenade_flash_active:
		_draw_grenade_flash()
	if phase_index == 2:
		_draw_flames(true)
		draw_set_transform(Vector2.ZERO)

## 只显示头、躯干与腿的 atlas 区域，移除两侧原静态武器。
func _draw_body() -> void:
	var frames: SpriteFrames = body_sprite.sprite_frames
	if not frames.has_animation(body_sprite.animation):
		return
	var frame_index: int = body_sprite.frame
	if action_name == "charge":
		frame_index = int(flame_clock * 12.0) % frames.get_frame_count(body_sprite.animation)
	var atlas_frame: AtlasTexture = frames.get_frame_texture(body_sprite.animation, frame_index) as AtlasTexture
	if atlas_frame == null:
		return
	var body_scale: Vector2 = Vector2(body_facing * (1.0 + 0.035 * crouch_amount), 1.0 - 0.16 * crouch_amount)
	var feet_origin: Vector2 = Vector2(0.0, 12.0)
	draw_set_transform(feet_origin, body_lean, body_scale)
	_draw_body_strip(atlas_frame, Rect2(0.0, 0.0, 32.0, 19.0))
	_draw_body_strip(atlas_frame, Rect2(12.0, 19.0, 12.0, 7.0 if action_name == "charge" else 10.0))
	if action_name == "charge":
		_draw_running_feet()
	# 衔接披风与持枪上臂，避免裁掉旧炮管后出现缺口。
	draw_rect(Rect2(-5.0, -10.0, 4.0, 5.0), Color("24232a"))
	draw_rect(Rect2(-4.0, -10.0, 2.0, 4.0), Color("55505a"))
	draw_rect(Rect2(5.0, -10.0, 3.0, 4.0), Color("29272d"))
	draw_set_transform(Vector2.ZERO)

## 将64px原帧映射到既有32px逻辑坐标，身体与独立炮管保持对齐。
func _draw_body_strip(atlas_frame: AtlasTexture, strip: Rect2) -> void:
	var target: Rect2 = Rect2(strip.position - Vector2(16.0, 28.0), strip.size)
	var ratio: float = 64.0 / 26.0
	var source_origin: Vector2 = Vector2(64.0, 96.0) + (strip.position - Vector2(16.0, 28.0)) * ratio
	var source: Rect2 = Rect2(atlas_frame.region.position + source_origin, strip.size * ratio)
	draw_texture_rect_region(atlas_frame.atlas, target, source)

## 冲刺时双腿错相迈步，保留披风帧并让躯干从脚底前倾。
func _draw_running_feet() -> void:
	for side: int in range(2):
		var stride: float = running_step if side == 0 else -running_step
		var leg_x: float = (-3.0 if side == 0 else 3.0) + roundf(stride * 2.0)
		var leg_y: float = -1.0 - roundf(maxf(stride, 0.0) * 2.0)
		draw_rect(Rect2(leg_x, leg_y - 4.0, 2.0, 4.0), Color("393540"))
		draw_rect(Rect2(leg_x - 1.0, leg_y, 4.0, 2.0), Color("141219"))
		draw_rect(Rect2(leg_x, leg_y, 1.0, 1.0), Color("655760"))

## 炮管按一像素色簇绘制；旋转后每个像素取整，保留锯齿轮廓与杂色。
func _draw_weapon() -> void:
	weapon_pixel_positions.clear()
	var shoulder: Vector2 = Vector2(4.0 * body_facing, 3.0 + crouch_amount * 2.0 + weapon_lift)
	var recoil: float = -1.5 * sin(action_progress * PI) if action_name in ["shoot", "grenade_fire"] else 0.0
	for row: int in range(GUN_PIXELS.size()):
		for column: int in range(GUN_PIXELS[row].length()):
			var glyph: String = GUN_PIXELS[row].substr(column, 1)
			if not GUN_PALETTE.has(glyph):
				continue
			var local_pixel: Vector2 = Vector2(float(column) - 6.0 + recoil, float(row) - 4.0)
			_draw_weapon_pixel(shoulder, local_pixel, GUN_PALETTE[glyph] as Color)
	if phase_index >= 1:
		for pixel: int in range(12):
			var blade_y: float = 4.0 - float(pixel / 4)
			var blade_color: Color = Color("c1b3bf") if pixel % 3 != 1 else Color("756273")
			_draw_weapon_pixel(shoulder, Vector2(8.0 + float(pixel) + recoil, blade_y + 1.0), Color("18121d"))
			_draw_weapon_pixel(shoulder, Vector2(8.0 + float(pixel) + recoil, blade_y), blade_color)
	_draw_weapon_pixel(shoulder, Vector2(-2.0, 5.0), Color("423743"))
	_draw_weapon_pixel(shoulder, Vector2(-1.0, 5.0), Color("6f5a67"))

## 所有动态武器像素落在整坐标，无旋转长方形造成的光滑矢量边缘。
func _draw_weapon_pixel(shoulder: Vector2, local_pixel: Vector2, color: Color) -> void:
	var pixel: Vector2 = _weapon_pixel_position(shoulder, local_pixel)
	weapon_pixel_positions.append(pixel)
	draw_rect(Rect2(pixel, Vector2.ONE), color)

## 炮管、刺刀、炮口与枪尖共用缩放，身体保持原 atlas 大小。
func _weapon_pixel_position(shoulder: Vector2, local_pixel: Vector2) -> Vector2:
	return (shoulder + (local_pixel * WEAPON_SCALE).rotated(weapon_angle)).round()

## 朝天发射仅在动作前段点亮炮口，并显示一枚向上飞离的像素榴弹。
func _draw_grenade_flash() -> void:
	var muzzle: Vector2 = weapon_muzzle_point
	draw_rect(Rect2(muzzle - Vector2(2.0, 1.0), Vector2(4.0, 2.0)), Color("b56535"))
	draw_rect(Rect2(muzzle - Vector2(1.0, 3.0), Vector2(2.0, 4.0)), Color("e1ab6b"))
	draw_rect(Rect2(muzzle - Vector2(3.0, 2.0), Vector2.ONE), Color("a85b34"))
	draw_rect(Rect2(muzzle + Vector2(2.0, -3.0), Vector2.ONE), Color("bc713d"))
	var projectile: Vector2 = grenade_projectile_point
	draw_rect(Rect2(projectile - Vector2(1.0, 3.0), Vector2(2.0, 1.0)), Color("0d0a10"))
	draw_rect(Rect2(projectile - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("0d0a10"))
	draw_rect(Rect2(projectile - Vector2(1.0, 2.0), Vector2(2.0, 3.0)), Color("4a4545"))
	draw_rect(Rect2(projectile - Vector2(1.0, 1.0), Vector2.ONE), Color("9c6949"))
	draw_rect(Rect2(projectile + Vector2(0.0, 2.0), Vector2(1.0, 2.0)), Color("514050"))

## 两个偏移圆相减形成月牙；两尖端收拢、中部饱满且内侧有凹弧。
func _build_slash_trail() -> void:
	if action_progress <= 0.05 or action_progress >= 0.95:
		return
	var sweep: float = 1.0 - pow(1.0 - action_progress, 2.0)
	var current_angle: float = aim_direction.angle() + body_facing * lerpf(-1.15, 1.35, sweep)
	slash_crescent_span = minf(1.8, sweep * 2.5)
	slash_crescent_center_angle = current_angle - body_facing * slash_crescent_span * 0.5
	var offset: float = slash_trail_radius * 0.9
	var cut_center: Vector2 = -Vector2.RIGHT.rotated(slash_crescent_center_angle) * offset
	var cut_radius_squared: float = slash_trail_radius * slash_trail_radius + offset * offset + 2.0 * slash_trail_radius * offset * cos(slash_crescent_span * 0.5)
	var filled: Dictionary = {}
	var bound: int = int(ceilf(slash_trail_radius))
	for y: int in range(-bound, bound + 1):
		for x: int in range(-bound, bound + 1):
			var pixel: Vector2 = Vector2(float(x), float(y))
			var sample: Vector2 = pixel + Vector2(0.5, 0.5)
			if sample.length_squared() <= slash_trail_radius * slash_trail_radius and (sample - cut_center).length_squared() >= cut_radius_squared:
				slash_trail_points.append(pixel)
				filled[Vector2i(x, y)] = true
	for point: Vector2 in slash_trail_points:
		var coord: Vector2i = Vector2i(point)
		if not filled.has(coord + Vector2i.LEFT) or not filled.has(coord + Vector2i.RIGHT) or not filled.has(coord + Vector2i.UP) or not filled.has(coord + Vector2i.DOWN):
			slash_trail_rim.append(point)

## 月牙逐像素填黑，仅轮廓内侧一圈紫边；枪尖短残影同步武器新尺寸。
func _draw_slash_trail() -> void:
	for pixel: Vector2 in slash_trail_points:
		draw_rect(Rect2(pixel, Vector2.ONE), Color("09070d"))
	for pixel: Vector2 in slash_trail_rim:
		draw_rect(Rect2(pixel, Vector2.ONE), Color("433248"))
	var shoulder: Vector2 = Vector2(4.0 * body_facing, 3.0 + crouch_amount * 2.0)
	for ghost: int in range(4):
		var ghost_angle: float = weapon_angle - body_facing * float(ghost) * 0.14
		var tip: Vector2 = (shoulder + (Vector2(19.0, 3.0) * WEAPON_SCALE).rotated(ghost_angle)).round()
		draw_rect(Rect2(tip - Vector2.ONE, Vector2(3.0, 3.0)), Color("433248"))
		draw_rect(Rect2(tip, Vector2.ONE), Color("09070d"))

## 八束错相位黑焰沿身体环绕，暗紫边缘让黑火在废城地砖上可辨。
func _draw_flames(front: bool) -> void:
	for index: int in range(8):
		var angle: float = float(index) * TAU / 8.0 + flame_clock * 0.55
		var front_flame: bool = sin(angle) >= 0.0
		if front_flame != front:
			continue
		var foot: Vector2 = Vector2(roundf(cos(angle) * 15.0), roundf(5.0 + sin(angle) * 6.0))
		var beat: int = int(flame_clock * 9.0 + float(index) * 2.0) % 4
		var height: float = 7.0 + float(beat)
		var tip_shift: float = -1.0 if beat % 2 == 0 else 1.0
		draw_rect(Rect2(foot.x - 2.0, foot.y - 4.0, 5.0, 4.0), Color("49374f"))
		draw_rect(Rect2(foot.x - 1.0, foot.y - height + 2.0, 4.0, height - 3.0), Color("49374f"))
		draw_rect(Rect2(foot.x + tip_shift, foot.y - height - 1.0, 2.0, 5.0), Color("49374f"))
		draw_rect(Rect2(foot.x - 1.0, foot.y - 3.0, 3.0, 3.0), Color("0d0b11"))
		draw_rect(Rect2(foot.x, foot.y - height + 3.0, 2.0, height - 4.0), Color("0d0b11"))
		draw_rect(Rect2(foot.x + tip_shift, foot.y - height, 1.0, 4.0), Color("08070b"))
		draw_rect(Rect2(foot.x - tip_shift * 2.0, foot.y - 5.0 - float(beat), 1.0, 3.0), Color("302339"))
