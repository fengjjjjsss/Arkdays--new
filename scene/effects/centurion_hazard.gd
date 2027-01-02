## ===== 百夫长独立危险体：预警、火柱、环波、剑气与游走火焰 =====
## 画面经程序化像素特效层（docs/assets.md）：预警/剑气/插地火舌等原有绘制通过代理
## 画进低分辨率层（世界像素栅格 + 抖动淡出），台波换成判定半径严格一致的噪声环着色器，
## 三阶段火柱换成着色器火焰柱（整层 75% 不透明）。判定、时序与 AI 预测完全不变。
extends Node2D

const ROAMING_FIRE_HEIGHT_SCALE: float = 5.0 ## Visual height only; footprint and prediction stay circular.
const ROAMING_FIRE_FADE: float = 0.2 ## 三阶段火柱收尾：迅速收缩消失，不是瞬间消失（用户要求）。
const WAVE_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_wave.tres")
const TORNADO_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_tornado.tres")
const PILLAR_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_pillar.tres")
const BLADE_END_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_blade_end.tres")
## 本节点绘制用到的颜色，登记进特效层锁定色板（深红/近黑系）。
const PALETTE: PackedColorArray = [
	Color(0.45, 0.02, 0.07), Color(0.55, 0.015, 0.075), Color(1.0, 0.12, 0.15), Color(0.9, 0.08, 0.12),
	Color(1.0, 0.2, 0.18), Color(0.95, 0.12, 0.08), Color(1.0, 0.2, 0.08), Color(0.48, 0.025, 0.06),
	Color(0.56, 0.025, 0.06), Color(0.64, 0.025, 0.06), Color(0.95, 0.15, 0.075), Color(0.95, 0.015, 0.06),
	Color(1.0, 0.35, 0.25), Color(0.7, 0.01, 0.04), Color(0.45, 0.015, 0.04),
]

var endpoint: Vector2 = Vector2.ZERO ## 共鸣束的另一座高台。
var kind: String = "pillar" ## Attack family.
var source: Node = null ## Damage owner; emitted attacks finish independently.
var direction: Vector2 = Vector2.RIGHT ## Travel heading.
var warning_duration: float = 0.8 ## Shared AI warning interface.
var _elapsed: float = 0.0 ## Shared prediction clock.
var radius: float = 18.0 ## Footprint or final wave radius.
var damage: float = 1.0 ## Uses normal player invulnerability.
var damage_kind: StringName = &"ranged" ## 仅火柱使用法术，其余攻击保留原伤害类型。
var reach: float = 180.0 ## Maximum blade travel.
var speed: float = 180.0 ## World pixels per second.
var duration: float = 0.55 ## Active lifetime after warning.
var inspire: bool = false ## Phase one wave only.
var _wave_previous_radius: float = 0.0 ## Swept annulus excludes ground behind a passing ring.
var follow_source: bool = false ## Moving circular melee follows the charging owner.
var full_circle: bool = false ## Rotating dash covers every direction.
var _sweep_hits: Dictionary = {} ## Per-ally contact cadence, never skips invulnerability.
var _travelled: float = 0.0 ## Finite blade distance.
var _hit: Dictionary = {} ## One hit per ally and per emitted attack.
var _fired: bool = false ## Pillar impact latch.
var _tracking_left: float = 0.0 ## Intermittent heading correction.
var _contact_left: float = 0.0 ## Fire contact cadence.
var _fade_left: float = 0.0 ## > 0 表示正在收尾收缩（此期间不再移动、不再结算伤害）。
var _cast_shape: CircleShape2D = null ## 复用的查询形状：每步都 new 会制造上万次分配。
var _cast_query: PhysicsShapeQueryParameters2D = null
var _cast_exclude: Array[RID] = []
var _proxy: Node2D = null ## 低分辨率特效层里的绘制代理；没有特效层时画在自身。
var _cv: CanvasItem = null ## 本次绘制的目标画布。
var _wave_fx: PixelFxEffect = null ## 台波的着色器环（与判定半径同步扩张）。
var _tornado_fx: PixelFxEffect = null ## 三阶段火柱的着色器火焰柱。
var _pillar_fx: PixelFxEffect = null ## 一阶段插剑地火的着色器喷发（有它时不再画旧的条状火舌）。

