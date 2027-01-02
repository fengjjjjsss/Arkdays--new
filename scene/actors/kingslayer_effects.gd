## ===== 弑君者的刀光逐帧贴图，保持攻击时钟和世界坐标残影 =====
extends Node2D

## ===== 弑君者黑雾与世界坐标残影 =====
var actor: Node2D = null ## 由角色注入。
var _time: float = 0.0
var _trail_timer: float = 0.0
var _trails: Array[Dictionary] = []
var _slash_layer: Node2D = null ## 只有刀光在障碍上方绘制。
var _far_tail: Node2D = null ## 向上突刺的远侧薄刃从身体后面通过。
var _slash_elapsed: float = -1.0
var _slash_radius: float = 0.0
var _contact_point: Vector2 = Vector2.ZERO ## 受理普通攻击时的世界坐标。
var _contact_time: float = -1.0
var _slash_direction: Vector2 = Vector2.RIGHT
## 处决十字斩（用户口径：复用强化状态的月牙，交叉先后出两次，红色）
const EXECUTION_DURATION: float = 0.26 ## 整段十字斩时长
const EXECUTION_SECOND_DELAY: float = 0.07 ## 第二刀相对第一刀的延迟（"先后"）
const EXECUTION_SWEEP_DEG: float = 70.0 ## 每刀扫过的半角
var _execution_elapsed: float = -1.0
var _execution_direction: Vector2 = Vector2.RIGHT
var _execution_radius: float = 0.0
var _execution_center: Vector2 = Vector2.ZERO ## 十字斩的世界中心（目标身上），不跟随角色偏移
## 刀光配色：普通态暖橙 + 米白，强化态（也是处决十字斩）用红色
const NORMAL_EDGE_COLOR: Color = Color(1.0, 0.43, 0.16)
const NORMAL_CORE_COLOR: Color = Color(1.0, 0.96, 0.83)
const BOOSTED_EDGE_COLOR: Color = Color(0.8, 0.04, 0.09)
const BOOSTED_CORE_COLOR: Color = Color(1.0, 0.22, 0.28)
## 残影默认寿命（冲刺拖影）与瞬移残影寿命（用户口径：0.5 秒）
const TRAIL_LIFETIME: float = 0.32
const TELEPORT_AFTERIMAGE_SECONDS: float = 0.5

## 独立刀光层不提升黑雾和残影层级。
func _ready() -> void:
	_slash_layer = Node2D.new()
	_slash_layer.name = "SlashOverlay"
	_slash_layer.z_as_relative = false
	_slash_layer.z_index = PixelFxLayer.STRIKE_Z
	_slash_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_slash_layer.draw.connect(_draw_slash)
	add_child(_slash_layer)
	_far_tail = Node2D.new()
	_far_tail.name = "ThrustFarTail"
	_far_tail.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_far_tail.draw.connect(_draw_far_tail)
	add_child(_far_tail)
	_place_far_tail.call_deferred()

## 用角色内部的绘制顺序遮挡远尾，降低整个层级会把它压到地砖下面。
func _place_far_tail() -> void:
	if not is_instance_valid(actor) or not is_inside_tree():
		return
	var sprite: AnimatedSprite2D = actor.get("body_sprite") as AnimatedSprite2D
	if is_instance_valid(sprite) and sprite.get_parent() == actor:
		_far_tail.reparent(actor, false)
		actor.move_child(_far_tail, sprite.get_index())

## 定时留下真实姿势残影，残影不会跟着角色移动。
func _process(delta: float) -> void:
	_time += delta
	_slash_elapsed = -1.0
	if _execution_elapsed >= 0.0:
		_execution_elapsed += delta
		if _execution_elapsed > EXECUTION_DURATION:
			_execution_elapsed = -1.0
	if actor != null and not actor.is_downed:
		var elapsed: float = float(actor.get("_attack_elapsed"))
		var visible_start: float = SquadActor.THRUST_START if actor.attack_override == SquadActor.AttackOverride.THRUST else 0.08
		if elapsed >= visible_start and elapsed < 0.30 and actor.dodge_time_left <= 0.0:
			_slash_elapsed = elapsed
			_slash_radius = actor.get_attack_radius()
			_slash_direction = actor.get("_attack_dir")
	for index: int in range(_trails.size() - 1, -1, -1):
		_trails[index]["age"] = float(_trails[index]["age"]) + delta
		if float(_trails[index]["age"]) >= float(_trails[index].get("lifetime", TRAIL_LIFETIME)):
			_trails.remove_at(index)
	if actor != null and not actor.is_downed and actor.sprint_time_left > 0.0:
		_trail_timer -= delta
		if actor.velocity.length() > 60.0 and _trail_timer <= 0.0:
			_trail_timer = 0.065
			var sprite: AnimatedSprite2D = actor.get("body_sprite") as AnimatedSprite2D
			if sprite.sprite_frames != null:
				var texture: Texture2D = sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
				_trails.append({"position": sprite.global_position, "texture": texture, "scale": sprite.scale, "age": 0.0})
	queue_redraw()
	if _slash_layer != null:
		_slash_layer.queue_redraw()
		_far_tail.queue_redraw()

