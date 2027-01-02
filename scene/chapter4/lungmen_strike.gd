## ===== 龙门合击、盾推与赤霄连斩，动作与预警共用物理时钟 =====
extends Node2D

const FX: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")
const SHIELD: SpriteFrames = preload("res://resources/animation/floor4/spinning_shield.tres")
const SWORD: SpriteFrames = preload("res://resources/animation/floor4/sword_energy.tres")
const RED: Color = Color(1.0, 0.28, 0.18, 0.8)
const BLUE: Color = Color(0.55, 0.9, 1.0)
var leader: Variant
var guard: Variant
var target: Node2D
var kind: String
var stage: String
var age: float
var duration: float
var axis: Vector2
var start: Vector2
var aim: Vector2
var hits: Dictionary = {}
var cut: int = 0
var _camera: Camera2D
var _kick: Vector2 = Vector2.ZERO
var _poses: Dictionary = {}

## 脚点在世界坐标中推进，预警层不继承角色缩放。
func begin(actor: Node2D, move: String, victim: Node2D, partner: Node2D) -> void:
	leader = actor
	guard = partner if partner != null else actor
	target = victim
	kind = move
	z_index = 8
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group(&"chapter3_hazard")
	for unit: Variant in [leader, guard]:
		if unit.strike == self:
			continue
		unit._cancel_swing()
		unit.strike = self
		unit.action = &"tech"
		unit.set_meta(&"battle_busy", true)
		_poses[unit] = unit.animated_sprite.scale
	_aim_from(guard)
	if kind in ["pair", "shield"]:
		_enter("brace", 1.0)
	elif kind == "return":
		_enter("parry", 0.6)
	else:
		_enter("ready", 0.8)

## 切换阶段时锁朝向，同一段位移仅结算一次。
func _enter(next: String, seconds: float) -> void:
	stage = next
	duration = seconds
	age = 0.0
	hits.clear()
	for unit: Variant in _poses:
		unit.facing = axis
		unit._pose(&"attack")
		unit.animated_sprite.pause()
		unit.animated_sprite.frame = 3 if next in ["dash", "impact"] else 6 if next == "recover" else 1
		if next in ["brace", "push"] and unit == leader and kind == "pair":
			unit._pose(&"move")
		if next == "push" and unit == guard:
			unit.animated_sprite.rotation = 0.15 * axis.x
	if next == "jump" and is_instance_valid(target):
		set_meta(&"battle_mark_id", target.get_instance_id())
		add_to_group(&"battle_warning")
	elif is_in_group(&"battle_warning"):
		remove_from_group(&"battle_warning")
	queue_redraw()

## 重新锁定只发生在每段起手与跃起前段。
func _aim_from(unit: Node2D) -> void:
	if is_instance_valid(target) and leader._target_alive(target):
		aim = target.global_position
	axis = unit.global_position.direction_to(aim)
	if axis.is_zero_approx():
		axis = Vector2.DOWN

## 从正面经过盾面的攻击才能获得减伤，陈离开盾后不再受保护。
func damage_scale(unit: Node2D, source: Node) -> float:
	if stage == "parry":
		return 0.0
	if stage not in ["brace", "push"] or not source is Node2D:
		return 1.0
	var offset: Vector2 = (source as Node2D).global_position - guard.global_position
	if axis.dot(offset) <= 0.0:
		return 1.0
	if unit != guard:
		var behind: Vector2 = unit.global_position - guard.global_position
		if behind.dot(axis) > 0.0 or absf(behind.cross(axis)) > 40.0:
			return 1.0
	return 0.1 if kind == "pair" else 0.4