## Configure before or after attaching; all positions use world coordinates.
func configure(attack_kind: String, origin: Vector2, heading: Vector2, owner: Node, options: Dictionary = {}) -> void:
	kind = attack_kind
	endpoint = options.get("endpoint", origin)
	global_position = origin
	direction = heading.normalized() if not heading.is_zero_approx() else Vector2.RIGHT
	source = owner
	warning_duration = float(options.get("warning_duration", 0.0 if kind == "blade" else (0.8 if kind == "pillar" else 1.0)))
	radius = float(options.get("radius", 72.0 if kind == "wave" else (14.4 if kind == "pillar" else 18.0)))
	damage = float(options.get("damage", 0.5 if kind == "pillar" else 1.0))
	if kind not in ["rupture", "inferno", "resonance"] and is_instance_valid(source) and source.has_method("get_prey_damage_bonus"):
		damage = minf(2.0, damage + float(source.call("get_prey_damage_bonus")))
	damage_kind = options.get("damage_kind", &"spell" if kind in ["pillar", "roaming_fire", "inferno", "resonance"] else &"ranged")
	reach = float(options.get("reach", 180.0))
	speed = float(options.get("speed", 75.0 if kind == "roaming_fire" else 180.0))
	duration = float(options.get("duration", 8.0 if kind == "roaming_fire" else (reach / maxf(speed, 1.0) if kind == "blade" else 0.55)))
	inspire = bool(options.get("inspire", false))
	follow_source = bool(options.get("follow_source", false))
	full_circle = bool(options.get("full_circle", false))

## Share the finite-hazard AI protocol already used by solo and all squad roles.
func _ready() -> void:
	z_index = 9
	if kind == "roaming_fire":
		modulate.a = 0.75 ## 三阶段火柱不透明度 75%（用户要求由 60% 再提高一点）
	add_to_group(&"centurion_hazard")
	add_to_group(&"chapter3_hazard")
	var tones: PackedColorArray = PALETTE
	if kind in ["rupture", "resonance", "inferno", "order"] or (kind == "blade" and damage_kind == &"spell"):
		tones = PALETTE.duplicate()
		tones.append(Color("ff6733"))
		tones.append(Color("ffe091"))
	_proxy = PixelFx.proxy_for(self, tones, &"over")
	if _proxy != null:
		_proxy.draw.connect(_render)
	if kind == "roaming_fire":
		_tornado_fx = PixelFx.attach(self, TORNADO_FX, radius, &"soft")
		if _tornado_fx != null:
			_tornado_fx.drive(0.0, 0.0)

## Activate on the warning boundary; never force extra damage through invulnerability.
func _physics_process(delta: float) -> void:
	if kind in ["rupture", "inferno", "resonance"] and (not is_instance_valid(source) or source.get("is_dead") == true):
		queue_free()
		return
	if _fade_left > 0.0:
		## 收尾收缩窗口：只做视觉，不再移动、不再结算伤害、也不再被 AI 当成威胁。
		_fade_left = maxf(0.0, _fade_left - delta)
		if _fade_left <= 0.0:
			queue_free()
			return
		_drive_tornado()
		queue_redraw()
		return
	if follow_source and is_instance_valid(source) and source is Node2D:
		global_position = (source as Node2D).global_position
	var previous: float = _elapsed
	_elapsed += delta
	var active_delta: float = maxf(0.0, _elapsed - maxf(previous, warning_duration))
	if active_delta > 0.0:
		if is_in_group(&"battle_warning"):
			remove_from_group(&"battle_warning")
		if kind == "resonance":
			_apply_resonance()
		elif kind in ["rupture", "inferno"] and not _fired:
			_burst()
		elif kind == "pillar" and not _fired:
			_fired = true
			_apply_circle(radius, true)
			_pillar_fx = PixelFx.spawn(self, PILLAR_FX, global_position, radius)
		elif kind == "sweep":
			_apply_sweep()
		elif kind == "wave":
			if _wave_fx == null:
				## 着色器环挂在本危险体上，由本节点时钟驱动（攻速倍率、暂停都同步），
				## 与 _apply_wave 的判定圈逐帧一致；危险体释放时环一起释放。
				_wave_fx = PixelFx.attach(self, WAVE_FX, radius)
			if is_instance_valid(_wave_fx):
				_wave_fx.drive_progress((_elapsed - warning_duration) / maxf(duration, 0.001))
			_apply_wave()
		elif kind == "blade":
			_move_blade(active_delta)
		elif kind == "roaming_fire":
			_move_fire(active_delta)
	if _elapsed >= warning_duration + duration:
		if kind == "roaming_fire":
			_fade_left = ROAMING_FIRE_FADE
		else:
			queue_free()
	_drive_tornado()
	queue_redraw()

## 着色器火焰柱：预警期隐藏，活动期按本节点时钟翻滚，收尾随 visual_scale() 收缩。
func _drive_tornado() -> void:
	if not is_instance_valid(_tornado_fx):
		return
	var active: bool = _elapsed >= warning_duration
	_tornado_fx.drive(maxf(0.0, _elapsed - warning_duration), visual_scale() if active else 0.0)