## 雾是短小颗粒团，残影直接复用当前角色帧。
func _draw() -> void:
	for trail: Dictionary in _trails:
		var texture: Texture2D = trail["texture"] as Texture2D
		if texture == null:
			continue
		var lifetime: float = float(trail.get("lifetime", TRAIL_LIFETIME))
		var alpha: float = (1.0 - float(trail["age"]) / lifetime) * 0.48 * float(trail.get("alpha_scale", 1.0))
		var tint: Color = trail.get("tint", Color(0.27, 0.2, 0.3, 1.0)) as Color
		var point: Vector2 = to_local(trail["position"])
		var size_value: Vector2 = texture.get_size() * (trail["scale"] as Vector2)
		draw_texture_rect(texture, Rect2(point - size_value * 0.5, size_value), false,
			Color(tint.r, tint.g, tint.b, alpha))
	if actor == null or actor.is_downed or (actor.sprint_time_left <= 0.0 and actor.dodge_protection_left <= 0.0):
		return
	for index: int in range(12):
		var phase: float = _time * 4.0 + float(index) * 1.73
		var point: Vector2 = Vector2(sin(phase) * (8.0 + float(index % 3)), cos(phase * 0.8) * 7.0 - 2.0)
		var alpha: float = 0.25 + 0.16 * sin(phase)
		draw_rect(Rect2(point.round(), Vector2(4.0, 3.0)), Color(0.08, 0.06, 0.1, alpha))
## 刀光独立于身体缩放，外缘对应真实36/51.2px半径，随挥刀扫过100度扇形。
func _draw_slash() -> void:
	## 处决十字斩优先显示，不与普通挥砍叠在一起
	if _execution_elapsed >= 0.0:
		_draw_execution_cross()
		return
	if actor != null and not actor.is_downed and actor.attack_override == SquadActor.AttackOverride.SPIN:
		_slash_radius = actor.get_attack_radius()
		_slash_direction = Vector2.from_angle(_time * TAU * 3.0)
		var style: int = StrikeArt.Blade.FRENZY if actor.sprint_time_left > 0.0 else StrikeArt.Blade.ALLY
		for index: int in range(3):
			var facing: float = _slash_direction.angle() + deg_to_rad(42.5 + 120.0 * index)
			## 每转过三分之一圈，下一个刀口接过亮面。
			var rank: int = (index + int(_time * 9.0)) % 3
			var pose: int = 3 if rank == 0 else (2 if rank == 1 else 8)
			var strength: float = 0.96 if rank == 0 else (0.66 if rank == 1 else 0.48)
			StrikeArt.blade(_slash_layer, style, pose, _slash_radius, facing, Vector2.ZERO, Color(Color.WHITE, strength))
		return
	if actor != null and actor.attack_override == SquadActor.AttackOverride.THRUST and _slash_elapsed >= 0.0:
		_draw_thrust()
		return
	if _slash_elapsed < 0.0:
		return
	var sweep: float = clampf((_slash_elapsed - 0.08) / 0.10, 0.0, 1.0)
	var head: float = lerpf(-50.0, 50.0, sweep)
	var tail: float = maxf(-50.0, head - lerpf(20.0, 100.0, sweep))
	var alpha: float = clampf((0.30 - _slash_elapsed) / 0.10, 0.0, 1.0) * minf(sweep * 5.0, 1.0)
	var boosted: bool = actor != null and actor.sprint_time_left > 0.0
	var blade: int = StrikeArt.Blade.FRENZY if boosted else StrikeArt.Blade.KNIFE
	var tip: Vector2 = _slash_point(_slash_direction, _slash_radius)
	var angle: float = tip.angle() + deg_to_rad((head + tail) * 0.5)
	var phase: int = StrikeArt.blade_pose(deg_to_rad(head - tail))
	if _slash_elapsed >= 0.20:
		phase = mini(9, 7 + int((_slash_elapsed - 0.20) * 30.0))
	## 起手从短刀尖向外探，过目标前已达到完整半径。
	var reach: float = lerpf(minf(14.0, tip.length()), tip.length(), smoothstep(0.08, 0.12, _slash_elapsed))
	StrikeArt.blade(_slash_layer, blade, phase, reach, angle, Vector2.ZERO, Color(Color.WHITE, alpha))
	var age: float = _time - _contact_time
	if age >= 0.0 and age < 0.06:
		var chip: Vector2 = to_local(_contact_point) + _slash_direction.orthogonal() * (age * 90.0)
		StrikeArt.cel(_slash_layer, StrikeArt.BLADES, Vector2(64, 128), 9, blade, chip, Vector2(13, 26),
			_slash_direction.angle(), Vector2(0.82, 0.76), Color(Color.WHITE, 1.0 - age / 0.06))