## 单帧按剩余时间封顶，撞墙不补位移。
func advance(delta: float) -> void:
	if not is_instance_valid(guard) or guard.is_dead or guard.status.is_stunned() or guard.is_attack_suppressed():
		cancel()
		return
	var dt: float = minf(delta, duration - age)
	age += dt
	var t: float = age / duration
	queue_redraw()
	match stage:
		"brace":
			if kind == "pair":
				_follow(dt)
			if t >= 1.0:
				_enter("push", 1.2 if kind == "pair" else 1.5)
		"push":
			var collision: KinematicCollision2D = guard.move_and_collide(axis * dt * (160.0 if kind == "pair" else 120.0))
			_sweep(guard, guard.global_position - axis * 6.0, guard.global_position + axis * 18.0, 40.0, 1.5 if kind == "pair" else 2.0, true)
			if kind == "pair":
				_follow(dt)
			if collision != null or t >= 1.0:
				if kind == "pair":
					_enter("spring", 0.25)
				else:
					_enter("recover", 2.0 if collision != null else 0.45)
		"spring":
			guard.animated_sprite.rotation = 0.0
			guard.animated_sprite.scale.y = _poses[guard].y * (1.0 - 0.32 * sin(PI * t))
			leader.move_and_collide((guard.global_position - leader.global_position).limit_length(180.0 * dt))
			leader.animated_sprite.position.y = -16.0 * t
			if t >= 1.0:
				start = leader.global_position
				_landing()
				_enter("jump", 0.9)
		"jump":
			if age <= 0.3:
				_landing()
			leader.move_and_collide(start.lerp(aim, t) - leader.global_position)
			leader.animated_sprite.position.y = -16.0 * (1.0 - t) - 66.0 * sin(t * PI)
			leader.animated_sprite.rotation = axis.x * (0.8 * t - 0.5)
			leader.animated_sprite.frame = 1 if t < 0.80 else 2
			if t >= 1.0:
				_land()
		"impact":
			_shake()
			if t >= 1.0:
				for angle: float in [-0.6, 0.0, 0.6]:
					_sweep(leader, aim, aim + axis.rotated(angle) * 112.0, 9.0, 2.0, false, &"spell")
				_enter("recover", 2.5)
		"ready", "parry", "interval":
			if t >= 1.0:
				start = leader.global_position
				_enter("dash", 0.28)
				FX.spawn_thrust(leader, axis, 112.0)
				if kind == "return":
					_sweep(leader, start, start + axis * 160.0, 13.0, 2.0, false)
		"dash":
			var before: Vector2 = leader.global_position
			var wall: KinematicCollision2D = leader.move_and_collide(axis * dt * 400.0)
			_sweep(leader, before - axis * 5.0, leader.global_position + axis * 10.0, 17.0, 2.0, false)
			if wall != null or t >= 1.0:
				cut += 1
				_aim_from(leader)
				if kind == "return":
					_enter("recover", 0.5)
				elif cut == 1:
					_enter("interval", 0.5)
				else:
					_enter("sweep", 0.8)
		"sweep":
			if t >= 1.0:
				FX.spawn(leader, axis, 64.0, FX.BLUE_WHITE)
				for victim: Node2D in _targets(leader):
					var offset: Vector2 = victim.global_position - leader.global_position
					if offset.length() <= 64.0 and offset.dot(axis) >= 0.0:
						leader._hit_target(victim, 3.0, leader._weakpoint_kind(victim, 3.0))
				_enter("recover", 1.5)
		"recover":
			if t >= 1.0:
				cancel()

## 陈沿盾后槽位移动，受实际地形阻挡。
func _follow(dt: float) -> void:
	var offset: Vector2 = guard.global_position - axis * 22.0 - leader.global_position
	leader.move_and_collide(offset.limit_length(260.0 * dt))
	leader.animated_sprite.rotation = 0.14 * axis.x

## 最后六成秒不再修改落点，碰撞检测防止跳入墙内。
func _landing() -> void:
	if is_instance_valid(target) and leader._target_alive(target) and not leader._target_on_platform(target):
		aim = target.global_position
	var motion: Vector2 = (aim - start).limit_length(256.0)
	var collision: KinematicCollision2D = leader.move_and_collide(start + motion - leader.global_position, true)
	aim = leader.global_position + collision.get_travel() if collision != null else start + motion

## 内外圈只取一档，地裂以命中位置起算。
func _land() -> void:
	leader.animated_sprite.position = Vector2.ZERO
	leader.animated_sprite.rotation = 0.0
	aim = leader.global_position
	_enter("impact", 0.45)
	FX.spawn(leader, axis, 56.0, FX.BLUE_WHITE)
	for victim: Node2D in _targets(leader):
		var distance: float = aim.distance_to(victim.global_position)
		if distance <= 24.0:
			leader._hit_target(victim, 4.0, leader._weakpoint_kind(victim, 4.0))
		elif distance <= 56.0:
			leader._hit_target(victim, 2.0, &"direct")
	_camera = get_viewport().get_camera_2d()
	var stop: Node = get_node_or_null("/root/HitStop")
	if stop != null:
		stop.call("request", 0.06)

## 仅叠加短暂相机偏移，撤销时保留跟随系统原始偏移。
func _shake() -> void:
	if is_instance_valid(_camera):
		_camera.offset -= _kick
		_kick = Vector2(sin(age * 138.0), cos(age * 102.0)) * 3.0 * maxf(0.0, 1.0 - age * 5.0)
		_camera.offset += _kick

## 复用演员对高台、墙与存活的真实判断。
func _targets(unit: Variant) -> Array[Node2D]:
	var result: Array[Node2D] = []
	for victim: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support"):
		if unit._target_alive(victim) and not unit._target_on_platform(victim) and unit._visible_target(victim):
			result.append(victim)
	return result

