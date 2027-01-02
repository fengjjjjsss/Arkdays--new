## ===== 碎骨共用美术：身体、独立榴弹炮、刺刀与黑焰 =====
extends Node2D

var body_sprite: AnimatedSprite2D
var phase_index: int = 0
var action_name: String = "idle"
var action_progress: float = 0.0
var aim_direction: Vector2 = Vector2.RIGHT
var body_facing: float = 1.0
var locomotion_facing: StringName = &"down"
var locomotion_moving: bool = false
var weapon_visible: bool = true
var weapon_scale_factor: float = 1.0
var flame_clock: float = 0.0
var crouch_amount: float = 0.0
var weapon_angle: float = 0.0
var weapon_lift: float = 0.0
var body_lean: float = 0.0
var slash_trail_radius: float = 38.0
var slash_crescent_center_angle: float = 0.0
var slash_crescent_span: float = 0.0
var weapon_muzzle_point: Vector2 = Vector2.ZERO
var grenade_flash_active: bool = false
var grenade_projectile_point: Vector2 = Vector2.ZERO

const BODY_HEIGHT_TEXELS: float = 288.0
const BODY_SCALE: float = 26.0 / BODY_HEIGHT_TEXELS
const BODY_FEET: Vector2 = Vector2(0.0, 12.0)
const ATLAS_FEET: Vector2 = Vector2(192.0, 320.0)
const TORSO_SCALE: float = 0.88 ## 保留原握点坐标系，供炮托、枪口与刺刀共用。
const LAUNCHER: Texture2D = preload("res://resources/texture/squad/skull_launcher.png")
const LAUNCHER_LAYOUT_SIZE: Vector2 = Vector2(92.0, 29.0)
const LAUNCHER_SCALE: float = 0.216 ## 缩小炮身，完整贴图与握点、炮口共用此倍率。
const LAUNCHER_GRIP: Vector2 = Vector2(52.0, 23.0)
const FRONT_STOCK_OFFSET: Vector2 = Vector2(-0.55, -0.35) ## 正面炮托轻移到手套左上。
const LAUNCHER_STOCK: Vector2 = Vector2(2.3, 18.0) ## 正面平持时，披肩下的后手托住炮托。
const LAUNCHER_MUZZLE: Vector2 = Vector2(75.0, 13.0)
const LAUNCHER_TIP: Vector2 = Vector2(91.0, 20.0)

## 由绘制层显示身体；倒地时交回Sprite，以便沿用受伤着色和结束信号。
func configure(sprite: AnimatedSprite2D) -> void:
	body_sprite = sprite
	body_sprite.scale = Vector2.ONE * BODY_SCALE
	_align_body_sprite()
	body_sprite.visible = false
	material = body_sprite.material
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 1
	queue_redraw()

## 隐藏的原Sprite在倒地时接管显示，使用同一脚锚对齐地面。
func _align_body_sprite() -> void:
	var frame: Texture2D = body_sprite.sprite_frames.get_frame_texture(&"idle_down", 0)
	var centered_feet: Vector2 = ATLAS_FEET - frame.get_size() * 0.5
	body_sprite.position = BODY_FEET - centered_feet * body_sprite.scale

## 封面以角色的实际站立高度计算显示倍率。
func body_world_height() -> float:
	return body_sprite.scale.y * BODY_HEIGHT_TEXELS

## 身体方向与枪口方向分别取自步态和瞄准动作。
func set_locomotion(facing: StringName, moving: bool) -> void:
	locomotion_facing = facing
	locomotion_moving = moving

## 背水一战在身体周围持续燃烧黑焰。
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
		body_sprite.flip_h = locomotion_facing == &"left"
	visible = action_name != "dead"
	queue_redraw()

## 推进黑焰与冲刺动作，倒地后显示新倒地帧。
func _process(delta: float) -> void:
	flame_clock += delta
	if action_name == "charge":
		_update_pose()
	if not is_instance_valid(body_sprite):
		return
	body_sprite.visible = action_name == "dead"
	visible = action_name != "dead"
	queue_redraw()

