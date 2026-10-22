## ===== Shared free flight with clear hovering and firing positions =====
extends RefCounted

var _escape: Vector2 = Vector2(INF, INF) ## Retained until the aircraft has fully crossed cover.
var _requested: Vector2 = Vector2(INF, INF) ## Cache a blocked formation or standoff destination.
var _landing: Vector2 = Vector2(INF, INF) ## Nearby open-air destination for the blocked request.
var _shape: CircleShape2D = CircleShape2D.new() ## Clearance around the logical body and gun origin.

## Check actual world cover, including solid platform bodies, without changing flight collisions.
func can_hover(actor: Node2D, point: Vector2) -> bool:
	var room: Node = actor.get_parent()
	while room != null:
		var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
		if ground != null:
			var used: Rect2i = ground.get_used_rect()
			if used.has_area() and not used.has_point(ground.local_to_map(ground.to_local(point))):
				return false
			break
		room = room.get_parent()
	_shape.radius = 12.0
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = _shape
	query.transform = Transform2D(0.0, point + Vector2(0.0, -4.0))
	query.collision_mask = 1 | 16
	var space: PhysicsDirectSpaceState2D = actor.get_world_2d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return false
	if actor.has_meta(&"damage_volume_center"):
		var area: Area2D = actor.get_node("ToachDamageArea") as Area2D
		var fitted: CollisionShape2D = area.get_node("CollisionShape2D") as CollisionShape2D
		var center: Vector2 = actor.get_meta(&"damage_volume_center") as Vector2
		var sprite: AnimatedSprite2D = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
		center.x *= -1.0 if sprite.flip_h else 1.0
		query.shape = fitted.shape
		query.transform = Transform2D(0.0, point + center)
		query.margin = 6.0
		return space.intersect_shape(query, 1).is_empty()
	return true

## Cross cover continuously; replace covered stopping points with a nearby open position.
func movement_goal(actor: CharacterBody2D, desired: Vector2) -> Vector2:
	if not can_hover(actor, actor.global_position):
		## 已贴近旧越障点（小于移动阈值）却仍不可悬停：从当前位置重算，避免停在障碍边缘。
		if not _escape.is_finite() or not can_hover(actor, _escape) or actor.global_position.distance_to(_escape) <= 4.0:
			var heading: Vector2 = actor.global_position.direction_to(desired)
			if heading.is_zero_approx():
				heading = actor.velocity.normalized() if actor.velocity.length() > 1.0 else Vector2.RIGHT
			_escape = _find_open(actor, actor.global_position, heading, true)
		return _escape
	_escape = Vector2(INF, INF)
	if can_hover(actor, desired):
		return desired
	if not _landing.is_finite() or _requested.distance_to(desired) > 8.0 or not can_hover(actor, _landing):
		_requested = desired
		_landing = _find_open(actor, desired, desired.direction_to(actor.global_position), false)
	return _landing

## Prefer a complete crossing along the flight heading; search rings for obstructed endpoints.
func _find_open(actor: Node2D, origin: Vector2, heading: Vector2, crossing: bool) -> Vector2:
	if crossing:
		for step: int in range(1, 33):
			var forward: Vector2 = origin + heading * float(step * 16)
			if can_hover(actor, forward):
				return forward
	var facing: Vector2 = heading if not heading.is_zero_approx() else Vector2.RIGHT
	for ring: int in range(1, 33):
		for index: int in range(16):
			var candidate: Vector2 = origin + facing.rotated(float(index) * TAU / 16.0) * float(ring * 16)
			if can_hover(actor, candidate):
				return candidate
	return actor.global_position
