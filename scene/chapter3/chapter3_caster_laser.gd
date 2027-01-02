## ===== Finite red caster sweep with a readable warning =====
extends Node2D

var source: Enemy = null ## Owner controls cancellation and origin.
var target: Node2D = null ## Locked live ally; no instant retargeting.
var direction: Vector2 = Vector2.RIGHT ## Starts deliberately off target.
var reach: float = 130.0 ## Finite weapon distance in world pixels.
var warning_duration: float = 0.7 ## Harmless aim warning.
var sweep_duration: float = 1.1 ## Limited firing duration.
var turn_speed: float = deg_to_rad(22.5) ## Slow tracking, radians per second（45→22.5，移动速度减半，用户要求）。
var hit_interval: float = 0.3 ## Shared damage cadence, independent of frame rate.
var damage: float = 1.0 ## Ordinary spell hit.
var source_offset: Vector2 = Vector2.ZERO ## Muzzle offset relative to the moving source.
var attacker_team: String = "enemy" ## Shared laser can also target temporary fourth-floor support.
var _elapsed: float = 0.0 ## Lifetime clock.
var _hit_left: float = 0.0 ## Next damage beat.
var _endpoint: Vector2 = Vector2.ZERO ## Wall-clipped local beam endpoint.
var _proxy: Node2D = null ## 像素特效层（over 层）里的绘制代理：光束按世界像素栅格画。
var _cv: CanvasItem = null ## 本次绘制目标。
var palette: PackedColorArray = [
	Color(1.0, 0.15, 0.2), Color(1.0, 0.2, 0.25), Color(0.9, 0.05, 0.12), Color(1.0, 0.16, 0.2),
	Color(1.0, 0.8, 0.76), Color(1.0, 0.3, 0.22),
]

## Keep warning and beam visible over terrain and register room cleanup.
## 只有敌方激光登记为危险体：我方萨卡兹术士的激光不让我方AI躲避。
func _ready() -> void:
	z_index = 8
	if attacker_team == "enemy":
		add_to_group(&"chapter3_hazard")
	_proxy = PixelFx.proxy_for(self, palette, &"over")
	if _proxy != null:
		_proxy.draw.connect(_render)
	_update_beam()

## 是否已越过无害预警、进入真实扫射（截击判定"已释放"以此为准，不看施法者的准备倒计时）。
func is_released() -> bool:
	return _elapsed >= warning_duration

## Stop immediately on silence/death, then track only during the live sweep.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(source) or source.is_dead or source.is_attack_suppressed():
		queue_free()
		return
	delta *= source.get_centurion_attack_multiplier()
	var previous: float = _elapsed
	_elapsed += delta
	if _elapsed >= warning_duration + sweep_duration:
		queue_free()
		return
	if previous < warning_duration and _elapsed >= warning_duration:
		source._show_release(direction, false, source.global_position + source_offset)
	var active_delta: float = maxf(0.0, _elapsed - maxf(previous, warning_duration))
	if active_delta > 0.0 and is_instance_valid(target) and target.current_hp > 0.0 and target.get("is_downed") != true:
		var desired: float = (source.global_position + source_offset).direction_to(target.global_position).angle()
		var difference: float = wrapf(desired - direction.angle(), -PI, PI)
		direction = direction.rotated(clampf(difference, -turn_speed * active_delta, turn_speed * active_delta))
	_update_beam()
	if active_delta > 0.0:
		_hit_left -= active_delta * preload("res://scene/chapter5/chapter5_boss_auras.gd").attack_rate_scale(source)
		if _hit_left <= 0.0:
			_hit_left = hit_interval
			_apply_hit()
	queue_redraw()

## World walls clip the finite ray; platform collision deliberately does not.
func _update_beam() -> void:
	if not is_instance_valid(source):
		return
	global_position = source.global_position + source_offset
	_endpoint = direction.normalized() * reach
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, global_position + _endpoint, 1)
	var result: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	if not result.is_empty():
		_endpoint = Vector2(result["position"]) - global_position

## Each beat uses the same finite beam for players and opposing temporary support.
## 我方激光（attacker_team 非 enemy）只扫敌方：Boss走Boss受伤入口，编队成员走阵营受伤入口。
func _apply_hit() -> void:
	if attacker_team != "enemy":
		_apply_support_hit()
		return
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player")
	if source.has_method("outgoing_damage_bonus"):
		candidates.append_array(get_tree().get_nodes_in_group(&"chapter4_support"))
	var hit_damage: float = damage + (float(source.call("outgoing_damage_bonus", &"spell")) if source.has_method("outgoing_damage_bonus") else 0.0)
	for candidate: Node in candidates:
		var actor: Node2D = candidate as Node2D
		if actor == null or actor.get("is_dead") == true or actor.get("is_downed") == true or float(actor.get("current_hp")) <= 0.0:
			continue
		var offset: Vector2 = actor.global_position - global_position
		var projection: float = offset.dot(direction)
		if projection < 0.0 or projection > _endpoint.length():
			continue
		if offset.distance_to(direction * projection) <= 6.0:
			if actor is Player and attacker_team == "enemy":
				actor.receive_attack(hit_damage, &"spell", source)
			elif actor.has_method("take_unit_damage"):
				actor.call("take_unit_damage", hit_damage, &"spell", attacker_team)

