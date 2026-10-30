## ===== Chapter three: warned mortar arc and drone bomb =====
extends Node2D

const BLAST_FX: Script = preload("res://scene/chapter3/chapter3_blast_fx.gd")

var source: Enemy = null ## Attribution and pre-release cancellation.
var start: Vector2 = Vector2.ZERO ## Cannon position.
var landing: Vector2 = Vector2.ZERO ## Locked landing point.
var duration: float = 1.25 ## Flight provides a readable dodge window.
var blast_radius: float = 28.0 ## Warning matches hit radius.
var damage: float = 2.0 ## All live squad units are eligible.
var _elapsed: float = 0.0 ## Flight clock.

## Keep the warning above ground scenery and register it for cleanup.
func _ready() -> void:
	if is_instance_valid(source):
		damage = source.resolve_outgoing_damage(damage)
	global_position = landing
	z_index = 7
	add_to_group(&"chapter3_hazard")

## Released shells continue in flight after silence; dead sources cancel damage.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(source) or source.is_dead:
		queue_free()
		return
	_elapsed += delta
	queue_redraw()
	if _elapsed >= duration:
		_detonate()

## Draw the ground warning and an actual parabolic flight from cannon to target.
func _draw() -> void:
	var progress: float = clampf(_elapsed / duration, 0.0, 1.0)
	draw_circle(Vector2.ZERO, blast_radius, Color(1.0, 0.28, 0.1, 0.12))
	draw_arc(Vector2.ZERO, blast_radius, 0.0, TAU, 40, Color(1.0, 0.43, 0.18, 0.85), 1.0)
	draw_arc(Vector2.ZERO, blast_radius * progress, 0.0, TAU, 32, Color(1.0, 0.85, 0.5, 0.9), 1.0)
	var shell: Vector2 = start.lerp(landing, progress) - landing - Vector2(0.0, sin(progress * PI) * 66.0)
	draw_rect(Rect2(shell.round() - Vector2(2, 3), Vector2(4, 6)), Color(0.19, 0.19, 0.2))
	draw_rect(Rect2(shell.round() - Vector2(1, 2), Vector2(2, 2)), Color(0.96, 0.78, 0.39))

## Blast reaches ground and platform allies; ordinary walls still provide cover.
func _detonate() -> void:
	if is_queued_for_deletion():
		return
	BLAST_FX.spawn(get_parent(), global_position, blast_radius)
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = candidate as Player
		if player == null or player.current_hp <= 0.0 or player.get("is_downed") == true or global_position.distance_to(player.global_position) > blast_radius:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, player.global_position, 1)
		if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			player.receive_attack(damage, &"explosion", source)
	queue_free()