## 同一拍命中多人时只留第一枚刀屑，挥空与格挡不触发。
func play_contact_chip(point: Vector2) -> void:
	if _time - _contact_time >= 0.06:
		_contact_point = point
		_contact_time = _time

## 刀缘使用实际攻击长度，World墙体不再截断视觉。
func _slash_point(direction: Vector2, radius: float) -> Vector2:
	return direction * radius


# =============================================================================
# 处决十字斩（红色，交叉先后两次）与瞬移残影
# =============================================================================

## 触发一次处决十字斩：第一刀沿攻击方向、第二刀反向旋转 90° 稍后追上（"先后出两次"）。
## center 是目标的世界坐标：刀光画在目标身上，第一跳不瞬移时也不会留在原地。
func play_execution_cross(direction: Vector2, radius: float, center: Vector2 = Vector2.ZERO) -> void:
	_execution_elapsed = 0.0
	_execution_direction = direction if not direction.is_zero_approx() else Vector2.RIGHT
	_execution_radius = maxf(radius, 24.0)
	_execution_center = center


## 抓一帧当前姿势留在世界坐标（不跟随角色），用于瞬移/处决的原地残影。
func spawn_afterimage(lifetime: float = TELEPORT_AFTERIMAGE_SECONDS,
		tint: Color = Color(1.0, 0.3, 0.36, 1.0), alpha_scale: float = 1.0) -> bool:
	if actor == null:
		return false
	var sprite: AnimatedSprite2D = actor.get("body_sprite") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		return false
	var texture: Texture2D = sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	if texture == null:
		return false
	_trails.append({"position": sprite.global_position, "texture": texture, "scale": sprite.scale,
		"age": 0.0, "lifetime": maxf(lifetime, 0.05), "tint": tint, "alpha_scale": alpha_scale})
	return true


## 当前残影数量（探针/测试用）。
func afterimage_count() -> int:
	return _trails.size()


## 是否正在播放处决十字斩，以及已经播到第几刀（探针/测试用）。
func execution_elapsed() -> float:
	return _execution_elapsed


func execution_stroke_count() -> int:
	if _execution_elapsed < 0.0:
		return 0
	return 2 if _execution_elapsed >= EXECUTION_SECOND_DELAY else 1