## 收尾收缩倍率：1 = 完整形态，0 = 即将消失（火柱按它同时收高度与半径）。
func visual_scale() -> float:
	if _fade_left <= 0.0:
		return 1.0
	return clampf(_fade_left / ROAMING_FIRE_FADE, 0.0, 1.0)

## Circle attacks deliberately include elevated allies and skip downed units.
func _apply_circle(hit_radius: float, once: bool) -> void:
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if not _living_ally(actor) or (once and _hit.has(actor.get_instance_id())):
			continue
		if global_position.distance_to((actor as Node2D).global_position) <= hit_radius:
			_hit[actor.get_instance_id()] = true
			actor.call("receive_attack", damage, damage_kind, source) if actor.has_method("receive_attack") else actor.call("take_damage", damage, damage_kind)

## Sword contacts use a 120 degree frontal sector or the complete rotating circle.
func _apply_sweep() -> void:
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if not _living_ally(actor) or _elapsed < float(_sweep_hits.get(actor.get_instance_id(), -INF)):
			continue
		var offset: Vector2 = (actor as Node2D).global_position - global_position
		if offset.length() <= radius + 5.0 and (full_circle or offset.is_zero_approx() or direction.dot(offset.normalized()) >= 0.5):
			_sweep_hits[actor.get_instance_id()] = _elapsed + 0.4
			actor.call("receive_attack", damage, &"direct", source) if actor.has_method("receive_attack") else actor.call("take_damage", damage, &"direct")

## Propagating rings dismount/stun allies and inspire enemies without dealing damage.
func _apply_wave() -> void:
	var current_radius: float = radius * clampf((_elapsed - warning_duration) / duration, 0.0, 1.0)
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if not _living_ally(actor) or _hit.has(actor.get_instance_id()):
			continue
		if global_position.distance_to((actor as Node2D).global_position) <= current_radius + 6.0 and global_position.distance_to((actor as Node2D).global_position) >= _wave_previous_radius - 6.0:
			_hit[actor.get_instance_id()] = true
			if actor.has_method("receive_centurion_wave"):
				actor.call("receive_centurion_wave", global_position)
	if inspire:
		for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
			if enemy == source or not enemy is Node2D or enemy.get("is_dead") == true or _hit.has(enemy.get_instance_id()):
				continue
			if global_position.distance_to((enemy as Node2D).global_position) <= current_radius + 6.0 and global_position.distance_to((enemy as Node2D).global_position) >= _wave_previous_radius - 6.0:
				_hit[enemy.get_instance_id()] = true
				if enemy.has_method("apply_centurion_inspiration"):
					enemy.call("apply_centurion_inspiration", 5.0, 1.25)

	_wave_previous_radius = current_radius

## Growing sword projectiles sweep their complete motion and vanish at solid walls.
func _move_blade(delta: float) -> void:
	var start: Vector2 = global_position
	var distance: float = minf(speed * delta, maxf(0.0, reach - _travelled))
	var width: float = _blade_width(_travelled)
	var fraction: float = _wall_fraction(start, direction * distance, width)
	global_position += direction * distance * fraction
	_travelled += distance * fraction
	for actor: Node in get_tree().get_nodes_in_group(&"player"):
		if not _living_ally(actor) or _hit.has(actor.get_instance_id()):
			continue
		var point: Vector2 = (actor as Node2D).global_position
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, start, global_position)) <= width + 5.0:
			_hit[actor.get_instance_id()] = true
			actor.call("receive_attack", damage, damage_kind, source) if actor.has_method("receive_attack") else actor.call("take_damage", damage, damage_kind)
	if fraction < 0.99 or _travelled >= reach:
		## 剑气消散：撞墙或到射程时迸出深红火星，朝来向反溅。
		PixelFx.spawn(self, BLADE_END_FX, global_position, 10.0, (-direction).angle() + PI * 0.5)
		queue_free()

## Fast straight wandering alternates with gentle corrections every 1.5 seconds.
func _move_fire(delta: float) -> void:
	_tracking_left -= delta
	if _tracking_left <= 0.0:
		_tracking_left = 1.5
		var closest: Node2D = null
		var best: float = INF
		for actor: Node in get_tree().get_nodes_in_group(&"player"):
			if _living_ally(actor) and global_position.distance_squared_to((actor as Node2D).global_position) < best:
				closest = actor as Node2D
				best = global_position.distance_squared_to(closest.global_position)
		if closest != null:
			var difference: float = wrapf(global_position.direction_to(closest.global_position).angle() - direction.angle(), -PI, PI)
			direction = direction.rotated(clampf(difference, -PI / 5.0, PI / 5.0))
	var motion: Vector2 = direction * speed * delta
	var fraction: float = _wall_fraction(global_position, motion, radius * 0.5)
	global_position += motion * fraction
	if fraction < 0.99:
		direction = direction.rotated(PI * 0.65)
	_contact_left -= delta
	if _contact_left <= 0.0:
		_contact_left = 0.15
		_apply_circle(radius, false)

