## ===== Chapter-four strategic priorities, separate from per-actor weapon self-defense =====
extends RefCounted
class_name Chapter4Tactics

const GUARD_RADIUS: float = 112.0 ## Fight near a defended gate or checkpoint without chasing decoys.
const GUARD_DISTANCE: float = 64.0 ## Stand outside the door while protecting its approach.

## Route first for ordinary formations; lost-gate reinforcement overrides ordinary doctrine.
static func goal(unit: Chapter4Unit, doors: Array[Chapter4Door], friendlies: Array[Node2D]) -> Vector2:
	unit.priority_target = null
	unit.advance_checkpoints()
	if unit.checkpoints_pending():
		unit.tactical_mode = "checkpoints"
		unit.objective_position = unit.checkpoint_route[unit.checkpoint_index]
		return unit.objective_position
	if not unit.response_gate_id.is_empty():
		for door: Chapter4Door in doors:
			if door.gate_id != unit.response_gate_id or not door.initial_blue:
				continue
			var target: Node2D = nearest_friendly(door.global_position, friendlies, GUARD_RADIUS)
			if target != null or door.captured:
				return lost_gate_goal(unit, door, target)
			unit.response_gate_id = ""
			break
	if unit.category.ends_with("squad") or unit.team == "support":
		var door: Chapter4Door = nearest_door(unit.center(), doors, unit.team == "enemy")
		if door != null:
			if unit.team == "enemy":
				return lost_gate_goal(unit, door, nearest_friendly(door.global_position, friendlies, GUARD_RADIUS))
			unit.tactical_mode = "enter_blue"
			unit.objective_position = door.global_position
			return door.global_position
		return chase_goal(unit, friendlies)
	var threatened: Chapter4Door = null
	var threat: Node2D = null
	var best: float = INF
	for door: Chapter4Door in doors:
		if not door.initial_blue or door.captured:
			continue
		var target: Node2D = nearest_friendly(door.global_position, friendlies, GUARD_RADIUS)
		var distance: float = unit.center().distance_squared_to(door.global_position)
		if target != null and distance < best:
			best = distance
			threatened = door
			threat = target
	if threatened != null:
		return protect_goal(unit, threatened, threat)
	if unit.post_route_order == "chase":
		return chase_goal(unit, friendlies)
	if unit.post_route_order == "hold_key" and unit.key_position.is_finite():
		unit.tactical_mode = "hold_key"
		unit.objective_position = unit.key_position
		var target: Node2D = nearest_friendly(unit.key_position, friendlies, GUARD_RADIUS)
		unit.priority_target = weakref(target) if target != null else null
		return target.global_position if target != null else unit.key_position
	var defended: Chapter4Door = nearest_door(unit.center(), doors, false)
	if defended != null:
		return protect_goal(unit, defended, null)
	var lost: Chapter4Door = nearest_door(unit.center(), doors, true)
	if lost != null:
		return lost_gate_goal(unit, lost, nearest_friendly(lost.global_position, friendlies, GUARD_RADIUS))
	return chase_goal(unit, friendlies)

## Clear defenders of the assigned lost gate before entering its recapture area.
static func lost_gate_goal(unit: Chapter4Unit, door: Chapter4Door, target: Node2D) -> Vector2:
	unit.tactical_mode = "clear_gate" if target != null else "recapture"
	unit.objective_position = door.global_position
	unit.priority_target = weakref(target) if target != null else null
	return target.global_position if target != null else door.global_position

## Defend surviving blue doors from nearby friendlies, staying at their outside approach otherwise.
static func protect_goal(unit: Chapter4Unit, door: Chapter4Door, target: Node2D) -> Vector2:
	unit.tactical_mode = "protect_blue"
	unit.objective_position = door.global_position
	unit.priority_target = weakref(target) if target != null else null
	if target != null:
		return target.global_position
	var outward: Vector2 = door.global_position.direction_to(unit.center())
	if outward.length_squared() < 0.01:
		outward = Vector2.DOWN
	return door.global_position + outward * GUARD_DISTANCE

## Chase any living friendly unit, rather than always the controlled player.
static func chase_goal(unit: Chapter4Unit, friendlies: Array[Node2D]) -> Vector2:
	unit.tactical_mode = "chase"
	unit.objective_position = Vector2(INF, INF)
	var target: Node2D = nearest_friendly(unit.center(), friendlies)
	unit.priority_target = weakref(target) if target != null else null
	return target.global_position if target != null else unit.center()

## Gate ownership selects the objective; initial support doors never become enemy goals.
static func nearest_door(point: Vector2, doors: Array[Chapter4Door], captured: bool) -> Chapter4Door:
	var result: Chapter4Door = null
	var best: float = INF
	for door: Chapter4Door in doors:
		if not door.initial_blue or door.captured != captured:
			continue
		var distance: float = point.distance_squared_to(door.global_position)
		if distance < best:
			best = distance
			result = door
	return result

## Reject freed, downed or dead friendlies before reading their positions.
static func nearest_friendly(point: Vector2, friendlies: Array[Node2D], radius: float = INF) -> Node2D:
	var result: Node2D = null
	var best: float = radius * radius
	for actor: Node2D in friendlies:
		if not is_instance_valid(actor) or actor.is_queued_for_deletion() or actor.get("is_dead") == true or actor.get("is_downed") == true:
			continue
		var distance: float = point.distance_squared_to(actor.global_position)
		if distance < best:
			best = distance
			result = actor
	return result