## 沿线矩形检测，击退交给队员自身碰撞移动。
func _sweep(unit: Variant, a: Vector2, b: Vector2, width: float, amount: float, push: bool, damage: StringName = &"") -> void:
	for victim: Node2D in _targets(unit):
		if hits.has(victim) or not _inside(victim.global_position, a, b, width):
			continue
		hits[victim] = true
		unit._hit_target(victim, amount, &"direct" if push else damage if damage != &"" else unit._weakpoint_kind(victim, amount))
		if push and victim.has_method("receive_forced_displacement"):
			victim.call("receive_forced_displacement", axis * 50.0, 0.3)

## 线段投影不延伸到身后。
func _inside(point: Vector2, a: Vector2, b: Vector2, width: float) -> bool:
	var dir: Vector2 = a.direction_to(b)
	var along: float = (point - a).dot(dir)
	return along >= 0.0 and along <= a.distance_to(b) and absf((point - a).cross(dir)) <= width

## 死亡、转阶段和眩晕从任何动作恢复，并同步释放另一名演员。
func cancel() -> void:
	if is_queued_for_deletion():
		return
	if is_instance_valid(_camera):
		_camera.offset -= _kick
	for unit: Variant in _poses:
		if is_instance_valid(unit) and unit.strike == self:
			unit.strike = null
			unit.remove_meta(&"battle_busy")
			unit.animated_sprite.position = Vector2.ZERO
			unit.animated_sprite.rotation = 0.0
			unit.animated_sprite.scale = _poses[unit]
			unit.action = &"idle"
			unit._attack_left = 0.65
			unit._pose(&"move")
	hide()
	queue_free()

## 警告几何与实际命中共用轴线，AI能从侧边撤离。
func ai_danger_at(point: Vector2, motion: Vector2, horizon: float) -> float:
	if is_queued_for_deletion() or not is_instance_valid(guard):
		return 0.0
	for probe: Vector2 in [point, point + motion * horizon]:
		match stage:
			"brace", "push":
				if _inside(probe, guard.global_position - axis * 6.0, guard.global_position + axis * _reach(), 44.0):
					return 1.0
			"ready", "parry", "interval", "dash":
				if _inside(probe, global_position, global_position + axis * _reach(), 21.0):
					return 1.0
			"jump", "impact":
				if stage == "jump" and aim.distance_to(probe) <= 60.0:
					return 1.0
				for angle: float in [-0.6, 0.0, 0.6]:
					if _inside(probe, aim, aim + axis.rotated(angle) * 112.0, 12.0):
						return 1.0
			"sweep":
				if global_position.distance_to(probe) <= 68.0 and axis.dot(probe - global_position) >= 0.0:
					return 1.0
	return 0.0

## 随真实冲刺进度缩短剩余危险带。
func _reach() -> float:
	if stage in ["brace", "push"]:
		return (192.0 if kind == "pair" else 180.0) * (1.0 - age / duration if stage == "push" else 1.0) + 18.0
	return 160.0 if stage == "parry" else 112.0 * (1.0 - age / duration if stage == "dash" else 1.0) + 10.0

## 带边线与行进箭头的窄色带。
func _lane(origin: Vector2, length: float, width: float, tint: Color) -> void:
	var edge: Vector2 = axis.orthogonal() * width
	var end: Vector2 = origin + axis * length
	draw_colored_polygon(PackedVector2Array([origin + edge, end + edge, end - edge, origin - edge]), Color(tint, 0.16))
	for sign_value: float in [-1.0, 1.0]:
		draw_line(origin + edge * sign_value, end + edge * sign_value, tint, 1.0)
	for index: int in range(3):
		var tip: Vector2 = origin + axis * length * (0.25 * index + 0.2 + 0.2 * age / duration)
		draw_polyline(PackedVector2Array([tip - axis * 6.0 + edge * 0.28, tip, tip - axis * 6.0 - edge * 0.28]), tint, 2.0)