## World collision uses layer one only, allowing blades and fire to hit high platforms.
## 形状与查询参数对象只建一次：这对函数是每帧上千次的热路径（见 ai_danger_at 的注释）。
func _wall_fraction(start: Vector2, motion: Vector2, extent: float) -> float:
	if _cast_shape == null or _cast_query == null:
		_cast_shape = CircleShape2D.new()
		_cast_query = PhysicsShapeQueryParameters2D.new()
		_cast_query.shape = _cast_shape
		_cast_query.collision_mask = 1
		_cast_query.collide_with_areas = false
	_cast_shape.radius = maxf(1.0, extent)
	_cast_query.transform = Transform2D(0.0, start)
	_cast_query.motion = motion
	_cast_exclude.clear()
	if is_instance_valid(source) and source is CollisionObject2D:
		_cast_exclude.append((source as CollisionObject2D).get_rid())
	_cast_query.exclude = _cast_exclude
	# cast_motion ignores shapes already overlapping a wall, including a growing blade.
	if not get_world_2d().direct_space_state.intersect_shape(_cast_query, 1).is_empty():
		return 0.0
	var fractions: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(_cast_query)
	return fractions[0] if not fractions.is_empty() else 1.0

## Only live team members receive attacks; generic actors support isolated tests.
func _living_ally(actor: Node) -> bool:
	return actor is Node2D and actor.has_method("take_damage") and actor.get("current_hp") != null and float(actor.get("current_hp")) > 0.0 and actor.get("is_downed") != true

## Blade width grows gradually with travel instead of abruptly changing hitbox.
func _blade_width(distance: float) -> float:
	return lerpf(5.0, 18.0, clampf(distance / reach, 0.0, 1.0))

## Predict future attack geometry, including moving ally paths and wall-limited blades.
## 性能口径（2026-10-06 实测）：这段是卡顿主因。三名队员每物理帧会做几十次预测
## （`chapter3_laser_escape` 2~20 次 + `_safe_motion` 的 10 个方向各 2 点），每次都要遍历
## 场上全部危险体。原来**每个时间步**都做一次物理查询，5 根火柱时就是每帧上万次
## `intersect_shape`/`cast_motion` 加同样数量的对象分配 → 60fps 下 5 根火柱掉到 46fps、
## 10 根掉到 7fps（`_tools/diagnostics/probe_fx_cost.gd` 实测）。现在：够不着直接退出（零查询），
## 行进方向的墙**只量一次**再按时间线性推进。
func ai_danger_at(point: Vector2, motion: Vector2 = Vector2.ZERO, horizon: float = 0.8) -> float:
	if not is_inside_tree() or is_queued_for_deletion() or _fade_left > 0.0 or kind in ["summon", "platform_lock"]:
		return 0.0
	if kind in ["rupture", "inferno", "order"] and _fired:
		return 0.0
	if kind == "resonance":
		var delay: float = maxf(0.0, warning_duration - _elapsed)
		if delay > horizon:
			return 0.0
		var start: Vector2 = point + motion * delay
		var finish: Vector2 = point + motion * horizon
		var pair: PackedVector2Array = Geometry2D.get_closest_points_between_segments(start, finish, global_position, endpoint)
		return 5.0 if pair[0].distance_to(pair[1]) <= radius + 4.0 else 0.0
	var remaining: float = warning_duration + duration - _elapsed
	var forecast: float = minf(maxf(horizon, 0.0), remaining)
	var steps: int = maxi(1, ceili(forecast / 0.05))
	var extent: float = radius + 6.0
	if kind == "blade":
		extent = _blade_width(_travelled + speed * forecast) + 7.0
	## 够不着的先出局：双方在预报窗内的最大位移都算上，这一步不做任何物理查询。
	var possible_travel: float = (speed + motion.length()) * forecast
	if point.distance_to(global_position) > extent + possible_travel:
		return 0.0
	## 直线行进方向上只量一次墙：撞墙的剑气直接作废，火柱按同一比例线性推进。
	var wall_fraction: float = 1.0
	if kind == "blade" or kind == "roaming_fire":
		wall_fraction = _wall_fraction(global_position, direction * speed * forecast, radius * 0.5)
		if kind == "blade" and wall_fraction < 0.99:
			return 0.0
	for index: int in range(steps + 1):
		var time: float = forecast * float(index) / float(steps)
		var age: float = _elapsed + time - warning_duration
		if age < 0.0 or age > duration:
			continue
		var predicted: Vector2 = point + motion * time
		var center: Vector2 = global_position
		if follow_source and is_instance_valid(source) and source is CharacterBody2D:
			center += (source as CharacterBody2D).velocity * time
		if kind == "blade" or kind == "roaming_fire":
			var travel: float = speed * maxf(0.0, age - maxf(0.0, _elapsed - warning_duration)) * wall_fraction
			if kind == "blade" and _travelled + travel > reach:
				continue
			center += direction * travel
		if kind == "sweep":
			var offset: Vector2 = predicted - center
			if offset.length() <= extent and (full_circle or offset.is_zero_approx() or direction.dot(offset.normalized()) >= 0.5):
				return 5.0 / (1.0 + time)
		elif kind == "wave":
			if absf(predicted.distance_to(center) - radius * age / duration) <= 12.0:
				return 5.0 / (1.0 + time)
		elif kind != "pillar" or not _fired:
			if predicted.distance_to(center) <= extent:
				return 6.0 / (1.0 + time)
	return 0.0