## 我方激光一跳：同一条有限光束上的全部存活敌人各受一次法术伤害。
func _apply_support_hit() -> void:
	for candidate: Node in get_tree().get_nodes_in_group(&"enemy"):
		var actor: Node2D = candidate as Node2D
		if actor == null or actor.get("is_dead") == true or actor.is_queued_for_deletion():
			continue
		var offset: Vector2 = actor.global_position - global_position
		var projection: float = offset.dot(direction)
		if projection < 0.0 or projection > _endpoint.length() or offset.distance_to(direction * projection) > 6.0:
			continue
		if actor.has_method("receive_boss_damage"):
			actor.call("receive_boss_damage", damage, source, &"spell", false, 1.0)
		elif actor.has_method("take_unit_damage"):
			actor.call("take_unit_damage", damage, &"spell", attacker_team)
		elif actor is Enemy:
			(actor as Enemy)._take_damage(damage, null, &"spell")

## 有特效层时同步代理后重绘，否则画在自身。
func _draw() -> void:
	if is_instance_valid(_proxy):
		_proxy.global_position = global_position.round()
		_proxy.queue_redraw()
		return
	_render()

## Thin warning becomes a bright red beam with a compact muzzle flare.
func _render() -> void:
	_cv = _proxy if is_instance_valid(_proxy) else self
	if _elapsed < warning_duration:
		_cv.draw_line(Vector2.ZERO, _endpoint, Color(palette[0], 0.55), 1.0)
		_cv.draw_circle(_endpoint, 3.0, Color(palette[1], 0.6))
	else:
		_cv.draw_line(Vector2.ZERO, _endpoint, Color(palette[2], 0.55), 6.0)
		_cv.draw_line(Vector2.ZERO, _endpoint, palette[3], 3.0)
		_cv.draw_line(Vector2.ZERO, _endpoint, palette[4], 1.0)
		_cv.draw_circle(Vector2.ZERO, 3.0, palette[5])
		_cv.draw_circle(_endpoint, 3.0, palette[5])


## Predict live beam danger using the same finite, wall-clipped geometry as damage.
func ai_danger_at(point: Vector2, motion: Vector2 = Vector2.ZERO, horizon: float = 0.8) -> float:
	if is_queued_for_deletion() or not is_instance_valid(source) or source.is_dead or source.is_attack_suppressed():
		return 0.0
	var remaining: float = warning_duration + sweep_duration - _elapsed
	if remaining <= 0.0 or not is_inside_tree():
		return 0.0
	var duration: float = minf(maxf(horizon, 0.0), remaining)
	var steps: int = maxi(1, ceili(duration / 0.1))
	var risk: float = 0.0
	for index: int in range(steps + 1):
		var time: float = duration * float(index) / float(steps)
		if _elapsed + time < warning_duration or _elapsed + time >= warning_duration + sweep_duration:
			continue
		var heading: Vector2 = direction.normalized()
		var active_time: float = maxf(0.0, _elapsed + time - warning_duration) - maxf(0.0, _elapsed - warning_duration)
		if is_instance_valid(target) and target.current_hp > 0.0 and target.get("is_downed") != true:
			var planned_velocity: Vector2 = motion if point.distance_squared_to(target.global_position) <= 1.0 else (target.get("velocity") as Vector2)
			var predicted_target: Vector2 = target.global_position + planned_velocity * time
			var difference: float = wrapf((source.global_position + source_offset).direction_to(predicted_target).angle() - heading.angle(), -PI, PI)
			heading = heading.rotated(clampf(difference, -turn_speed * active_time, turn_speed * active_time))
		var predicted: Vector2 = point + motion * time
		var offset: Vector2 = predicted - (source.global_position + source_offset)
		var projection: float = offset.dot(heading)
		if projection < 0.0 or projection > reach or absf(offset.cross(heading)) > 10.0:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(source.global_position + source_offset, source.global_position + source_offset + heading * reach, 1)
		var wall: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
		if not wall.is_empty() and (source.global_position + source_offset).distance_to(wall["position"]) < projection:
			continue
		risk = maxf(risk, 6.0 / (1.0 + time))
	return risk

## Match the shared AI risk argument order without duplicating beam geometry.
func danger_at(point: Vector2, horizon: float, motion: Vector2 = Vector2.ZERO) -> float:
	return ai_danger_at(point, motion, horizon)

## Prefer escaping across the beam instead of running along its tracking direction.
func ai_escape_direction(point: Vector2) -> Vector2:
	var sideways: Vector2 = direction.normalized().orthogonal()
	return sideways if (point - global_position).dot(sideways) >= 0.0 else -sideways
