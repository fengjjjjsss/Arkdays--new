## ===== 战斗状态像素特效：只读取状态，浮空只偏移精灵 =====
extends Node2D

const BREAK_MARK: Script = preload("res://scene/effects/break_mark.gd")
const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const LIFT: float = 10.0
const WIND: Color = Color("#88dcca")
const WIND_LIGHT: Color = Color("#d8fff1")
const STAR_DARK: Color = Color("#684627")
const STAR_BODY: Color = Color("#ffd26f")
const STAR_TIP: Color = Color("#fff0b5")
const ARC_DARK: Color = Color("#4784ab")
const ARC_LIGHT: Color = Color("#acecff")
const STAR_SHAPE: Array[Vector2] = [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2(0, -2)]

static var _texture_bounds: Dictionary = {} ## 同一首帧的透明边距只量一次。

var _host: Node2D = null
var _body: AnimatedSprite2D = null
var _accessory: Node2D = null ## 浮游炮或精英描边，与主体一同升降。
var _status: ActorStatus = null
var _stunned: bool = false
var _broken: bool = false
var _slowed: bool = false
var _airborne: bool = false
var _lift: float = 0.0
var _applied_positions: Dictionary = {} ## 精灵 -> 上次写入的 Y；动画已重设位置时从新位置起算。
var _applied_lift: float = 0.0
var _elapsed: float = 0.0
var _bounds: Rect2 = Rect2()
var _stun_check: Callable ## 由宿主补充独立于通用容器的晕眩来源。
var _slow_check: Callable ## 由宿主读取自身的移速来源。

## 角色入场时安装统一显示节点，碰撞与角色世界坐标由宿主管理。
func setup(host: Node2D, body: AnimatedSprite2D, status: ActorStatus, stun_check: Callable, slow_check: Callable, accessory: Node2D = null) -> void:
	_host = host
	_body = body
	_accessory = accessory
	_status = status
	_stun_check = stun_check
	_slow_check = slow_check
	name = "ActorStatusVisuals"
	z_as_relative = false
	z_index = 9
	hide()
	host.add_child(self)

## 直接读取状态，兼容绕过宿主接口直接写状态的技能。
func _process(delta: float) -> void:
	var alive: bool = not _host.is_queued_for_deletion() and float(_host.get("current_hp")) > 0.0 and _host.get("is_dead") != true and _host.get("is_downed") != true
	_airborne = alive and FIELDS.airborne(_host)
	_lift = move_toward(_lift, LIFT if _airborne else 0.0, 84.0 * delta) if alive else 0.0
	if _lift > 0.0 or _applied_lift > 0.0:
		var shift: float = roundf(_lift)
		_offset_sprite(_body, shift)
		if is_instance_valid(_accessory):
			_offset_sprite(_accessory, shift)
		_applied_lift = shift
	_stunned = alive and bool(_stun_check.call())
	_broken = alive and _status.has_break()
	_slowed = alive and bool(_slow_check.call())
	var show_effects: bool = (_stunned or _broken or _slowed or _airborne or _lift > 0.0) and _body.is_visible_in_tree() and _body.modulate.a > 0.0
	if not show_effects:
		hide()
		_elapsed = 0.0
		return
	show()
	_elapsed += delta
	_bounds = _body_bounds()
	queue_redraw()

## 保留动画或倒地动作对精灵位置的独立写入。
func _offset_sprite(sprite: Node2D, shift: float) -> void:
	var y: float = sprite.position.y
	if _applied_positions.has(sprite) and is_equal_approx(y, float(_applied_positions[sprite])):
		y += _applied_lift
	sprite.position.y = y - shift
	if shift > 0.0:
		_applied_positions[sprite] = sprite.position.y
	else:
		_applied_positions.erase(sprite)

## 重新挂载或移出树时恢复精灵原位。
func _exit_tree() -> void:
	if _applied_lift > 0.0:
		if is_instance_valid(_body):
			_offset_sprite(_body, 0.0)
		if is_instance_valid(_accessory):
			_offset_sprite(_accessory, 0.0)
	_applied_lift = 0.0
	_lift = 0.0