## Circular warnings favor radial escape; sword energy favors perpendicular movement.
func ai_escape_direction(point: Vector2) -> Vector2:
	if kind == "resonance":
		var normal: Vector2 = global_position.direction_to(endpoint).orthogonal()
		return normal if (point - global_position).dot(normal) > 0.0 else -normal
	if kind == "blade":
		var side: Vector2 = direction.orthogonal()
		return side if (point - global_position).dot(side) >= 0.0 else -side
	var outward: Vector2 = global_position.direction_to(point)
	return outward if not outward.is_zero_approx() else Vector2.RIGHT

## 有特效层时只同步代理（位置、透明度）并请求重绘；否则直接画在自身。
func _draw() -> void:
	if is_instance_valid(_proxy):
		_proxy.global_position = global_position.round()
		_proxy.modulate = modulate
		_proxy.queue_redraw()
		return
	_render()

## Draw crimson pixel-like flames, growing blade crescents and readable warning circles.
func _render() -> void:
	_cv = _proxy if is_instance_valid(_proxy) else self
	var red: Color = Color(0.55, 0.015, 0.075, 0.9)
	if kind in ["rupture", "inferno", "resonance", "order"]:
		_draw_battle_skill()
	elif kind == "platform_lock":
		_draw_demon_eyes()
	elif kind == "pillar" and _elapsed < warning_duration:
		_draw_pillar_warning()
	elif _elapsed < warning_duration or kind == "summon":
		_cv.draw_circle(Vector2.ZERO, radius, Color(0.45, 0.02, 0.07, 0.22))
		_cv.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24, red, 2.0)
		if kind not in ["pillar", "roaming_fire"]:
			_cv.draw_line(Vector2(-8, 0), Vector2(8, 0), red, 1.0)
			_cv.draw_line(Vector2(0, -8), Vector2(0, 8), red, 1.0)
	elif kind == "wave":
		if is_instance_valid(_wave_fx):
			return
		var ring: float = radius * clampf((_elapsed - warning_duration) / duration, 0.0, 1.0)
		_cv.draw_arc(Vector2.ZERO, ring, 0.0, TAU, 40, red, 4.0)
		_cv.draw_arc(Vector2.ZERO, maxf(0.0, ring - 4.0), 0.0, TAU, 40, Color(1.0, 0.12, 0.15, 0.7), 1.0)
	elif kind == "sweep":
		if full_circle:
			## 冲刺可伤及身后，保留完整的危险边界。实际旋刃由外观层随武器绘制。
			_cv.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 36, Color(0.9, 0.08, 0.12, 0.5), 1.0)
			return
		var t: float = clampf((_elapsed - warning_duration) / maxf(duration, 0.001), 0.0, 1.0)
		var fade: Color = Color(Color.WHITE, 0.86 * (1.0 - smoothstep(0.65, 1.0, t)))
		StrikeArt.blade(_cv, StrikeArt.Blade.CENTURION, 6 if t < 0.7 else mini(9, 7 + int((t - 0.7) * 10.0)),
			radius, direction.angle(), Vector2.ZERO, fade)
	elif kind == "blade":
		_draw_blade_crescent()
	elif kind == "roaming_fire":
		if not is_instance_valid(_tornado_fx):
			_draw_roaming_tornado()
	elif kind == "pillar":
		if not is_instance_valid(_pillar_fx):
			_draw_planted_flame()

## A filled tapered crescent faces travel direction; sparse pixel embers trail behind it.
func _draw_blade_crescent() -> void:
	var width: float = _blade_width(_travelled)
	var side: Vector2 = direction.orthogonal()
	for index: int in range(7):
		var age: float = fmod(_elapsed * 3.0 + float(index) / 7.0, 1.0)
		var spread: float = sin(float(index) * 4.7) * width * (0.35 + age * 0.2)
		var point: Vector2 = -direction * (width * 0.2 + 4.0 + age * 22.0) + side * spread
		point = (point / 2.0).round() * 2.0
		_cv.draw_rect(Rect2(point, Vector2(2, 2)), Color(0.95, 0.12, 0.08, (1.0 - age) * 0.65))
	var body: PackedVector2Array = _crescent_points(width, 0.85, 0.35)
	_cv.draw_colored_polygon(body, Color(0.55, 0.015, 0.075, 0.95))
	_cv.draw_colored_polygon(_crescent_points(width, 0.77, 0.57), Color.GOLD if damage_kind == &"spell" else Color(1.0, 0.2, 0.18, 0.95))