## 冲刺蓄力以脚底为支点下蹲，近战前摇与横扫只转动武器。
func _update_pose() -> void:
	crouch_amount = 0.0
	body_lean = 0.0
	slash_trail_radius = 48.0 if phase_index == 2 else 38.0
	weapon_lift = 0.0
	weapon_angle = aim_direction.angle()
	grenade_flash_active = false
	grenade_projectile_point = Vector2.ZERO
	var turn_sign: float = body_facing
	match action_name:
		"idle":
			weapon_angle = _carry_angle()
		"charge_windup":
			crouch_amount = sin(action_progress * PI * 0.5)
			weapon_angle -= turn_sign * 0.22 * action_progress
		"charge":
			body_lean = body_facing * 0.22
			weapon_lift = -1.0 - absf(sin(flame_clock * 31.0)) * 0.5
		"melee_windup":
			weapon_angle -= turn_sign * 1.15 * action_progress
		"slash":
			var sweep: float = 1.0 - pow(1.0 - action_progress, 2.0)
			weapon_angle += turn_sign * lerpf(-1.15, 1.35, sweep)
			_build_slash_trail()
		"grenade_windup":
			var start_angle: float = -PI if _carry_angle() == PI else 0.0
			weapon_angle = lerpf(start_angle, -PI * 0.5, smoothstep(0.0, 1.0, action_progress))
		"grenade_fire":
			weapon_angle = -PI * 0.5
			grenade_flash_active = action_progress <= 0.25

		"shoot_windup":
			weapon_lift = -3.0 * sin(action_progress * PI * 0.5)
			weapon_angle -= turn_sign * 0.32 * action_progress
		"shoot":
			weapon_lift = -3.0 * (1.0 - action_progress)
			weapon_angle -= turn_sign * (0.32 * (1.0 - action_progress) + 0.18 * sin(action_progress * PI))
	weapon_muzzle_point = _launcher_point(LAUNCHER_MUZZLE)
	if action_name == "grenade_fire":
		grenade_projectile_point = (weapon_muzzle_point + Vector2.UP * (7.0 + action_progress * 20.0)).round()

## 正面让后手盖住炮托，背面让披风遮住炮身。
func _draw() -> void:
	if not is_instance_valid(body_sprite) or body_sprite.sprite_frames == null:
		return
	if phase_index == 2:
		_draw_aura(false)
	var separate_weapon: bool = weapon_visible and not _uses_carry_frame()
	var weapon_behind: bool = locomotion_facing == &"up" and (action_name == "idle" or _uses_grenade_stock() or sin(weapon_angle) < -0.1)
	if separate_weapon and weapon_behind:
		_draw_weapon()
	_draw_body()
	if action_name == "slash":
		_draw_slash_trail()
	if separate_weapon and not weapon_behind:
		_draw_weapon()
		if _holds_stock():
			_draw_stock_hand()
	if weapon_visible and grenade_flash_active:
		_draw_grenade_flash()
	if phase_index == 2:
		_draw_aura(true)

## 平持使用带炮原画；瞄准、抬炮、近战和终局抱弹切回同角度的空手底图。
func _uses_carry_frame() -> bool:
	return weapon_visible and action_name == "idle" and locomotion_facing != &"up"

## 正向用五点钟稿，左右共用侧身稿并在绘制时翻转。换枪保留当前步相。
func _body_frame() -> AtlasTexture:
	var frames: SpriteFrames = body_sprite.sprite_frames
	var direction: StringName = &"right" if locomotion_facing == &"left" else locomotion_facing
	var prefix: String = "move_" if locomotion_moving else "idle_"
	if _uses_carry_frame():
		prefix = "walk_" if locomotion_moving else "carry_"
	var animation: StringName = StringName(prefix + String(direction))
	var index: int = body_sprite.frame if locomotion_moving else 0
	if action_name == "charge":
		index = int(flame_clock * 10.0)
	return frames.get_frame_texture(animation, index % frames.get_frame_count(animation)) as AtlasTexture

## 蓄力和冲刺以脚底为原点，所有动作显示完整身体帧。
func _draw_body() -> void:
	var frame: AtlasTexture = _body_frame()
	var pixel_size: float = body_sprite.scale.x
	draw_set_transform(_body_origin(), body_lean, _body_transform_scale())
	draw_texture_rect_region(frame.atlas, Rect2(-ATLAS_FEET * pixel_size, frame.region.size * pixel_size), frame.region)
	draw_set_transform(Vector2.ZERO)

## 重绘披肩下的手套，避免炮托盖住本来托炮的那只手。
func _draw_stock_hand() -> void:
	var frame: AtlasTexture = _body_frame()
	var pixel_size: float = body_sprite.scale.x
	var hand_size: Vector2 = Vector2(1.9, 2.2) * TORSO_SCALE
	var body_scale: Vector2 = _body_transform_scale()
	var mirror: Vector2 = Vector2(signf(body_scale.x), 1.0)
	var origin: Vector2 = _body_origin() + Vector2(0.0, weapon_lift)
	var hand: Vector2 = (_launcher_hand() - origin).rotated(-body_lean) * mirror
	var hand_rect: Rect2 = Rect2(hand - hand_size * 0.5, hand_size)
	var body_pixel_size: Vector2 = body_scale.abs() * pixel_size
	var source_origin: Vector2 = ATLAS_FEET + hand_rect.position / body_pixel_size
	var source: Rect2 = Rect2(frame.region.position + source_origin, hand_rect.size / body_pixel_size)
	draw_set_transform(origin, body_lean, mirror)
	draw_texture_rect_region(frame.atlas, hand_rect, source)
	draw_set_transform(Vector2.ZERO)

