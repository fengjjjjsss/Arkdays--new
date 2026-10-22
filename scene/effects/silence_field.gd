## ===== Stationary attack suppression, overlap-safe ownership =====
extends Node2D

@export var radius: float = 80.0 ## Field radius in world pixels.
@export var duration: float = 5.0 ## Lifetime in gameplay seconds.
var _affected: Array[Node2D] = [] ## Members owned by this field only.

## Start below actors, before enemy physics updates.
func _ready() -> void:
	z_index = 1
	process_physics_priority = -100
	add_to_group(&"silence_field")
	_refresh_members()

## Remove expired effects before deciding this frame's attacks.
func _physics_process(delta: float) -> void:
	duration -= delta
	if duration <= 0.0:
		_release_all()
		queue_free()
		return
	_refresh_members()
	queue_redraw()

## One token per field means overlapping fields cannot clear each other.
func _set_member(enemy: Node2D, present: bool) -> void:
	var owners: Dictionary = enemy.get_meta(&"silence_field_owners", {})
	if present:
		owners[get_instance_id()] = true
	else:
		owners.erase(get_instance_id())
	enemy.set_meta(&"silence_field_owners", owners)
	enemy.set_meta(&"attack_suppressed", not owners.is_empty())

## Position membership works for ground, platform and aerial enemies alike.
func _refresh_members() -> void:
	var present: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and not bool(enemy.get("is_dead")) and global_position.distance_squared_to(enemy.global_position) <= radius * radius:
			present.append(enemy)
			_set_member(enemy, true)
	for enemy: Node2D in _affected:
		if is_instance_valid(enemy) and not present.has(enemy):
			_set_member(enemy, false)
	_affected = present

## Scene changes and ordinary expiration share the same cleanup path.
func _release_all() -> void:
	for enemy: Node2D in _affected:
		if is_instance_valid(enemy):
			_set_member(enemy, false)
	_affected.clear()

## Clear owned suppression when the room unloads early.
func _exit_tree() -> void:
	_release_all()

## Quiet cyan outline differentiates support from explosion warning circles.
func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, Color(0.65, 0.95, 0.95, 0.12))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(0.7, 1.0, 1.0, 0.7), 2.0)