## Outer and inner boundaries meet at both tips, producing a solid lunar silhouette.
func _crescent_points(width: float, outer_bulge: float, inner_bulge: float) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	var side: Vector2 = direction.orthogonal()
	for index: int in range(17):
		var angle: float = -PI * 0.5 + PI * float(index) / 16.0
		points.append(direction * width * (cos(angle) * outer_bulge - 0.2) + side * width * sin(angle))
	for index: int in range(15, 0, -1):
		var angle: float = -PI * 0.5 + PI * float(index) / 16.0
		points.append(direction * width * (cos(angle) * inner_bulge - 0.2) + side * width * sin(angle))
	return points

## A cylindrical fire tornado keeps equal width from foot to crown; damage stays in the disk.
## 收尾时按 `visual_scale()` 同时收高度与半径——读起来是"被掐灭"，不是凭空消失（用户要求）。
func _draw_roaming_tornado() -> void:
	var shrink: float = visual_scale()
	var height: float = 46.0 * ROAMING_FIRE_HEIGHT_SCALE * shrink
	var width: float = radius * shrink
	_cv.draw_circle(Vector2.ZERO, width, Color(0.45, 0.015, 0.04, 0.48))
	# Back ribbons rotate behind an opaque, constant-width dark crimson core.
	_draw_tornado_ribbons(height, width, false)
	for row: int in range(115):
		var level: float = float(row) * 2.0 * shrink
		var drift: float = sin(level * 0.045 - _elapsed * 3.0) * 2.0
		var edge: float = width * 0.76 + sin(level * 0.7 + _elapsed * 11.0) * 1.5
		var shade: float = 0.16 + 0.06 * sin(level * 0.19 - _elapsed * 7.0)
		var x: float = roundf((drift - edge) / 2.0) * 2.0
		_cv.draw_rect(Rect2(Vector2(x, -level), Vector2(roundf(edge) * 2.0, 2.0)), Color(shade, 0.008, 0.025, 0.94))
		var glow_x: float = roundf((drift + sin(level * 0.12 - _elapsed * 9.0) * 5.0 - 4.0) / 2.0) * 2.0
		_cv.draw_rect(Rect2(Vector2(glow_x, -level), Vector2(8.0, 2.0)), Color(0.42, 0.015, 0.045, 0.8))
	_draw_tornado_ribbons(height, width, true)
	# Sparse rising embers orbit at a fixed radius, never creating an expanding funnel.
	for index: int in range(16):
		var rise: float = fmod(_elapsed * 45.0 + float(index) * 17.0, height + 12.0)
		var turn: float = _elapsed * 6.0 + float(index) * 2.3 + rise * 0.08
		var point: Vector2 = Vector2(sin(turn) * (width + 3.0), -rise + cos(turn) * 3.0)
		point = (point / 2.0).round() * 2.0
		var alpha: float = 0.5 + 0.4 * sin(turn * 1.7)
		_cv.draw_rect(Rect2(point, Vector2(2, 2)), Color(1.0, 0.3, 0.12, alpha))
	_cv.draw_arc(Vector2.ZERO, width, 0.0, TAU, 24, Color(0.85, 0.055, 0.1, 0.8), 2.0)

## Two pixel ribbons wind upward with elliptic depth and front/back occlusion.
func _draw_tornado_ribbons(height: float, width: float, front: bool) -> void:
	for strand: int in range(2):
		for step: int in range(116):
			var level: float = float(step) / 115.0 * height
			var turn: float = level * 0.11 - _elapsed * 10.0 + float(strand) * PI
			var depth: float = cos(turn)
			if (depth >= 0.0) != front:
				continue
			var drift: float = sin(level * 0.045 - _elapsed * 3.0) * 2.0
			var point: Vector2 = Vector2(drift + sin(turn) * width * 0.76, -level + depth * 3.0)
			point = (point / 2.0).round() * 2.0
			var color: Color = Color(0.88, 0.035, 0.08, 0.95) if front else Color(0.32, 0.01, 0.04, 0.8)
			var flicker: float = sin(float(step) * 2.3 + _elapsed * 17.0)
			var flame_length: float = 6.0 + maxf(0.0, flicker) * 6.0
			_cv.draw_rect(Rect2(point - Vector2(2, flame_length * 0.5), Vector2(6, flame_length)), color)
			if front and flicker > 0.55:
				_cv.draw_rect(Rect2(point - Vector2(0, flame_length), Vector2(2, flame_length)), Color(1.0, 0.24, 0.09, 0.85))
			if front and depth > 0.5:
				_cv.draw_rect(Rect2(point, Vector2(2, 4)), Color(1.0, 0.19, 0.08, 0.9))