## 身体、握点和黑焰共用脚锚。
func _body_origin() -> Vector2:
	return BODY_FEET

## 转身镜像，冲刺蓄力时以脚底为轴下蹲。
func _body_transform_scale() -> Vector2:
	var mirror: float = -1.0 if locomotion_facing == &"left" else 1.0
	var height: float = 1.0 - 0.16 * crouch_amount
	if locomotion_moving and action_name != "charge" and is_instance_valid(body_sprite):
		# 四步相里每次落脚压低一个逻辑像素，提膝时恢复，脚线始终不动。
		var phase: float = float(body_sprite.frame) + body_sprite.frame_progress
		height -= (1.0 + cos(phase * PI)) / 128.0
	return Vector2(mirror * (1.0 + 0.035 * crouch_amount), height)

## 握点落在各方向的前手上，和身体一起蹲伏、前倾。
func _launcher_hand() -> Vector2:
	var hand: Vector2 = Vector2(3.2, -7.2)
	if _holds_stock():
		# 正面用披肩下、位于画面左侧的后手托炮。
		hand = Vector2(-3.0, -8.2)
	elif locomotion_facing == &"up":
		hand = Vector2(-5.4, -8.7)
	elif locomotion_moving:
		hand = Vector2(4.3, -9.1)
	var body_ratio: float = body_sprite.scale.x / BODY_SCALE if is_instance_valid(body_sprite) else 1.0
	var offset: Vector2 = (hand * TORSO_SCALE * _body_transform_scale() * body_ratio).rotated(body_lean)
	return _body_origin() + offset + Vector2(0.0, weapon_lift)

## 枪口朝左时沿武器的局部纵轴翻转，枪托与刺刀保持正确上下关系。
func _launcher_flip() -> Vector2:
	var mirror: bool = _carry_angle() == PI if action_name == "idle" or _uses_grenade_stock() else aim_direction.x < -0.05
	return Vector2(1.0, -1.0 if mirror else 1.0)

## 待机与抬炮前摇共用水平起始方向。
func _carry_angle() -> float:
	return PI if locomotion_facing in [&"up", &"left"] else 0.0

## 朝天开炮时炮尾始终贴手，枪口绕炮尾抬起。
func _uses_grenade_stock() -> bool:
	return action_name in ["grenade_windup", "grenade_fire"]

## 正面平持和朝天开炮都由披肩下的后手托住炮尾。
func _holds_stock() -> bool:
	return locomotion_facing == &"down" and (action_name == "idle" or _uses_grenade_stock())

## 将炮身起伏绑定到真实步相，脚步交替时炮管继续保持水平。
func _carry_sway() -> Vector2:
	if action_name != "idle" or not locomotion_moving or not is_instance_valid(body_sprite):
		return Vector2.ZERO
	var count: int = body_sprite.sprite_frames.get_frame_count(body_sprite.animation)
	var phase: float = TAU * (float(body_sprite.frame) + body_sprite.frame_progress) / maxi(count, 1)
	return Vector2(0.2 * sin(phase) * cos(weapon_angle), 0.2 * cos(phase * 2.0))

## 后坐、步相和炮口使用同一个位置。
func _launcher_origin() -> Vector2:
	var hand: Vector2 = _launcher_hand()
	if _holds_stock():
		var mirror: float = -1.0 if locomotion_facing == &"left" else 1.0
		hand += FRONT_STOCK_OFFSET * Vector2(mirror, 1.0)
	if action_name == "idle":
		return hand + _carry_sway()
	var recoil: float = -1.5 * sin(action_progress * PI) if action_name in ["shoot", "grenade_fire"] else 0.0
	return (hand + Vector2(recoil, 0.0).rotated(weapon_angle)).round()

## 贴图尺寸与锚点同步缩放，供米莎共用。
static func launcher_rect(size_factor: float, pivot: Vector2 = LAUNCHER_GRIP) -> Rect2:
	var pixel_size: float = LAUNCHER_SCALE * size_factor
	return Rect2(-pivot * pixel_size, LAUNCHER_LAYOUT_SIZE * pixel_size)

