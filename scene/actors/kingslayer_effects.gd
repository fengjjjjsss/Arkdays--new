extends Node2D

## ===== 弑君者黑雾与世界坐标残影 =====
var actor: Node2D = null ## 由角色注入。
var _time: float = 0.0
var _trail_timer: float = 0.0
var _trails: Array[Dictionary] = []
var _slash_layer: Node2D = null ## 只有刀光在障碍上方绘制。
var _slash_elapsed: float = -1.0
var _slash_radius: float = 0.0
var _slash_direction: Vector2 = Vector2.RIGHT
## 处决十字斩（用户口径：复用强化状态的月牙，交叉先后出两次，红色）
const EXECUTION_DURATION: float = 0.26 ## 整段十字斩时长
const EXECUTION_SECOND_DELAY: float = 0.07 ## 第二刀相对第一刀的延迟（"先后"）
const EXECUTION_SWEEP_DEG: float = 55.0 ## 每刀扫过的半角（越小越像十字，越大越像包圆）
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
	_slash_layer.z_index = 8
	_slash_layer.draw.connect(_draw_slash)
	add_child(_slash_layer)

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
		var tint: Color = Color(1.0, 0.12, 0.18, 0.85) if actor.sprint_time_left > 0.0 else Color(1.0, 0.8, 0.4, 0.85)
		_draw_slash_band(0, 360, _slash_radius - 2.0, _slash_radius, Color(tint, 0.25))
		for index: int in range(3):
			_draw_slash_band(float(index) * 120.0, float(index) * 120.0 + 85.0, _slash_radius * 0.76, _slash_radius, tint)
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
	var width_value: float = _slash_radius * 0.18
	var boosted: bool = actor != null and actor.sprint_time_left > 0.0
	var edge: Color = Color(BOOSTED_EDGE_COLOR, alpha * 0.85) if boosted else Color(NORMAL_EDGE_COLOR, alpha * 0.85)
	var core: Color = Color(BOOSTED_CORE_COLOR, alpha) if boosted else Color(NORMAL_CORE_COLOR, alpha)
	_draw_slash_band(tail, head, _slash_radius - width_value, _slash_radius, edge)
	_draw_slash_band(tail + 2.0, head, _slash_radius - width_value * 0.65, _slash_radius - 1.0, core)

## 弧带直接穿墙栅格化，所有刀光只绘制整齐的2px像素块。
func _draw_slash_band(start: float, finish: float, inner: float, outer: float, color: Color, stretch: Vector2 = Vector2.ONE, shift: Vector2 = Vector2.ZERO) -> void:
	if finish <= start or color.a <= 0.0:
		return
	var points: PackedVector2Array = PackedVector2Array()
	var inside: PackedVector2Array = PackedVector2Array()
	var steps: int = maxi(16, int(ceil((finish - start) / 6.0)))
	for index: int in range(steps + 1):
		var fraction: float = float(index) / float(steps)
		var direction: Vector2 = Vector2.from_angle(deg_to_rad(lerpf(start, finish, fraction)))
		var inner_radius: float = outer - (outer - inner) * sin(fraction * PI)
		var outer_point: Vector2 = (direction * outer * stretch).rotated(_slash_direction.angle()) + shift
		var inner_point: Vector2 = (direction * inner_radius * stretch).rotated(_slash_direction.angle()) + shift
		points.append(_slash_point(outer_point.normalized(), outer_point.length()))
		inside.append(_slash_point(inner_point.normalized(), inner_point.length()))
	inside.reverse()
	points.append_array(inside)
	_draw_pixel_polygon(points, color)

## 将轮廓采样到固定像素网格，不使用平滑多边形或抗锯齿线条。
func _draw_pixel_polygon(points: PackedVector2Array, color: Color) -> void:
	if points.size() < 3 or color.a <= 0.0:
		return
	var bounds: Rect2 = Rect2(points[0], Vector2.ZERO)
	for point: Vector2 in points:
		bounds = bounds.expand(point)
	var cell: int = 2
	var left: int = int(floor(bounds.position.x / float(cell))) * cell
	var top: int = int(floor(bounds.position.y / float(cell))) * cell
	for y: int in range(top, int(ceil(bounds.end.y)), cell):
		for x: int in range(left, int(ceil(bounds.end.x)), cell):
			var center: Vector2 = Vector2(x + 1, y + 1)
			if Geometry2D.is_point_in_polygon(center, points):
				_slash_layer.draw_rect(Rect2(Vector2(x, y), Vector2(cell, cell)), color)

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


## 十字斩：两刀仍是普通挥砍的月牙（`_draw_slash_band`），红色、先后扫出。
## 同心弧带只会互相重叠一段、永远交不到中心，所以每刀把自己的曲率中心沿刀向法线挪开将近一个半径：
## 弧带中段正好从目标身上穿过，两刀垂直 → 交点落在目标中心，也就是两条刀光各自的中段。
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
		var saved_direction: Vector2 = _slash_direction
		## 角向中心指回目标（从曲率中心看目标是 -bias 方向），弧带中段才压在目标上
		_slash_direction = -bias
		var stroke_shift: Vector2 = offset + bias * curvature
		_draw_slash_band(band_from, band_to, radius - width_value, radius,
			Color(0.8, 0.04, 0.09, stroke_alpha * 0.9), Vector2.ONE, stroke_shift)
		_draw_slash_band(band_from + 2.0, band_to, radius - width_value * 0.6, radius - 1.0,
			Color(1.0, 0.22, 0.28, stroke_alpha), Vector2.ONE, stroke_shift)
		_slash_direction = saved_direction


## 一刀刀光的世界中心（探针/测试用：应当落在目标身上）。
func execution_center() -> Vector2:
	return _execution_center


## 处决十字斩的配色（探针/测试用：应当等于强化态红色）
func execution_palette() -> Dictionary:
	return {"edge": BOOSTED_EDGE_COLOR, "core": BOOSTED_CORE_COLOR}

## 直接拉长普通挥砍的月牙轮廓，起手收短、向前伸展，无箭头或直线拖尾。
func _draw_thrust() -> void:
	var progress: float = clampf((_slash_elapsed - SquadActor.THRUST_START) / (SquadActor.THRUST_HIT - SquadActor.THRUST_START), 0.0, 1.0)
	var recovery: float = clampf((_slash_elapsed - SquadActor.THRUST_HIT) / 0.12, 0.0, 1.0)
	var alpha: float = (1.0 - recovery) * clampf(progress * 8.0, 0.0, 1.0)
	var boosted: bool = actor.sprint_time_left > 0.0
	var edge: Color = Color(BOOSTED_EDGE_COLOR, alpha * 0.85) if boosted else Color(NORMAL_EDGE_COLOR, alpha * 0.85)
	var core: Color = Color(BOOSTED_CORE_COLOR, alpha) if boosted else Color(NORMAL_CORE_COLOR, alpha)
	var edge_points: PackedVector2Array = actor.get_thrust_blade_polygon(_slash_elapsed)
	var core_points: PackedVector2Array = actor.get_thrust_blade_polygon(_slash_elapsed, 0.92, 0.99, 48.0)
	for index: int in range(edge_points.size()):
		edge_points[index] = edge_points[index].rotated(_slash_direction.angle())
	for index: int in range(core_points.size()):
		core_points[index] = core_points[index].rotated(_slash_direction.angle())
	_draw_pixel_polygon(edge_points, edge)
	_draw_pixel_polygon(core_points, core)
