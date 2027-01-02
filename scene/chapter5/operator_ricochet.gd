## ===== 能天使弹射：预告和实弹共用墙面／高台射线，防反继续走原弹体入口 =====
extends "res://scene/chapter5/operator_boss_projectile.gd"

const MAX_BOUNCES: int = 2
const RETAINED_SPEED: float = 0.85
var bounces: int = MAX_BOUNCES ## 剩余可反弹次数。

## 预警与每帧实际航段都截在第一面实体障碍。
static func wall(space: PhysicsDirectSpaceState2D, start: Vector2, end: Vector2) -> Dictionary:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(start, end, 1 | 16)
	query.hit_from_inside = true
	return space.intersect_ray(query)

## 基类普通弹会提前六像素销毁，改为只扫到本帧真实碰撞点；命中单位即收弹。
func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	_ensure_flight_baseline()
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	var start: Vector2 = global_position
	var end: Vector2 = start + direction * speed * delta
	var hit: Dictionary = wall(get_world_2d().direct_space_state, start, end)
	if not hit.is_empty():
		end = hit.position
	var victim: Node2D = null
	var nearest: float = INF
	for entry: Dictionary in _candidates_near(start, end, hit_radius + 1.0):
		if not is_instance_valid(entry.node) or not _eligible(entry.node):
			continue
		var unit: Node2D = entry.node
		var fraction: float = INF
		if unit.has_meta(&"damage_volume_center"):
			fraction = float(unit.call("damage_segment_fraction", start, end, hit_radius))
		else:
			var shape: CollisionShape2D = unit.get_node_or_null("CollisionShape2D") as CollisionShape2D
			if shape == null or shape.disabled:
				continue
			var radius: float = hit_radius + shape.shape.get_rect().size.x * 0.5 * absf(shape.global_scale.x)
			fraction = Geometry2D.segment_intersects_circle(start, end, shape.global_position, radius)
			if start.distance_to(shape.global_position) <= radius:
				fraction = 0.0
		if fraction >= 0.0 and fraction < nearest:
			nearest = fraction
			victim = unit
	if victim != null:
		global_position = start.lerp(end, nearest)
		_on_body_entered(victim)
		return
	global_position = end
	if not hit.is_empty():
		var normal: Vector2 = hit.normal
		FX.burst(get_parent(), &"hit_sniper", end, direction, 0.14)
		if bounces <= 0 or normal.is_zero_approx():
			queue_free()
			return
		direction = direction.bounce(normal)
		global_position += normal * 0.1
		speed *= RETAINED_SPEED
		bounces -= 1
	queue_redraw()