## 首帧可见区域随动作更新，在同一动作中保持头顶和躯干标记稳定。
func _body_bounds() -> Rect2:
	var frames: SpriteFrames = _body.sprite_frames
	if frames == null or not frames.has_animation(_body.animation) or frames.get_frame_count(_body.animation) == 0:
		return Rect2(-8, -18 - _applied_lift, 16, 24)
	var texture: Texture2D = frames.get_frame_texture(_body.animation, 0)
	if texture == null:
		return Rect2(-8, -18 - _applied_lift, 16, 24)
	var key: int = texture.get_instance_id()
	if not _texture_bounds.has(key):
		if _texture_bounds.size() >= 512:
			_texture_bounds.clear()
		var image: Image = texture.get_image()
		var used: Rect2 = Rect2(Vector2.ZERO, texture.get_size())
		if image != null and not image.is_empty():
			if image.is_compressed():
				image.decompress()
			var opaque: Rect2i = image.get_used_rect()
			if opaque.has_area():
				used = Rect2(opaque)
		_texture_bounds[key] = used
	var bounds: Rect2 = _texture_bounds[key]
	if _body.centered:
		bounds.position -= texture.get_size() * 0.5
	if _body.flip_h:
		bounds.position.x = -bounds.end.x
	if _body.flip_v:
		bounds.position.y = -bounds.end.y
	bounds.position += _body.offset
	return _body.transform * bounds

## 绘制脚下风旋、躯干电流和头顶标记。
func _draw() -> void:
	var head: Vector2 = Vector2(0, _bounds.position.y - 7.0).round()
	if _airborne or _lift > 0.0:
		_draw_wind(Vector2(0, _bounds.end.y + _applied_lift + 1.0).round())
	if _slowed:
		_draw_slow_arcs()
	if _stunned:
		_draw_stars(head + Vector2(-5, 0) if _broken else head)
	if _broken:
		BREAK_MARK.paint(self, head + Vector2(7, -1) if _stunned else head)

## 风旋保留脚下投影，两道反相短弧沿地面绕行。
func _draw_wind(ground: Vector2) -> void:
	for row: int in range(-2, 3):
		var width: float = 12.0 - 2.0 * absf(float(row))
		draw_rect(Rect2(ground + Vector2(-width * 0.5, row), Vector2(width, 1)), Color(0.04, 0.08, 0.09, 0.28))
	for turn: int in range(2):
		for step: int in range(9):
			var angle: float = _elapsed * 7.5 + PI * float(turn) + float(step) * 0.17
			var radius: float = 8.0 + float(step) * 0.35
			var point: Vector2 = ground + Vector2(cos(angle) * radius, sin(angle) * 3.6 - float(step) * 0.35)
			_pixel(point, WIND_LIGHT if step < 4 else Color(WIND, 0.85 - float(step) * 0.055))

## 描边金星在头顶的扁椭圆上转动，前后亮度区分层次。
func _draw_stars(center: Vector2) -> void:
	for star: int in range(3):
		var angle: float = _elapsed * 5.5 + float(star) * TAU / 3.0
		var point: Vector2 = (center + Vector2(cos(angle) * 7.0, sin(angle) * 2.4)).round()
		var front: bool = sin(angle) > -0.15
		for cell: Vector2 in STAR_SHAPE:
			_pixel(point + cell + Vector2.DOWN, STAR_DARK)
		for cell: Vector2 in STAR_SHAPE:
			_pixel(point + cell, STAR_BODY if front else Color(STAR_BODY, 0.70))
		_pixel(point, STAR_TIP)

## 微弱电弧交替沿身体两侧闪过，避免持续覆盖角色贴图。
func _draw_slow_arcs() -> void:
	var tick: int = floori(_elapsed * 12.0)
	var phase: int = tick % 6
	if phase >= 4:
		return
	var side: float = -1.0 if tick % 12 < 6 else 1.0
	var reach: float = clampf(_bounds.size.x * 0.26, 3.0, 13.0)
	var center: Vector2 = Vector2(side * reach, lerpf(_bounds.position.y, _bounds.end.y, 0.52 + float(phase % 2) * 0.16)).round()
	var points: Array[Vector2] = [Vector2(-3, -2), Vector2(-2, -1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, -1), Vector2(2, 0), Vector2(3, 1)]
	for index: int in range(points.size()):
		var point: Vector2 = center + points[index] * Vector2(side, 1.0)
		_pixel(point, ARC_LIGHT if index > 0 and index < 6 and phase < 3 else Color(ARC_DARK, 0.75))
	_pixel(center + Vector2(-3 * side, 2), Color(ARC_LIGHT, 0.55))

## 世界坐标按整像素落点绘制。
func _pixel(point: Vector2, color: Color) -> void:
	draw_rect(Rect2(point.round(), Vector2.ONE), color)