## 一阶段地火预警：暗红底圈 + 由内向外填满的倒计时圆 + 从圆心裂开的 1px 发光地缝；
## 最后 0.2 秒描边按 15fps 闪亮，读得出"马上喷发"。圆半径就是真实伤害圈。
func _draw_pillar_warning() -> void:
	var ratio: float = clampf(_elapsed / maxf(warning_duration, 0.001), 0.0, 1.0)
	var red: Color = Color(0.55, 0.015, 0.075, 0.9)
	_cv.draw_circle(Vector2.ZERO, radius, Color(0.45, 0.02, 0.07, 0.22))
	var fill: float = roundf(radius * ratio)
	if fill >= 1.0:
		_cv.draw_circle(Vector2.ZERO, fill, Color(0.55, 0.015, 0.075, 0.45))
	# 地缝：固定 4 条（按实例错开角度），逐像素点亮到 ratio 对应的长度
	var base_angle: float = float(get_instance_id() % 97) * 0.37
	for crack: int in range(4):
		var angle: float = base_angle + float(crack) * TAU / 4.0 + sin(float(crack) * 1.9) * 0.4
		var crack_length: float = radius * 0.9 * ratio
		var steps: int = int(crack_length)
		for index: int in range(2, steps):
			var along: float = float(index)
			var wobble: float = sin(along * 0.45 + float(crack) * 2.3) * 1.5
			var point: Vector2 = (Vector2.from_angle(angle) * along + Vector2.from_angle(angle + PI * 0.5) * wobble).floor()
			_cv.draw_rect(Rect2(point, Vector2.ONE), Color(0.95, 0.12, 0.08, 0.9) if index < steps - 2 else Color(1.0, 0.35, 0.25, 1.0))
	var urgent: bool = warning_duration - _elapsed <= 0.2 and int(_elapsed * 15.0) % 2 == 0
	_cv.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 24, Color(1.0, 0.2, 0.18, 1.0) if urgent else red, 2.0)

## 无特效层时的后备：分层弯曲火舌（以 2px 为步进）。
## Compact layered flame tongues curl and taper in two-pixel steps instead of solid bars.
func _draw_planted_flame() -> void:
	_cv.draw_circle(Vector2.ZERO, radius, Color(0.45, 0.015, 0.04, 0.32))
	for tongue: int in range(7):
		var phase: float = _elapsed * 9.0 + float(tongue) * 2.1
		var height: float = 26.0 + sin(phase) * 5.0 + float(tongue % 3) * 5.0
		var center: float = float(tongue - 3) * radius * 0.18
		for row: int in range(ceili(height / 2.0)):
			var level: float = float(row) * 2.0
			var ratio: float = level / height
			var x: float = center + sin(phase + ratio * 3.0) * (1.0 + ratio * 2.0)
			var width: float = 2.0 * maxf(1.0, roundf((1.0 - ratio) * 2.0))
			var point: Vector2 = Vector2(roundf((x - width * 0.5) / 2.0) * 2.0, -level)
			_cv.draw_rect(Rect2(point, Vector2(width, 2)), Color(0.48 + float(tongue % 3) * 0.08, 0.025, 0.06, 0.88))
			if ratio < 0.7 and tongue % 2 == 1:
				_cv.draw_rect(Rect2(point + Vector2(2, 0), Vector2(2, 2)), Color(0.95, 0.15, 0.075, 0.8))
	for index: int in range(5):
		var rise: float = fmod(_elapsed * 22.0 + float(index) * 9.0, 46.0)
		var point: Vector2 = Vector2(sin(float(index) * 2.4 + _elapsed) * radius * 0.7, -rise)
		point = (point / 2.0).round() * 2.0
		_cv.draw_rect(Rect2(point, Vector2(2, 2)), Color(1.0, 0.2, 0.08, (1.0 - rise / 46.0) * 0.7))

## Locked platforms carry blinking, slanted red demon eyes instead of wave warning circles.
func _draw_demon_eyes() -> void:
	var blink: float = 0.3 + 0.7 * pow((sin(_elapsed * 16.0) + 1.0) * 0.5, 0.6)
	for side: float in [-1.0, 1.0]:
		var eye: PackedVector2Array = PackedVector2Array([Vector2(side * 14.0, -31.0), Vector2(side * 2.0, -27.0), Vector2(side * 5.0, -23.0), Vector2(side * 11.0, -24.0)])
		_cv.draw_colored_polygon(eye, Color(0.95, 0.015, 0.06, blink))
		_cv.draw_rect(Rect2(Vector2(side * 8.0 - 1.0, -28.0), Vector2(2, 4)), Color(1.0, 0.35, 0.25, blink))
		_cv.draw_line(Vector2(side * 13.0, -29.0), Vector2(side * 18.0, -34.0), Color(0.7, 0.01, 0.04, blink), 2.0)