## 角色动作叠加原有盾牌与剑光，落点和裂缝均给出完整预警。
func _draw() -> void:
	if not is_instance_valid(guard) or is_queued_for_deletion():
		return
	var t: float = age / duration
	var center: Vector2 = to_local(aim)
	var shield: Vector2 = to_local(guard.global_position)
	match stage:
		"brace", "push", "spring":
			if stage != "spring":
				_lane(shield, _reach(), 40.0, RED)
			var raised: float = minf(t * 2.0, 1.0) if stage == "brace" else 1.0
			var pivot: Vector2 = shield + axis * 21.0 + Vector2.UP * (7.0 + raised * 6.0)
			draw_set_transform(pivot, axis.angle() + PI * 0.5 if stage != "spring" else 0.0, Vector2(1.0, 0.4 if stage == "spring" else 1.0))
			draw_texture_rect(SHIELD.get_frame_texture(&"loop", 0), Rect2(-16, -16, 32, 32), false)
			draw_arc(Vector2.ZERO, 18.0, -2.75, -0.39, 26, FX.GREEN_WHITE, 2.0)
			draw_set_transform(Vector2.ZERO)
		"ready", "parry", "interval", "dash":
			_lane(Vector2.ZERO, _reach(), 17.0, RED)
			if t > 0.0:
				StrikeArt.blade(self, StrikeArt.Blade.BLUE_STEEL, StrikeArt.blade_pose(t * 3.0),
					23.0, axis.angle(), Vector2(0, -12), BLUE)
			if stage == "dash" and kind == "return":
				draw_set_transform(Vector2(0, -10), axis.angle())
				draw_texture_rect(SWORD.get_frame_texture(&"loop", 0), Rect2(-30, -10, 85, 20), false)
				draw_set_transform(Vector2.ZERO)
		"sweep":
			var sector: PackedVector2Array = PackedVector2Array([Vector2.ZERO])
			for i: int in range(33):
				sector.append(axis.rotated(PI * (i / 32.0 - 0.5)) * 64.0)
			draw_colored_polygon(sector, Color(RED, 0.22))
			draw_arc(Vector2.ZERO, 64.0, axis.angle() - PI * 0.5, axis.angle() + PI * 0.5, 32, RED, 2.0)
		"jump":
			for radius: float in [56.0, 24.0]:
				draw_circle(center, radius, Color(RED, 0.15))
				draw_arc(center, radius, 0.0, TAU, 48, RED if age >= 0.3 else BLUE, 2.0)
			draw_arc(center, 56.0 * (1.0 - t), 0.0, TAU, 40, Color.WHITE, 1.0)
			_draw_blade(t)
		"impact":
			for i: int in range(24):
				var ray: Vector2 = Vector2.from_angle(i * TAU / 24.0)
				var point: Vector2 = center + ray * (8.0 + t * (32 + i % 5 * 8)) + Vector2.UP * sin(PI * t) * (8 + i % 4 * 5)
				draw_line(point, point + ray * 5.0, Color(BLUE if i % 2 else Color("#ffce76"), 1.0 - t), 2.0)
				draw_rect(Rect2(point + ray * 3.0, Vector2(3, 3)), Color("#534b48"))
	if stage == "impact" or (stage == "recover" and kind == "pair" and age < 0.5):
		for angle: float in [-0.6, 0.0, 0.6]:
			var ray: Vector2 = axis.rotated(angle)
			var points: PackedVector2Array = PackedVector2Array([center])
			for i: int in range(1, 9):
				points.append(center + ray * i * 14.0 + ray.orthogonal() * sin(i * 2.4) * 4.0)
			draw_polyline(points, Color(RED, 0.22) if stage == "impact" else Color("#293447"), 16.0 if stage == "impact" else 6.0)
			draw_polyline(points, RED if stage == "impact" else BLUE, 2.0)

## 刀柄偏到脸侧，双臂与护手围绕同一握点，刃尖按下劈角度走弧线。
func _draw_blade(t: float) -> void:
	var body: Vector2 = leader.animated_sprite.position
	var side: float = -1.0 if axis.x < -0.1 else 1.0
	var swing: float = smoothstep(0.70, 0.995, t)
	var hand: Vector2 = body + Vector2(side * (8.0 + 4.0 * swing), -23.0 + 12.0 * swing)
	var blade: Vector2 = Vector2.UP.rotated(side * lerpf(-0.17, 2.12, swing))
	var normal: Vector2 = blade.orthogonal()
	var grip: Color = Color("#182339")
	var hot: Color = Color("#ed3941")
	var tip: Vector2 = hand + blade * 33.0
	if swing > 0.01:
		var previous: Vector2 = Vector2.UP.rotated(side * (-0.17 + swing * 1.5))
		draw_colored_polygon(PackedVector2Array([hand, hand + previous * 32.0, tip]), Color(hot, 0.42))
	for sign_value: float in [-1.0, 1.0]:
		var arm: Vector2 = body + Vector2(side * 3.0 + sign_value * 3.0, -14.0)
		var palm: Vector2 = hand + blade * sign_value * 2.0
		draw_line(arm, palm, grip, 4.0)
		draw_line(arm, palm, Color("#566289"), 1.5)
		draw_circle(palm, 1.7, Color("#f3d1bc"))
	draw_line(hand - blade * 6.0, hand + blade * 4.0, grip, 2.0)
	var hilt: Vector2 = hand + blade * 4.0
	draw_line(hilt - normal * 4.0, hilt + normal * 4.0, Color("#f9c678"), 2.0)
	draw_colored_polygon(PackedVector2Array([hilt - normal * 2.0, tip - normal, tip + blade * 3.0, hilt + normal * 2.0]), hot)
	draw_line(hilt + normal, tip, Color("#fff1d4"), 1.2)