## 十字斩的两个曲率中心错开，交点固定在目标身上，第二刀沿反向扫入。
func _draw_execution_cross() -> void:
	var radius: float = _execution_radius
	var offset: Vector2 = to_local(_execution_center)
	var width_value: float = radius * 0.22
	## 曲率中心挪到「目标在弧带厚度正中」的位置，而不是把目标放在弧带外缘。
	var curvature: float = radius - width_value * 0.5
	for stroke: int in range(2):
		var start: float = float(stroke) * EXECUTION_SECOND_DELAY
		if _execution_elapsed < start:
			continue
		var span: float = maxf(EXECUTION_DURATION - start, 0.05)
		var progress: float = clampf((_execution_elapsed - start) / span, 0.0, 1.0)
		var stroke_alpha: float = clampf((1.0 - progress) * 1.5, 0.0, 1.0)
		if stroke_alpha <= 0.0:
			continue
		var sweep_sign: float = 1.0 if stroke == 0 else -1.0
		var head: float = sweep_sign * lerpf(-EXECUTION_SWEEP_DEG, EXECUTION_SWEEP_DEG, progress)
		var tail: float = head - sweep_sign * EXECUTION_SWEEP_DEG * 1.35
		var band_from: float = clampf(minf(head, tail), -EXECUTION_SWEEP_DEG, EXECUTION_SWEEP_DEG)
		var band_to: float = clampf(maxf(head, tail), -EXECUTION_SWEEP_DEG, EXECUTION_SWEEP_DEG)
		## 第二刀转 90°：两刀的切线在目标处互相垂直
		var blade: Vector2 = _execution_direction.rotated(PI * 0.5 * float(stroke))
		var bias: Vector2 = blade.orthogonal()
		var arc_width: float = deg_to_rad(band_to - band_from)
		if arc_width <= 0.0:
			continue
		var facing: float = (-bias).angle() + deg_to_rad((band_to + band_from) * 0.5)
		var pivot: Vector2 = offset + bias * curvature
		var pose: int = StrikeArt.blade_pose(arc_width)
		if stroke == 0 and _execution_elapsed >= 0.165:
			pose = 10 if _execution_elapsed < 0.20 else (8 if _execution_elapsed < 0.23 else 9)
			stroke_alpha *= 0.72
		elif stroke == 1 and progress >= 0.72:
			pose = 7 if progress < 0.82 else (8 if progress < 0.92 else 9)
		StrikeArt.blade(_slash_layer, StrikeArt.Blade.FRENZY, pose,
			radius, facing, pivot, Color(Color.WHITE, stroke_alpha), stroke == 1)
	## 第二刀过中线时，交点只亮一拍。
	if _execution_elapsed >= 0.165 and _execution_elapsed < 0.20:
		StrikeArt.cel(_slash_layer, StrikeArt.BLADES, Vector2(64, 128), 11, StrikeArt.Blade.FRENZY,
			offset, Vector2(14, 28), _execution_direction.angle())

## 一刀刀光的世界中心（探针/测试用：应当落在目标身上）。
func execution_center() -> Vector2:
	return _execution_center


## 处决十字斩的配色（探针/测试用：应当等于强化态红色）
func execution_palette() -> Dictionary:
	return {"edge": BOOSTED_EDGE_COLOR, "core": BOOSTED_CORE_COLOR}

## 双尾月牙从原来的身后24像素伸向前方，刀尖与命中采样共用尺寸。
func _draw_thrust(far_side: bool = false) -> void:
	var progress: float = clampf((_slash_elapsed - SquadActor.THRUST_START) / (SquadActor.THRUST_HIT - SquadActor.THRUST_START), 0.0, 1.0)
	var recovery: float = clampf((_slash_elapsed - SquadActor.THRUST_HIT) / 0.12, 0.0, 1.0)
	var alpha: float = (1.0 - recovery) * clampf(progress * 8.0, 0.0, 1.0)
	var boosted: bool = actor.sprint_time_left > 0.0
	var d: Vector3 = actor.thrust_dimensions(_slash_elapsed)
	var frame: int = mini(2, int(progress * 3.0)) if recovery <= 0.0 else mini(5, 3 + int(recovery * 3.0))
	var style: int = StrikeArt.Thrust.BOOSTED if boosted else StrikeArt.Thrust.NORMAL
	var mirror: bool = _slash_direction.x < -0.01
	if _slash_direction.y < -0.1:
		## 上下半格共用原点，翻转后也保持同一条圆头切线。
		var layer: Node2D = _far_tail if far_side else _slash_layer
		var row: int = style * 2 + (0 if far_side else 1)
		StrikeArt.cel(layer, StrikeArt.THRUSTS, Vector2(96, 16), frame, row, _slash_direction * d.x,
			Vector2(d.y, d.z), _slash_direction.angle(), Vector2(0, 1 if far_side else 0), Color(Color.WHITE, alpha), mirror)
		return
	StrikeArt.thrust(_slash_layer, style, frame, _slash_direction * d.x,
		Vector2(d.y, d.z * 2.0), _slash_direction.angle(), alpha, mirror)

## 仅向上起刺时分层，处决、中断或换招后立即清空上一拍。
func _draw_far_tail() -> void:
	if actor == null or _execution_elapsed >= 0.0 or _slash_elapsed < 0.0 or _slash_direction.y >= -0.1:
		return
	if actor.attack_override == SquadActor.AttackOverride.THRUST:
		_draw_thrust(true)