## ===== 战斗模式：魔剑与地裂 =====

## 共鸣对每名地面队员单独计时，离开后再进入也不能提前触发。
func _apply_resonance() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var actor: Player = node as Player
		if actor == null or not _living_ally(actor) or source.call("_target_is_elevated", actor):
			continue
		var id: int = actor.get_instance_id()
		var foot: Vector2 = Geometry2D.get_closest_point_to_segment(actor.global_position, global_position, endpoint)
		if foot.distance_to(actor.global_position) <= radius and _elapsed >= float(_hit.get(id, -INF)):
			_hit[id] = _elapsed + 0.8
			actor.receive_attack(damage, &"spell", source)
			PixelFx.spawn(self, BLADE_END_FX, foot, 8.0)

## 内圈覆盖外圈，离开外圈无伤害。
func _burst_damage(distance: float) -> float:
	if distance > radius:
		return 0.0
	return 3.5 if kind == "rupture" and distance <= 20.0 else damage

## 断岳按中心距离二选一，焚城同时从爆炸点射出四道短剑气。
func _burst() -> void:
	_fired = true
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		var actor: Player = node as Player
		if actor == null or not _living_ally(actor):
			continue
		var distance: float = global_position.distance_to(actor.global_position)
		if distance <= radius:
			actor.receive_attack(_burst_damage(distance), damage_kind, source)
	PixelFx.shockwave(self, global_position, radius)
	_pillar_fx = PixelFx.spawn(self, PILLAR_FX, global_position, 20.0)
	if kind == "inferno" and is_instance_valid(source):
		for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
			source.call("_spawn_hazard", "blade", global_position + axis * radius, axis, {"reach": 64.0, "speed": 150.0, "damage_kind": &"spell"})

## 共鸣显示双轨脉冲。断岳标内外圈，焚城标出四条出剑方向，爆发后绘制分叉裂纹。
func _draw_battle_skill() -> void:
	var hot: Color = Color("ff6733")
	var core: Color = Color("ffe091")
	var progress: float = clampf(_elapsed / maxf(warning_duration, 0.001), 0.0, 1.0)
	if kind == "resonance":
		var end: Vector2 = endpoint - global_position
		var side: Vector2 = end.normalized().orthogonal() * radius
		_cv.draw_line(Vector2.ZERO, end, Color(0.6, 0.02, 0.1, 0.32), radius * 2.0)
		for sign_value: float in [-1.0, 1.0]:
			_cv.draw_line(side * sign_value, end + side * sign_value, hot, 2.0)
			_cv.draw_circle(end * (0.5 + 0.5 * sign_value * (1.0 - progress)), 4.0, core)
		if progress >= 1.0:
			_cv.draw_line(Vector2.ZERO, end, hot, 7.0)
			_cv.draw_line(Vector2.ZERO, end, core, 3.0)
			for index: int in range(8):
				var point: Vector2 = end * fmod(_elapsed * 0.8 + index * 0.125, 1.0)
				_cv.draw_line(point - side, point + side, core, 2.0)
		return
	if not _fired:
		_cv.draw_circle(Vector2.ZERO, radius, Color(0.8, 0.04, 0.08, 0.24))
		_cv.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 36, hot, 2.0)
		_cv.draw_arc(Vector2.ZERO, radius * (1.0 - progress), 0.0, TAU, 36, core, 1.5)
		if kind == "rupture":
			_cv.draw_circle(Vector2.ZERO, 20.0, Color(0.8, 0.04, 0.08, 0.4))
			_cv.draw_arc(Vector2.ZERO, 20.0, 0, TAU, 24, core, 2.0)
		else:
			for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
				_cv.draw_dashed_line(axis * radius, axis * (radius + 64.0) if kind == "inferno" else Vector2.ZERO, hot, 2.0, 4.0)
		return
	var fade: float = clampf(1.0 - (_elapsed - warning_duration) / duration, 0.0, 1.0)
	for index: int in range(9):
		var ray: Vector2 = Vector2.from_angle(index * TAU / 9.0) * radius
		var path: PackedVector2Array = [Vector2.ZERO, ray * 0.35, ray.rotated(0.27) * 0.57, ray * 0.96]
		_cv.draw_polyline(path, Color(hot, fade), 4.0)
		_cv.draw_polyline(path, Color(core, fade), 1.0)