## 返回纹理位置相对于握把的世界坐标。
static func launcher_offset(texture_point: Vector2, size_factor: float, pivot: Vector2 = LAUNCHER_GRIP) -> Vector2:
	return (texture_point - pivot) * (LAUNCHER_SCALE * size_factor)

## 把武器局部世界坐标变换到身体节点。
func _weapon_pixel_position(shoulder: Vector2, local_pixel: Vector2) -> Vector2:
	return (shoulder + (local_pixel * _launcher_flip()).rotated(weapon_angle)).round()

## 绘制、炮口与刀尖使用相同的纹理转轴。
func _launcher_pivot() -> Vector2:
	return LAUNCHER_STOCK if _holds_stock() or _uses_grenade_stock() else LAUNCHER_GRIP

## 把实际炮口或刀尖变换到身体节点。
func _launcher_point(texture_point: Vector2) -> Vector2:
	return _weapon_pixel_position(_launcher_origin(), launcher_offset(texture_point, weapon_scale_factor, _launcher_pivot()))

## 独立炮身随姿势旋转，主手手套覆盖握把。
func _draw_weapon() -> void:
	var origin: Vector2 = _launcher_origin()
	draw_set_transform(origin, weapon_angle, _launcher_flip())
	draw_texture_rect(LAUNCHER, launcher_rect(weapon_scale_factor, _launcher_pivot()), false)
	draw_set_transform(Vector2.ZERO)
	if locomotion_facing != &"up" and not _holds_stock():
		draw_rect(Rect2(origin - Vector2(1.0, 1.0), Vector2(3.0, 2.0)), Color("1c1920"))
		draw_rect(Rect2(origin - Vector2(1.0, 1.0), Vector2(2.0, 1.0)), Color("55505c"))

## 黑焰与身体沿用同一节点坐标。
func _draw_aura(front: bool) -> void:
	_draw_flames(front)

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

## 只更新刀尖走过的角度和刀面朝向，保留原先的加速曲线及首尾留白。
func _build_slash_trail() -> void:
	slash_crescent_span = 0.0
	if action_progress <= 0.05 or action_progress >= 0.95:
		return
	var sweep: float = 1.0 - pow(1.0 - action_progress, 2.0)
	var current_angle: float = aim_direction.angle() + body_facing * lerpf(-1.15, 1.35, sweep)
	slash_crescent_span = minf(1.8, sweep * 2.5)
	slash_crescent_center_angle = current_angle - body_facing * slash_crescent_span * 0.5

## 队员和Boss共用这组黑芯、暗紫边月牙，收招时刃尾脱落。
func slash_frame() -> int:
	if action_progress >= 0.72:
		return 7 if action_progress < 0.80 else (8 if action_progress < 0.88 else 9)
	return StrikeArt.blade_pose(slash_crescent_span)

## 队内握点与Boss不同，刀尖短光由实际绘制炮身的节点定位。
func bayonet_tip() -> Vector2:
	return _launcher_point(LAUNCHER_TIP)

## 维持黑刃原有的攻击半径，刀尖碎光独立贴在武器末端。
func _draw_slash_trail() -> void:
	if slash_crescent_span <= 0.0:
		return
	var frame: int = slash_frame()
	var tip: Vector2 = bayonet_tip()
	var glint_angle: float = weapon_angle
	if frame < 7:
		## 刀尖短光略偏向挥扫前缘，留出武器和主刃之间的空气。
		var forward: float = slash_crescent_center_angle + body_facing * slash_crescent_span * 0.5
		glint_angle = lerp_angle(weapon_angle, forward, 0.30)
		StrikeArt.cel(self, StrikeArt.BLADES, Vector2(64, 128), 10 if frame < 2 else 11,
			StrikeArt.Blade.BAYONET, tip, Vector2(9.0, 13.0), glint_angle,
			Vector2(0, 0.5), Color.WHITE, body_facing < 0.0)
	StrikeArt.blade(self, StrikeArt.Blade.BAYONET, frame, slash_trail_radius,
		slash_crescent_center_angle, Vector2.ZERO, Color.WHITE, body_facing < 0.0)
	var glint: int = mini(3, int(action_progress * 4.0))
	StrikeArt.cel(self, StrikeArt.IMPACTS, Vector2(48, 48), glint, StrikeArt.Impact.BAYONET_TIP,
		tip, Vector2(10, 9), glint_angle, Vector2(0, 0.5), Color.WHITE, body_facing < 0.0)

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
